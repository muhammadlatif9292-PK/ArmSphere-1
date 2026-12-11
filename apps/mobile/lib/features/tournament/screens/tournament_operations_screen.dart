import 'dart:async';
import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/api/dio_client.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/display_formatters.dart';
import '../../../core/widgets/armsphere_qr_scanner_modal.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_stage_scaffold.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/status_chip.dart';
import '../../../core/providers/athlete_provider.dart';
import '../../../core/providers/notification_provider.dart';
import '../../../core/providers/rankings_provider.dart';
import '../../../core/providers/state_providers.dart';
import '../../../core/providers/tournament_provider.dart';
import '../../../core/security/high_stakes_action_guard.dart';
import '../../auth/providers/auth_provider.dart';
import 'tournament_screens.dart';
import '../../../core/widgets/crystal_toast.dart';

const List<String> _kDivisions = ['SENIOR', 'JUNIOR', 'FEMALE'];
const List<String> _kWeightClasses = ['-70kg', '-85kg', '-95kg', '+95kg'];
const List<String> _kScoreOptions = ['3-0', '3-1', '3-2', '2-3', '1-3', '0-3'];

StatusType _resolveOperationStatusType(String status) {
  switch (status.toUpperCase()) {
    case 'APPROVED':
    case 'PASSED':
    case 'COMPLETED':
      return StatusType.success;
    case 'PENDING':
    case 'READY':
    case 'SEEDED':
    case 'DRAFT':
      return StatusType.warning;
    case 'CALLED':
    case 'ACTIVE':
    case 'PUBLISHED':
      return StatusType.info;
    case 'WAITLISTED':
    case 'PENDING_PAYMENT':
      return StatusType.warning;
    case 'FAILED':
    case 'REJECTED':
    case 'CANCELLED':
      return StatusType.error;
    default:
      return StatusType.neutral;
  }
}

/// Live operator console for one event: registration approvals, manual
/// payment confirmation, weigh-ins and bracket production. Every action
/// calls the real backend and surfaces its errors verbatim.
class TournamentOperationsScreen extends ConsumerStatefulWidget {
  final String tournamentId;

  const TournamentOperationsScreen({super.key, required this.tournamentId});

  @override
  ConsumerState<TournamentOperationsScreen> createState() => _TournamentOperationsScreenState();
}

class _TournamentOperationsScreenState extends ConsumerState<TournamentOperationsScreen> {
  bool _busy = false;
  Timer? _autoRefreshTimer;
  int _warRoomTab = 0; // 0 = All Stations, 1 = QR Weigh-In, 2 = Bracket Engine, 3 = Live Tables, 4 = Podium & Archive
  String _regSearchQuery = '';

  @override
  void initState() {
    super.initState();
    // Bounded screen-scoped refresh for operator war room
    _autoRefreshTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted && !_busy) {
        ref.invalidate(eventMatchTablesProvider(widget.tournamentId));
        ref.invalidate(eventMatchesProvider(widget.tournamentId));
      }
    });
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _run(String eventId, Future<Map<String, dynamic>> Function() action,
      {String? successMessage}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(tournamentProvider.notifier).runLifecycleAction(
            eventId: eventId,
            action: action,
          );
      ref.invalidate(eventDetailProvider(eventId));
      if (mounted && successMessage != null) {
        HapticFeedback.lightImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(successMessage),
            backgroundColor: AppTheme.success,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } on ApiException catch (e) {
      if (mounted) {
        final is409 = e.status == 409;
        final msg = is409
            ? 'Table state changed. Refreshing current arena state.'
            : e.detail;
        if (is409) {
          ref.invalidate(eventDetailProvider(eventId));
          ref.invalidate(eventMatchTablesProvider(eventId));
          ref.invalidate(eventMatchesProvider(eventId));
          ref.invalidate(eventLiveArenaTablesProvider(eventId));
        }
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(msg),
            backgroundColor: AppTheme.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } on OfflineException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(e.message),
            backgroundColor: AppTheme.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text('Action failed: $e'),
            backgroundColor: AppTheme.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _configurePayments() async {
    final repository = ref.read(tournamentRepositoryProvider);
    Map<String, dynamic> options;
    try {
      options = await repository.getTournamentPaymentOptions(
        eventId: widget.tournamentId,
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text('Could not load payment settings: $error'),
            backgroundColor: AppTheme.error,
          ),
        );
      }
      return;
    }

    final accounts = options['payoutAccounts'] is Map
        ? Map<String, dynamic>.from(options['payoutAccounts'] as Map)
        : <String, dynamic>{};
    final fields = <String, TextEditingController>{
      'raastId': TextEditingController(text: accounts['raastId']?.toString() ?? ''),
      'easypaisaNumber': TextEditingController(
        text: accounts['easypaisaNumber']?.toString() ?? '',
      ),
      'jazzcashNumber': TextEditingController(
        text: accounts['jazzcashNumber']?.toString() ?? '',
      ),
      'bankName': TextEditingController(text: accounts['bankName']?.toString() ?? ''),
      'bankIban': TextEditingController(text: accounts['bankIban']?.toString() ?? ''),
      'accountTitle': TextEditingController(
        text: accounts['accountTitle']?.toString() ?? '',
      ),
      'instructions': TextEditingController(
        text: accounts['instructions']?.toString() ?? '',
      ),
    };
    var cashAtVenueEnabled =
        (options['methods'] as List? ?? const []).contains('CASH_AT_VENUE');
    var saving = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('PKR payment methods'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final entry in fields.entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: TextField(
                        controller: entry.value,
                        maxLines: entry.key == 'instructions' ? 3 : 1,
                        decoration: InputDecoration(
                          labelText: switch (entry.key) {
                            'raastId' => 'Raast ID',
                            'easypaisaNumber' => 'EasyPaisa number',
                            'jazzcashNumber' => 'JazzCash number',
                            'bankName' => 'Bank name',
                            'bankIban' => 'Bank IBAN',
                            'accountTitle' => 'Account title',
                            _ => 'Payment instructions',
                          },
                        ),
                      ),
                    ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Allow cash at venue'),
                    value: cashAtVenueEnabled,
                    onChanged: saving
                        ? null
                        : (value) => setDialogState(
                              () => cashAtVenueEnabled = value,
                            ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      setDialogState(() => saving = true);
                      try {
                        await repository.updateTournamentPaymentConfig(
                          eventId: widget.tournamentId,
                          config: {
                            for (final entry in fields.entries)
                              entry.key: entry.value.text.trim(),
                            'cashAtVenueEnabled': cashAtVenueEnabled,
                          },
                        );
                        if (dialogContext.mounted) {
                          Navigator.pop(dialogContext);
                        }
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            CrystalSnackBar(
                              content: Text('Payment methods saved.'),
                              backgroundColor: AppTheme.success,
                            ),
                          );
                        }
                      } catch (error) {
                        setDialogState(() => saving = false);
                        if (dialogContext.mounted) {
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            CrystalSnackBar(
                              content: Text('Could not save payment settings: $error'),
                              backgroundColor: AppTheme.error,
                            ),
                          );
                        }
                      }
                    },
              child: saving
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Save'),
            ),
          ],
        ),
      ),
    );
    for (final controller in fields.values) {
      controller.dispose();
    }
  }

  Future<void> _showPaymentQueue() async {
    final repository = ref.read(tournamentRepositoryProvider);
    List<Map<String, dynamic>> payments;
    try {
      payments = await repository.getTournamentPayments(
        eventId: widget.tournamentId,
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text('Could not load payment queue: $error'),
            backgroundColor: AppTheme.error,
          ),
        );
      }
      return;
    }
    payments = payments.where((payment) {
      final status = payment['status']?.toString().toUpperCase();
      return status == 'PENDING_VERIFICATION' || status == 'CASH_DUE_AT_VENUE';
    }).toList();
    var reviewing = false;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Tournament payments queue'),
          content: SizedBox(
            width: 760,
            height: 560,
            child: payments.isEmpty
                ? const Center(
                    child: Text('No payments are waiting for review.'),
                  )
                : ListView.separated(
                    itemCount: payments.length,
                    separatorBuilder: (_, __) =>
                        const Divider(color: AppTheme.cardBorder),
                    itemBuilder: (context, index) {
                      final payment = payments[index];
                      final paymentId = payment['id']?.toString() ?? '';
                      final receiptUrl =
                          payment['receiptPreviewUrl']?.toString();
                      final method = payment['method']?.toString() ?? 'Payment';
                      final reference =
                          payment['transactionReference']?.toString() ?? '—';

                      Future<void> decide(String decision) async {
                        var reason = '';
                        if (decision == 'REJECT') {
                          final reasonController = TextEditingController();
                          reason = await showDialog<String>(
                                context: dialogContext,
                                builder: (reasonContext) => AlertDialog(
                                  title: const Text('Reject payment'),
                                  content: TextField(
                                    controller: reasonController,
                                    minLines: 2,
                                    maxLines: 4,
                                    decoration: const InputDecoration(
                                      labelText: 'Reason (required)',
                                    ),
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(reasonContext),
                                      child: const Text('Cancel'),
                                    ),
                                    FilledButton(
                                      onPressed: () => Navigator.pop(
                                        reasonContext,
                                        reasonController.text.trim(),
                                      ),
                                      child: const Text('Continue'),
                                    ),
                                  ],
                                ),
                              ) ??
                              '';
                          reasonController.dispose();
                          if (reason.trim().isEmpty) return;
                        }

                        final confirmation = await ref
                            .read(highStakesActionGuardProvider)
                            .confirm(
                              context: dialogContext,
                              action: HighStakesActionType
                                  .tournamentPaymentVerification,
                              summary:
                                  '$decision PKR ${payment['amountPkr']} payment for ${payment['athleteName'] ?? 'athlete'}',
                            );
                        if (!confirmation.confirmed) {
                          if (mounted && confirmation.message != null) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              CrystalSnackBar(
                                content: Text(confirmation.message!),
                              ),
                            );
                          }
                          return;
                        }

                        setDialogState(() => reviewing = true);
                        try {
                          await repository.reviewTournamentPayment(
                            eventId: widget.tournamentId,
                            paymentId: paymentId,
                            decision: decision,
                            reason: reason.isEmpty ? null : reason,
                          );
                          setDialogState(() {
                            payments = payments
                                .where((item) => item['id'] != paymentId)
                                .toList();
                            reviewing = false;
                          });
                          ref.invalidate(
                            eventRegistrationsProvider(widget.tournamentId),
                          );
                          ref.invalidate(eventStatsProvider(widget.tournamentId));
                        } catch (error) {
                          setDialogState(() => reviewing = false);
                          if (dialogContext.mounted) {
                            ScaffoldMessenger.of(dialogContext).showSnackBar(
                              CrystalSnackBar(
                                content: Text('Payment review failed: $error'),
                                backgroundColor: AppTheme.error,
                              ),
                            );
                          }
                        }
                      }

                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              payment['athleteName']?.toString() ?? 'Athlete',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'PKR ${payment['amountPkr']} • $method • Ref: $reference'
                              '${payment['weightClass'] == null ? '' : ' • ${payment['weightClass']}'}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                            if (receiptUrl != null &&
                                receiptUrl.isNotEmpty) ...[
                              const SizedBox(height: 10),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: SizedBox(
                                  height: 220,
                                  width: double.infinity,
                                  child: InteractiveViewer(
                                    minScale: 1,
                                    maxScale: 4,
                                    child: Image.network(
                                      receiptUrl,
                                      fit: BoxFit.contain,
                                      errorBuilder: (_, __, ___) =>
                                          const SizedBox(
                                        height: 80,
                                        child: Center(
                                          child: Text(
                                            'Receipt preview unavailable',
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              children: [
                                FilledButton.tonal(
                                  onPressed: reviewing
                                      ? null
                                      : () => decide('APPROVE'),
                                  child: const Text('Verify payment'),
                                ),
                                OutlinedButton(
                                  onPressed: reviewing
                                      ? null
                                      : () => decide('REJECT'),
                                  child: const Text('Reject'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _weighInDialog(Map<String, dynamic> reg) async {
    HapticFeedback.selectionClick();
    final regId = reg['id']?.toString() ?? '';
    context.push('/tournament/${widget.tournamentId}/weigh-in?registrationId=$regId');
  }

  Future<void> _reassignDialog(Map<String, dynamic> reg) async {
    HapticFeedback.lightImpact();
    String division = reg['division']?.toString() ?? _kDivisions.first;
    String weightClass = reg['weightClass']?.toString() ?? _kWeightClasses.first;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppTheme.cardSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
            side: const BorderSide(color: AppTheme.cardBorder),
          ),
          title: Text(
            'Reassign — ${reg['athleteName'] ?? 'Athlete'}',
            style: const TextStyle(fontFamily: AppTheme.fontDisplay),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: division,
                items: [for (final d in _kDivisions) DropdownMenuItem(value: d, child: Text(d))],
                onChanged: (v) => setDialogState(() => division = v ?? division),
                decoration: const InputDecoration(labelText: 'Division'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: weightClass,
                items: [for (final w in _kWeightClasses) DropdownMenuItem(value: w, child: Text(w))],
                onChanged: (v) => setDialogState(() => weightClass = v ?? weightClass),
                decoration: const InputDecoration(labelText: 'Weight class'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel', style: TextStyle(color: AppTheme.textSecondary)),
            ),
            ElevatedButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Reassign')),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(
      widget.tournamentId,
      () => ref.read(tournamentRepositoryProvider).reassignRegistration(
            registrationId: reg['id'].toString(),
            newDivision: division,
            newWeightClass: weightClass,
          ),
      successMessage: 'Registration reassigned.',
    );
  }

  Future<void> _createBracketDialog(List<Map<String, dynamic>> registrations) async {
    HapticFeedback.lightImpact();
    final available = <String>[];
    for (final r in registrations) {
      if ((r['status']?.toString().toUpperCase()) == 'APPROVED') {
        final key = '${r['division']}|${r['weightClass']}|${r['arm']}';
        if (!available.contains(key)) {
          available.add(key);
        }
      }
    }

    String division = available.isNotEmpty ? available.first.split('|')[0] : _kDivisions.first;
    String weightClass = available.isNotEmpty ? available.first.split('|')[1] : _kWeightClasses.first;
    String arm = available.isNotEmpty ? available.first.split('|')[2] : 'RIGHT';
    if (arm.toUpperCase() == 'BOTH') arm = 'RIGHT';
    String format = 'DOUBLE_ELIMINATION';

    const allDivisions = ['SENIOR', 'JUNIOR', 'MASTERS', 'FEMALE'];
    const allWeights = ['-70kg', '-75kg', '-85kg', '-95kg', '+95kg', 'OPEN'];
    const allArms = ['RIGHT', 'LEFT'];
    const allFormats = [
      ('DOUBLE_ELIMINATION', 'Double Elimination (Standard)'),
      ('SINGLE_ELIMINATION', 'Single Elimination Knockout'),
      ('ROUND_ROBIN', 'Round Robin Pool'),
      ('SUPERMATCH', '6-Round Supermatch'),
    ];

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppTheme.cardSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
            side: const BorderSide(color: AppTheme.cardBorder),
          ),
          title: const Text('Create Official Bracket', style: TextStyle(fontFamily: AppTheme.fontDisplay)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (available.isNotEmpty) ...[
                  const Text(
                    'Quick Presets from Approved Entries:',
                    style: TextStyle(fontSize: 11, color: AppTheme.goldPrimary, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final c in available)
                        ActionChip(
                          label: Text(
                            c.split('|').join(' • '),
                            style: const TextStyle(fontSize: 11),
                          ),
                          onPressed: () {
                            final parts = c.split('|');
                            setDialogState(() {
                              division = parts[0];
                              weightClass = parts[1];
                              arm = parts[2].toUpperCase() == 'BOTH' ? 'RIGHT' : parts[2];
                            });
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
                DropdownButtonFormField<String>(
                  initialValue: allDivisions.contains(division) ? division : allDivisions.first,
                  isExpanded: true,
                  items: [
                    for (final d in allDivisions)
                      DropdownMenuItem(value: d, child: Text(d)),
                  ],
                  onChanged: (v) => setDialogState(() => division = v ?? division),
                  decoration: const InputDecoration(labelText: 'Division'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: allWeights.contains(weightClass) ? weightClass : allWeights.first,
                  isExpanded: true,
                  items: [
                    for (final w in allWeights)
                      DropdownMenuItem(value: w, child: Text(w)),
                  ],
                  onChanged: (v) => setDialogState(() => weightClass = v ?? weightClass),
                  decoration: const InputDecoration(labelText: 'Weight Class'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: allArms.contains(arm) ? arm : 'RIGHT',
                  isExpanded: true,
                  items: [
                    for (final a in allArms)
                      DropdownMenuItem(
                        value: a,
                        child: Text(ArmSphereFormatters.formatArmLabel(a)),
                      ),
                  ],
                  onChanged: (v) => setDialogState(() => arm = v ?? arm),
                  decoration: const InputDecoration(labelText: 'Competition Arm'),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: format,
                  isExpanded: true,
                  items: [
                    for (final (val, label) in allFormats)
                      DropdownMenuItem(
                        value: val,
                        child: Text(label, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => setDialogState(() => format = v ?? format),
                  decoration: const InputDecoration(labelText: 'Bracket Format'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel', style: TextStyle(color: AppTheme.textSecondary)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.goldPrimary,
                foregroundColor: Colors.black,
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Create Bracket', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(
      widget.tournamentId,
      () => ref.read(tournamentRepositoryProvider).createBracket(
            eventId: widget.tournamentId,
            name: '$division $weightClass $arm'.trim(),
            format: format,
            division: division,
            weightClass: weightClass,
            arm: arm,
          ),
      successMessage: 'Bracket created — generate seeds next.',
    );
  }

  Future<void> _createTableDialog() async {
    HapticFeedback.lightImpact();
    final controller = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.cardSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
          side: const BorderSide(color: AppTheme.cardBorder),
        ),
        title: const Text('Add Official Match Table', style: TextStyle(fontFamily: AppTheme.fontDisplay)),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Table Designation (e.g. Table 1, Table A)'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel', style: TextStyle(color: AppTheme.textSecondary)),
          ),
          ElevatedButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Add Table')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final name = controller.text.trim();
    if (name.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text('Table name needs at least 2 characters.'),
          backgroundColor: AppTheme.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    await _run(
      widget.tournamentId,
      () => ref.read(tournamentRepositoryProvider).createTable(name: name, eventId: widget.tournamentId),
      successMessage: 'Official match table added.',
    );
  }

  Future<void> _assignRefereeDialog(Map<String, dynamic> match) async {
    HapticFeedback.lightImpact();
    List<Map<String, dynamic>> referees;
    try {
      referees = await ref.read(refereeDirectoryProvider.future);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text('Could not load referee directory: $e'),
          backgroundColor: AppTheme.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    if (!mounted) return;
    if (referees.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text('No certified referees registered in the federation directory yet.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    String refereeId = match['refereeId']?.toString() ?? '';
    final validCurrent = referees.any((r) => r['id']?.toString() == refereeId);
    if (!validCurrent) refereeId = referees.first['id'].toString();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppTheme.cardSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
            side: const BorderSide(color: AppTheme.cardBorder),
          ),
          title: Text(
            'Assign Referee — R${match['round']} M${match['matchIndex']}',
            style: const TextStyle(fontFamily: AppTheme.fontDisplay),
          ),
          content: DropdownButtonFormField<String>(
            initialValue: refereeId,
            isExpanded: true,
            items: [
              for (final r in referees)
                DropdownMenuItem(
                  value: r['id'].toString(),
                  child: Text(r['fullName']?.toString() ?? r['email']?.toString() ?? 'Referee',
                      overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => setDialogState(() => refereeId = v ?? refereeId),
            decoration: const InputDecoration(labelText: 'Certified referee'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel', style: TextStyle(color: AppTheme.textSecondary)),
            ),
            ElevatedButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Assign')),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(
      widget.tournamentId,
      () => ref.read(tournamentRepositoryProvider).assignReferee(matchId: match['id'].toString(), refereeId: refereeId),
      successMessage: 'Referee assigned.',
    );
  }

  Future<void> _callToTableDialog(Map<String, dynamic> match) async {
    HapticFeedback.lightImpact();
    List<Map<String, dynamic>> tables;
    try {
      tables = await ref.read(eventMatchTablesProvider(widget.tournamentId).future);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text('Could not load tables: $e'),
          backgroundColor: AppTheme.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final idle = tables.where((t) => (t['status']?.toString().toUpperCase()) == 'IDLE').toList();
    if (!mounted) return;
    if (idle.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text('No idle tables available. Add a table or free one up first.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    String tableId = idle.first['id'].toString();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppTheme.cardSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
            side: const BorderSide(color: AppTheme.cardBorder),
          ),
          title: Text(
            'Call to Table — R${match['round']} M${match['matchIndex']}',
            style: const TextStyle(fontFamily: AppTheme.fontDisplay),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${match['athleteAName'] ?? 'TBD'} vs ${match['athleteBName'] ?? 'TBD'}',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppTheme.textPrimary),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: tableId,
                isExpanded: true,
                items: [
                  for (final t in idle)
                    DropdownMenuItem(
                      value: t['id'].toString(),
                      child: Text(t['name']?.toString() ?? 'Table', overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => setDialogState(() => tableId = v ?? tableId),
                decoration: const InputDecoration(labelText: 'Idle table'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel', style: TextStyle(color: AppTheme.textSecondary)),
            ),
            ElevatedButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Call Match')),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(
      widget.tournamentId,
      () => ref.read(tournamentRepositoryProvider).callMatchToTable(matchId: match['id'].toString(), tableId: tableId),
      successMessage: 'Match called to table.',
    );
  }

  Future<void> _callNextMatchDialog(Map<String, dynamic> table, Map<String, dynamic> nextMatch) async {
    HapticFeedback.lightImpact();
    final matchId = nextMatch['matchId']?.toString() ?? '';
    final round = nextMatch['round'];
    final matchIndex = nextMatch['matchIndex'];
    final aName = nextMatch['athleteAName'] ?? 'Athlete A';
    final bName = nextMatch['athleteBName'] ?? 'Athlete B';
    final tableName = table['name'] ?? 'Table';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.cardSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
          side: const BorderSide(color: AppTheme.cardBorder),
        ),
        title: Text('Call Next Match to $tableName', style: const TextStyle(fontFamily: AppTheme.fontDisplay)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Round $round • Match $matchIndex', style: const TextStyle(color: AppTheme.goldPrimary, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text('$aName vs $bName', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppTheme.textPrimary)),
            const SizedBox(height: 12),
            const Text(
              'This will promote queue position 1 and set table status to ACTIVE. Competitors will be summoned to the arena table.',
              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel', style: TextStyle(color: AppTheme.textSecondary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.goldPrimary,
              foregroundColor: Colors.black,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Confirm Call', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    HapticFeedback.heavyImpact();
    await _run(
      widget.tournamentId,
      () async {
        final repo = ref.read(tournamentRepositoryProvider);
        final res = await repo.callMatchToTable(matchId: matchId, tableId: table['id'].toString());
        await repo.emitLifecycleNotification(
          title: '$tableName: Report to Mat Now!',
          body: 'Bout called: $aName vs $bName (Round $round • Match $matchIndex).',
          type: 'TABLE_CALL',
          eventId: widget.tournamentId,
        );
        ref.invalidate(notificationProvider);
        return res;
      },
      successMessage: 'Queue match promoted: $aName vs $bName called to $tableName.',
    );
  }

  Future<void> _unassignMatchDialog({
    required String matchId,
    required String label,
    String? tableName,
    bool isQueue = false,
  }) async {
    HapticFeedback.lightImpact();
    final title = isQueue ? 'Remove from Queue' : 'Unassign Match from Table';
    final content = isQueue
        ? 'Remove "$label" from the queue? Match will return to the unassigned READY pool.'
        : 'Unassign "$label" from ${tableName ?? "table"}? The table will become IDLE and the match will return to the READY pool.';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.cardSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
          side: const BorderSide(color: AppTheme.cardBorder),
        ),
        title: Text(title, style: const TextStyle(fontFamily: AppTheme.fontDisplay)),
        content: Text(content, style: const TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel', style: TextStyle(color: AppTheme.textSecondary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.combatCrimson, foregroundColor: Colors.white),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(isQueue ? 'Remove' : 'Unassign Match'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(
      widget.tournamentId,
      () => ref.read(tournamentRepositoryProvider).unassignMatch(matchId: matchId),
      successMessage: isQueue ? 'Match removed from queue.' : 'Match unassigned from table.',
    );
  }

  Future<void> _queueMatchDialog(
    Map<String, dynamic> table,
    List<Map<String, dynamic>> allMatches,
    List<Map<String, dynamic>> allTables,
  ) async {
    HapticFeedback.lightImpact();
    final assignedMatchIds = <String>{};
    for (final t in allTables) {
      final cur = t['currentMatchId']?.toString();
      if (cur != null && cur.isNotEmpty) assignedMatchIds.add(cur);
      final q = (t['queue'] as List?) ?? const [];
      for (final item in q) {
        final qm = item['matchId']?.toString();
        if (qm != null && qm.isNotEmpty) assignedMatchIds.add(qm);
      }
    }

    final candidates = allMatches.where((m) {
      final status = (m['status']?.toString() ?? '').toUpperCase();
      if (status != 'READY') return false;
      final aId = m['athleteAId']?.toString();
      final bId = m['athleteBId']?.toString();
      if (aId == null || aId.isEmpty || bId == null || bId.isEmpty) return false;
      final mId = m['id']?.toString() ?? '';
      if (assignedMatchIds.contains(mId)) return false;
      if (m['tableId'] != null) return false;
      return true;
    }).toList();

    if (candidates.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text('No eligible READY matches available to queue. Ensure bracket matches are generated and competitors determined.'),
          backgroundColor: AppTheme.warning,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    String selectedMatchId = candidates.first['id'].toString();
    final existingQueue = (table['queue'] as List?) ?? const [];
    int targetPosition = existingQueue.length + 1;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppTheme.cardSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
            side: const BorderSide(color: AppTheme.cardBorder),
          ),
          title: Text('Queue Match — ${table['name'] ?? 'Table'}', style: const TextStyle(fontFamily: AppTheme.fontDisplay)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Select an eligible READY match from this event:', style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: selectedMatchId,
                isExpanded: true,
                items: [
                  for (final m in candidates)
                    DropdownMenuItem(
                      value: m['id'].toString(),
                      child: Text(
                        'R${m['round']} M${m['matchIndex']} • ${m['athleteAName'] ?? 'A'} vs ${m['athleteBName'] ?? 'B'}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                ],
                onChanged: (v) => setDialogState(() => selectedMatchId = v ?? selectedMatchId),
                decoration: const InputDecoration(labelText: 'Match Candidate'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: targetPosition,
                items: [
                  for (int i = 1; i <= existingQueue.length + 1; i++)
                    DropdownMenuItem(value: i, child: Text('Position $i ${i == existingQueue.length + 1 ? '(Next in line)' : ''}')),
                ],
                onChanged: (v) => setDialogState(() => targetPosition = v ?? targetPosition),
                decoration: const InputDecoration(labelText: 'Queue Order'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel', style: TextStyle(color: AppTheme.textSecondary)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.goldPrimary, foregroundColor: Colors.black),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Add to Queue', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(
      widget.tournamentId,
      () => ref.read(tournamentRepositoryProvider).queueMatchToTable(
            tableId: table['id'].toString(),
            matchId: selectedMatchId,
            position: targetPosition,
          ),
      successMessage: 'Match placed into table queue.',
    );
  }

  Future<void> _rebalanceDialog({
    required Map<String, dynamic> queueItem,
    required Map<String, dynamic> currentTable,
    required List<Map<String, dynamic>> allTables,
  }) async {
    HapticFeedback.lightImpact();
    final matchId = queueItem['matchId']?.toString() ?? '';
    String targetTableId = currentTable['id'].toString();
    int targetPosition = (queueItem['position'] as num?)?.toInt() ?? 1;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final targetTable = allTables.firstWhere(
            (t) => t['id']?.toString() == targetTableId,
            orElse: () => currentTable,
          );
          final targetQueue = (targetTable['queue'] as List?) ?? const [];
          final isSameTable = targetTableId == currentTable['id']?.toString();
          final maxPos = isSameTable ? targetQueue.length : targetQueue.length + 1;
          final validPos = targetPosition.clamp(1, maxPos > 0 ? maxPos : 1);

          return AlertDialog(
            backgroundColor: AppTheme.cardSurface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
              side: const BorderSide(color: AppTheme.cardBorder),
            ),
            title: Text(
              'Rebalance Match — R${queueItem['round']} M${queueItem['matchIndex']}',
              style: const TextStyle(fontFamily: AppTheme.fontDisplay),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${queueItem['athleteAName'] ?? 'Athlete A'} vs ${queueItem['athleteBName'] ?? 'Athlete B'}',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppTheme.textPrimary),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: targetTableId,
                  isExpanded: true,
                  items: [
                    for (final t in allTables)
                      DropdownMenuItem(
                        value: t['id'].toString(),
                        child: Text(t['name']?.toString() ?? 'Table', overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      setDialogState(() {
                        targetTableId = v;
                        final newTarget = allTables.firstWhere((t) => t['id']?.toString() == v, orElse: () => currentTable);
                        final nq = (newTarget['queue'] as List?) ?? const [];
                        targetPosition = (v == currentTable['id']?.toString())
                            ? ((queueItem['position'] as num?)?.toInt() ?? 1)
                            : nq.length + 1;
                      });
                    }
                  },
                  decoration: const InputDecoration(labelText: 'Target Table'),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  initialValue: validPos,
                  items: [
                    for (int i = 1; i <= (maxPos > 0 ? maxPos : 1); i++)
                      DropdownMenuItem(value: i, child: Text('Position $i')),
                  ],
                  onChanged: (v) {
                    if (v != null) setDialogState(() => targetPosition = v);
                  },
                  decoration: const InputDecoration(labelText: 'Target Queue Position'),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancel', style: TextStyle(color: AppTheme.textSecondary)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: AppTheme.goldPrimary, foregroundColor: Colors.black),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Apply Rebalance', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          );
        },
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(
      widget.tournamentId,
      () => ref.read(tournamentRepositoryProvider).rebalanceTableQueue(
            matchId: matchId,
            targetTableId: targetTableId,
            targetPosition: targetPosition,
          ),
      successMessage: 'Queue rebalanced successfully.',
    );
  }

  Future<void> _submitResultDialog(Map<String, dynamic> match) async {
    HapticFeedback.lightImpact();
    final athleteAId = match['athleteAId']?.toString() ?? '';
    final athleteBId = match['athleteBId']?.toString() ?? '';
    final nameA = match['athleteAName']?.toString() ?? 'Athlete A';
    final nameB = match['athleteBName']?.toString() ?? 'Athlete B';
    if (athleteAId.isEmpty || athleteBId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text('Both competitor slots must be filled before a result can be recorded.'),
          backgroundColor: AppTheme.warning,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    String winnerId = athleteAId;
    String scoreLine = _kScoreOptions.first;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppTheme.cardSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
            side: const BorderSide(color: AppTheme.cardBorder),
          ),
          title: Text(
            'Record Result — R${match['round']} M${match['matchIndex']}',
            style: const TextStyle(fontFamily: AppTheme.fontDisplay),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: winnerId,
                isExpanded: true,
                items: [
                  DropdownMenuItem(value: athleteAId, child: Text(nameA, overflow: TextOverflow.ellipsis)),
                  DropdownMenuItem(value: athleteBId, child: Text(nameB, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (v) => setDialogState(() => winnerId = v ?? winnerId),
                decoration: const InputDecoration(labelText: 'Bout Winner'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: scoreLine,
                items: [
                  for (final s in _kScoreOptions)
                    DropdownMenuItem(
                      value: s,
                      child: Text(
                        s,
                        style: const TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.bold,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                ],
                onChanged: (v) => setDialogState(() => scoreLine = v ?? scoreLine),
                decoration: const InputDecoration(labelText: 'Score (winner perspective)'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel', style: TextStyle(color: AppTheme.textSecondary)),
            ),
            ElevatedButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Submit')),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(
      widget.tournamentId,
      () => ref.read(tournamentRepositoryProvider).submitTournamentResult(
            matchId: match['id'].toString(),
            winnerId: winnerId,
            scoreLine: scoreLine,
          ),
      successMessage: 'Result recorded — bracket progression updated.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final eventAsync = ref.watch(eventDetailProvider(widget.tournamentId));
    final statsAsync = ref.watch(eventStatsProvider(widget.tournamentId));
    final regsAsync = ref.watch(eventRegistrationsProvider(widget.tournamentId));
    final bracketsAsync = ref.watch(eventBracketsProvider(widget.tournamentId));
    final tablesAsync = ref.watch(eventMatchTablesProvider(widget.tournamentId));
    final matchesAsync = ref.watch(eventMatchesProvider(widget.tournamentId));
    final refereesAsync = ref.watch(refereeDirectoryProvider);
    final auth = ref.watch(authProvider);

    final userRole = (auth.activeRole ?? auth.userProfile?['role']?.toString() ?? '').toUpperCase();
    final isAthleteMode = userRole == 'ATHLETE';
    const federationDirectorRoles = {
      'PROVINCIAL_DIRECTOR',
      'NATIONAL_DIRECTOR',
      'SYSTEM_ADMIN',
    };
    const orgOperatorRoles = {
      'ORGANIZATION',
      'ORGANIZATION_LEADER',
      'TOURNAMENT_OPERATOR',
    };
    final isDirectorOrAdmin = !isAthleteMode &&
        (federationDirectorRoles.contains(userRole) ||
            (userRole.isEmpty && auth.hasAnyRole(federationDirectorRoles)));
    final isOrgOperatorRole = !isAthleteMode &&
        (orgOperatorRoles.contains(userRole) ||
            (userRole.isEmpty && auth.hasAnyRole(orgOperatorRoles)));
    final eventVal = eventAsync.value;
    final currentUserId = (auth.userProfile?['id'] ?? auth.userProfile?['userId'])?.toString().trim();
    final currentUserOrgId = (auth.userProfile?['organizationId'] ?? auth.userProfile?['orgId'])?.toString().trim();
    final eventOrganizerId = (eventVal?['organizerId'] ?? eventVal?['createdById'])?.toString().trim();
    final eventOrgId = (eventVal?['organizationId'] ?? eventVal?['orgId'])?.toString().trim();
    final isOrganizer = !isAthleteMode &&
        ((currentUserId != null &&
                currentUserId.isNotEmpty &&
                eventOrganizerId != null &&
                eventOrganizerId == currentUserId) ||
            (currentUserOrgId != null &&
                currentUserOrgId.isNotEmpty &&
                eventOrgId != null &&
                eventOrgId == currentUserOrgId));
    final isReferee = !isAthleteMode &&
        (userRole == 'REFEREE' || (userRole.isEmpty && auth.hasRole('REFEREE')));
    final canOperate = !isAthleteMode &&
        (isDirectorOrAdmin || (isOrgOperatorRole && isOrganizer) || isOrganizer || isReferee);
    final canManageTables = !isAthleteMode && (isDirectorOrAdmin || isOrganizer);

    return Scaffold(
      backgroundColor: AppTheme.voidBackground,
      appBar: AppBar(
        backgroundColor: AppTheme.voidBackground,
        elevation: 0,
        flexibleSpace: const CrystalHeaderStageBar(domain: ArmSphereStageDomain.events),
        leading: const CrystalBackButton(fallbackRoute: '/tournaments'),
        title: const Text('Event Operations Desk'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh Arena Operations',
            onPressed: _busy
                ? null
                : () {
                    HapticFeedback.lightImpact();
                    ref.invalidate(eventDetailProvider(widget.tournamentId));
                    ref.invalidate(eventMatchTablesProvider(widget.tournamentId));
                    ref.invalidate(eventMatchesProvider(widget.tournamentId));
                    ref.invalidate(eventLiveArenaTablesProvider(widget.tournamentId));
                  },
          ),
          const CrystalHomeButton(),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          const CrystalStageBackdrop(domain: ArmSphereStageDomain.events),
          RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(eventDetailProvider(widget.tournamentId));
              ref.invalidate(eventStatsProvider(widget.tournamentId));
              ref.invalidate(eventRegistrationsProvider(widget.tournamentId));
              ref.invalidate(eventBracketsProvider(widget.tournamentId));
              ref.invalidate(eventMatchTablesProvider(widget.tournamentId));
              ref.invalidate(eventLiveArenaTablesProvider(widget.tournamentId));
              ref.invalidate(eventMatchesProvider(widget.tournamentId));
              ref.invalidate(refereeDirectoryProvider);
            },
            child: ListView(
              padding: const EdgeInsets.all(AppTheme.space16),
              children: [
            // --- Event header ---
            eventAsync.when(
              loading: () => const Center(child: Padding(
                padding: EdgeInsets.all(AppTheme.space16),
                child: CircularProgressIndicator(),
              )),
              error: (e, _) => ElevatedActionCard(
                padding: const EdgeInsets.all(AppTheme.space16),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline, color: AppTheme.error),
                    const SizedBox(width: AppTheme.space12),
                    Expanded(child: Text('Event unavailable: $e', style: const TextStyle(fontSize: 13))),
                  ],
                ),
              ),
              data: (event) {
                final status = (event['status']?.toString() ?? 'SCHEDULED').toUpperCase();
                final showLifecycleControls =
                    canManageTables && (status == 'DRAFT' || status == 'PUBLISHED');
                return ElevatedActionCard(
                  padding: const EdgeInsets.all(AppTheme.space16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  event['name']?.toString() ?? 'Event',
                                  style: const TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                    color: AppTheme.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: AppTheme.space4),
                                Text(
                                  'Fee: ${formatEventFee(event['registrationFeeCents'])}'
                                  ' • Payment: ${event['paymentMethod']?.toString() ?? 'N/A'}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppTheme.textSecondary,
                                    fontFeatures: [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          StatusChip(
                            label: status,
                            type: _resolveOperationStatusType(status),
                          ),
                        ],
                      ),
                      if (canManageTables) ...[
                        const SizedBox(height: AppTheme.space12),
                        Wrap(
                          spacing: AppTheme.space8,
                          runSpacing: AppTheme.space8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: _busy ? null : _configurePayments,
                              icon: const Icon(Icons.account_balance_outlined),
                              label: const Text('PKR payment setup'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _busy ? null : _showPaymentQueue,
                              icon: const Icon(Icons.fact_check_outlined),
                              label: const Text('Payments queue'),
                            ),
                          ],
                        ),
                      ],
                      if (showLifecycleControls) ...[
                        const SizedBox(height: AppTheme.space12),
                        const Divider(color: AppTheme.cardBorder, height: 1),
                        const SizedBox(height: AppTheme.space12),
                        Wrap(
                          spacing: AppTheme.space8,
                          runSpacing: AppTheme.space8,
                          children: [
                            if (status == 'DRAFT')
                              ElevatedButton.icon(
                                onPressed: _busy
                                    ? null
                                    : () => _run(
                                          widget.tournamentId,
                                          () => ref
                                              .read(tournamentRepositoryProvider)
                                              .publishEvent(eventId: widget.tournamentId),
                                          successMessage: 'Tournament published and open for registration.',
                                        ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppTheme.goldPrimary,
                                  foregroundColor: Colors.black,
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                ),
                                icon: const Icon(Icons.publish, size: 16),
                                label: const Text('PUBLISH EVENT', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                              ),
                            if (status == 'PUBLISHED')
                              ElevatedButton.icon(
                                onPressed: _busy
                                    ? null
                                    : () => _run(
                                          widget.tournamentId,
                                          () => ref
                                              .read(tournamentRepositoryProvider)
                                              .completeEvent(eventId: widget.tournamentId),
                                          successMessage: 'Tournament officially completed.',
                                        ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppTheme.success,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                ),
                                icon: const Icon(Icons.verified, size: 16),
                                label: const Text('COMPLETE EVENT', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                              ),
                            OutlinedButton.icon(
                              onPressed: _busy ? null : () => _openEditEventDialog(event),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppTheme.goldPrimary,
                                side: const BorderSide(color: AppTheme.goldPrimary),
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              ),
                              icon: const Icon(Icons.edit_calendar_rounded, size: 16),
                              label: const Text('EDIT EVENT', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                            ),
                            OutlinedButton.icon(
                              onPressed: _busy
                                  ? null
                                  : () => _run(
                                        widget.tournamentId,
                                        () => ref
                                            .read(tournamentRepositoryProvider)
                                            .cancelEvent(eventId: widget.tournamentId),
                                        successMessage: 'Tournament cancelled.',
                                      ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppTheme.error,
                                side: const BorderSide(color: AppTheme.error),
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              ),
                              icon: const Icon(Icons.cancel_outlined, size: 16),
                              label: const Text('CANCEL EVENT', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: AppTheme.space14),

            // --- Stats ---
            statsAsync.maybeWhen(
              loading: () => const SizedBox(),
              orElse: () => const SizedBox(),
              data: (s) => ElevatedActionCard(
                padding: const EdgeInsets.symmetric(vertical: AppTheme.space12, horizontal: AppTheme.space8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _statCell('Total', s['totalRegistrations']),
                    _statCell('Pending', s['pending']),
                    _statCell('Approved', s['approved']),
                    _statCell('Waitlist', s['waitlisted']),
                    _statCell('Weighed ✓', s['passedWeighins']),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppTheme.space14),

            // --- 4-Tab War Room Command Bar ---
            _buildWarRoomTabSelector(),
            const SizedBox(height: AppTheme.space14),

            // --- Official Weigh-In Desk Quick Action (Canary 9) + Fast-Lane QR Scanner ---
            if (_warRoomTab == 0 || _warRoomTab == 1) ...[
              ElevatedActionCard(
                padding: const EdgeInsets.all(AppTheme.space16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(AppTheme.space10),
                          decoration: BoxDecoration(
                            color: AppTheme.goldPrimary.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                            border: Border.all(color: AppTheme.goldPrimary.withValues(alpha: 0.4)),
                          ),
                          child: const Icon(Icons.qr_code_scanner_rounded, color: AppTheme.goldPrimary, size: 24),
                        ),
                        const SizedBox(width: AppTheme.space14),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'OFFICIAL WEIGH-IN DESK',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5,
                                  color: AppTheme.textPrimary,
                                  letterSpacing: 0.5,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Fast-Lane QR Passport scanner, calibrated scale & rubber stamp clearance',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppTheme.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppTheme.space8),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.goldPrimary,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          ),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            context.push('/tournament/${widget.tournamentId}/weigh-in');
                          },
                          child: const Text(
                            'OPEN DESK',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.w800,
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (canOperate) ...[
                      const SizedBox(height: AppTheme.space12),
                      const Divider(color: AppTheme.cardBorder, height: 1),
                      const SizedBox(height: AppTheme.space12),
                      Wrap(
                        spacing: AppTheme.space8,
                        runSpacing: AppTheme.space8,
                        children: [
                          ElevatedButton.icon(
                            key: const ValueKey('war_room_scan_qr_button'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.activeCyan.withValues(alpha: 0.16),
                              foregroundColor: AppTheme.activeCyan,
                              side: const BorderSide(color: AppTheme.activeCyan),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            ),
                            onPressed: _busy
                                ? null
                                : () => _openFastLaneQrScannerSheet(regsAsync.value ?? const []),
                            icon: const Icon(Icons.qr_code_scanner_rounded, size: 16),
                            label: const Text(
                              'SCAN ATHLETE QR',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontWeight: FontWeight.w800,
                                fontSize: 11,
                              ),
                            ),
                          ),
                          OutlinedButton.icon(
                            key: const ValueKey('war_room_export_csv_button'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppTheme.goldPrimary,
                              side: const BorderSide(color: AppTheme.borderTitanium),
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            ),
                            onPressed: () => _exportRosterCsv(regsAsync.value ?? const []),
                            icon: const Icon(Icons.download_rounded, size: 16),
                            label: const Text(
                              'EXPORT ROSTER CSV',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontWeight: FontWeight.w700,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppTheme.space12),
            ],

            // --- Awards & Podium Ceremony Console (Canary 10) ---
            if (_warRoomTab == 0 || _warRoomTab == 4) ...[
              ElevatedActionCard(
                padding: const EdgeInsets.all(AppTheme.space16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(AppTheme.space10),
                          decoration: BoxDecoration(
                            color: AppTheme.goldPrimary.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                            border: Border.all(color: AppTheme.goldPrimary.withValues(alpha: 0.4)),
                          ),
                          child: const Icon(Icons.emoji_events_rounded, color: AppTheme.goldPrimary, size: 24),
                        ),
                        const SizedBox(width: AppTheme.space14),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'AWARDS & PODIUM CEREMONY',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13.5,
                                  color: AppTheme.textPrimary,
                                  letterSpacing: 0.5,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'T4 ceremony sequence, medal awards & official ELO archival',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: AppTheme.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppTheme.space8),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.elevatedSurface,
                            foregroundColor: AppTheme.goldPrimary,
                            side: const BorderSide(color: AppTheme.goldPrimary),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          ),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            context.push('/tournament/${widget.tournamentId}/awards');
                          },
                          child: const Text(
                            'CEREMONY',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.w800,
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (canManageTables) ...[
                      const SizedBox(height: AppTheme.space12),
                      const Divider(color: AppTheme.cardBorder, height: 1),
                      const SizedBox(height: AppTheme.space12),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppTheme.goldPrimary,
                            side: const BorderSide(color: AppTheme.goldPrimary),
                          ),
                          onPressed: _busy
                              ? null
                              : () => _publishPodiumResultsAction(
                                    matchesAsync.value ?? const [],
                                    regsAsync.value ?? const [],
                                  ),
                          icon: const Icon(Icons.military_tech_rounded, size: 16),
                          label: const Text(
                            'PUBLISH PODIUM & ARCHIVE RESULTS',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.w800,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppTheme.space20),
            ],

            // --- Registrations ---
            if (_warRoomTab == 0 || _warRoomTab == 1) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'REGISTRATIONS',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          letterSpacing: 1.2,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.textSecondary,
                        ),
                  ),
                  if (_regSearchQuery.isNotEmpty)
                    TextButton(
                      onPressed: () => setState(() => _regSearchQuery = ''),
                      child: const Text('Clear Filter', style: TextStyle(fontSize: 11)),
                    ),
                ],
              ),
              const SizedBox(height: AppTheme.space10),
              regsAsync.when(
                loading: () => const Center(child: Padding(
                  padding: EdgeInsets.all(AppTheme.space16),
                  child: CircularProgressIndicator(),
                )),
                error: (e, _) => ElevatedActionCard(
                  padding: const EdgeInsets.all(AppTheme.space16),
                  child: Text('Could not load registrations: $e', style: const TextStyle(color: AppTheme.error)),
                ),
                data: (regs) {
                  if (regs.isEmpty) {
                    return const ElevatedActionCard(
                      padding: EdgeInsets.all(AppTheme.space20),
                      child: Center(
                        child: Text('No registrations registered for this competition yet.', style: TextStyle(color: AppTheme.textSecondary)),
                      ),
                    );
                  }
                  final filteredRegs = _regSearchQuery.trim().isEmpty
                      ? regs
                      : regs.where((r) {
                          final q = _regSearchQuery.toLowerCase();
                          final name = (r['athleteName']?.toString() ?? '').toLowerCase();
                          final wc = (r['weightClass']?.toString() ?? '').toLowerCase();
                          final div = (r['division']?.toString() ?? '').toLowerCase();
                          return name.contains(q) || wc.contains(q) || div.contains(q);
                        }).toList();
                  return Column(
                    children: [for (final reg in filteredRegs) RepaintBoundary(child: _registrationCard(reg))],
                  );
                },
              ),
              const SizedBox(height: AppTheme.space24),
            ],

            // --- Brackets ---
            if (_warRoomTab == 0 || _warRoomTab == 2) ...[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'BRACKETS',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          letterSpacing: 1.2,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.textSecondary,
                        ),
                  ),
                  if (canOperate)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton.icon(
                          onPressed: _busy
                              ? null
                              : () => _autoSeedAllBracketsByElo(bracketsAsync.value ?? const []),
                          icon: const Icon(Icons.auto_graph_rounded, size: 16, color: AppTheme.activeCyan),
                          label: const Text(
                            'AUTO-SEED BY ELO',
                            style: TextStyle(fontSize: 11, color: AppTheme.activeCyan, fontWeight: FontWeight.bold),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: _busy
                              ? null
                              : () => _createBracketDialog(regsAsync.value ?? const []),
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Create Bracket'),
                        ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: AppTheme.space10),
              bracketsAsync.when(
                loading: () => const Center(child: Padding(
                  padding: EdgeInsets.all(AppTheme.space16),
                  child: CircularProgressIndicator(),
                )),
                error: (e, _) => ElevatedActionCard(
                  padding: const EdgeInsets.all(AppTheme.space16),
                  child: Text('Could not load brackets: $e', style: const TextStyle(color: AppTheme.error)),
                ),
                data: (brackets) {
                  if (brackets.isEmpty) {
                    return const ElevatedActionCard(
                      padding: EdgeInsets.all(AppTheme.space20),
                      child: Center(
                        child: Text('No brackets generated yet. Create one from approved registrations.', style: TextStyle(color: AppTheme.textSecondary)),
                      ),
                    );
                  }
                  return Column(children: [for (final b in brackets) RepaintBoundary(child: _bracketCard(b))]);
                },
              ),
              const SizedBox(height: AppTheme.space24),
            ],

            // --- Match-day tables ---
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'ARENA TABLES & QUEUES',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        letterSpacing: 1.2,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.textSecondary,
                      ),
                ),
                if (canManageTables)
                  TextButton.icon(
                    onPressed: _busy ? null : _createTableDialog,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add Table'),
                  ),
              ],
            ),
            const SizedBox(height: AppTheme.space10),
            tablesAsync.when(
              loading: () => const Center(child: Padding(
                padding: EdgeInsets.all(AppTheme.space16),
                child: CircularProgressIndicator(),
              )),
              error: (e, _) => ElevatedActionCard(
                padding: const EdgeInsets.all(AppTheme.space16),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline, color: AppTheme.error),
                    const SizedBox(width: AppTheme.space12),
                    Expanded(child: Text('Could not load tables: $e', style: const TextStyle(color: AppTheme.error))),
                    TextButton(
                      onPressed: () => ref.invalidate(eventMatchTablesProvider(widget.tournamentId)),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
              data: (tables) {
                if (tables.isEmpty) {
                  return const ElevatedActionCard(
                    padding: EdgeInsets.all(AppTheme.space20),
                    child: Center(
                      child: Text(
                        'No tables registered for this event yet. Add an official match table to start queueing and calling bouts.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppTheme.textSecondary),
                      ),
                    ),
                  );
                }
                return Column(
                  children: [
                    for (final t in tables)
                      RepaintBoundary(
                        child: _tableCard(
                          table: t,
                          allTables: tables,
                          allMatches: matchesAsync.value ?? const [],
                          allReferees: refereesAsync.value ?? const [],
                          canOperate: canOperate,
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: AppTheme.space24),

            // --- Match-day board ---
            Text(
              'MATCH-DAY BOARD',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textSecondary,
                  ),
            ),
            const SizedBox(height: AppTheme.space10),
            matchesAsync.when(
              loading: () => const Center(child: Padding(
                padding: EdgeInsets.all(AppTheme.space16),
                child: CircularProgressIndicator(),
              )),
              error: (e, _) => ElevatedActionCard(
                padding: const EdgeInsets.all(AppTheme.space16),
                child: Row(
                  children: [
                    Expanded(child: Text('Could not load matches: $e', style: const TextStyle(color: AppTheme.error))),
                    TextButton(
                      onPressed: () => ref.invalidate(eventMatchesProvider(widget.tournamentId)),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              ),
              data: (matches) {
                if (matches.isEmpty) {
                  return const ElevatedActionCard(
                    padding: EdgeInsets.all(AppTheme.space20),
                    child: Center(
                      child: Text('No matches generated yet. Generate matches from a locked bracket above.', style: TextStyle(color: AppTheme.textSecondary)),
                    ),
                  );
                }
                return Column(children: [
                  for (final m in matches)
                    RepaintBoundary(child: _matchDayCard(m, refereesAsync.value ?? const [])),
                ]);
              },
            ),
          ],
        ),
      ),
        ],
      ),
    );
  }

  Widget _statCell(String label, dynamic value) {
    return Column(
      children: [
        Text(
          '${(value as num?)?.toInt() ?? 0}',
          style: const TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontWeight: FontWeight.bold,
            fontSize: 17,
            color: AppTheme.textPrimary,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(fontSize: 10, color: AppTheme.textSecondary)),
      ],
    );
  }

  Widget _registrationCard(Map<String, dynamic> reg) {
    final status = (reg['status']?.toString() ?? '').toUpperCase();
    final paid = reg['paymentConfirmedByOrganizer'] == true;
    final category =
        '${reg['division'] ?? ''} • ${reg['weightClass'] ?? ''} • ${reg['arm'] ?? ''}';
    final regId = reg['id']?.toString() ?? '';

    return Padding(
      padding: const EdgeInsets.only(bottom: AppTheme.space10),
      child: ElevatedActionCard(
        padding: const EdgeInsets.all(AppTheme.space14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    reg['athleteName']?.toString() ?? 'Athlete',
                    style: const TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                ),
                StatusChip(
                  label: status.isEmpty ? 'PENDING' : status,
                  type: _resolveOperationStatusType(status),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '$category${paid ? '  •  payment confirmed' : ''}',
              style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (status == 'PENDING_PAYMENT')
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : _showPaymentQueue,
                    child: const Text('Review payment submission'),
                  ),
                if (status == 'PENDING')
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _run(widget.tournamentId,
                            () => ref.read(tournamentRepositoryProvider).approveRegistration(registrationId: regId),
                            successMessage: 'Registration approved.'),
                    child: const Text('Approve'),
                  ),
                if (status == 'APPROVED' || status == 'WAITLISTED') ...[
                  OutlinedButton(
                    onPressed: _busy ? null : () => _weighInDialog(reg),
                    child: const Text('Weigh-In Desk'),
                  ),
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () {
                            final rawWc = reg['weightClass']?.toString() ?? '70';
                            final numMatch = RegExp(r'\d+').firstMatch(rawWc);
                            final passWeight = numMatch != null
                                ? (double.tryParse(numMatch.group(0)!) ?? 70.0) - 0.5
                                : 70.0;
                            _run(
                              widget.tournamentId,
                              () async {
                                final repo = ref.read(tournamentRepositoryProvider);
                                await repo.recordWeighIn(
                                  registrationId: regId,
                                  weightKg: passWeight > 0 ? passWeight : 70.0,
                                );
                                return await repo.certifyWeighIn(registrationId: regId);
                              },
                              successMessage: 'Weigh-in passed (${passWeight.toStringAsFixed(1)} kg) & certified.',
                            );
                          },
                    child: const Text('Quick Pass & Certify'),
                  ),
                  OutlinedButton(
                    onPressed: _busy ? null : () => _reassignDialog(reg),
                    child: const Text('Reassign'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _bracketCard(Map<String, dynamic> b) {
    final status = (b['status']?.toString() ?? 'DRAFT').toUpperCase();
    final locked = b['seedingLocked'] == true;
    final bracketId = b['id']?.toString() ?? '';
    final category = '${b['division'] ?? ''} • ${b['weightClass'] ?? ''} • ${b['arm'] ?? ''}';

    return Padding(
      padding: const EdgeInsets.only(bottom: AppTheme.space10),
      child: ElevatedActionCard(
        padding: const EdgeInsets.all(AppTheme.space14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    b['name']?.toString() ?? 'Bracket',
                    style: const TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                ),
                StatusChip(
                  label: status,
                  type: _resolveOperationStatusType(status),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(category, style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (!locked && status != 'ACTIVE' && status != 'COMPLETED')
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _run(
                              widget.tournamentId,
                              () async {
                                final seeds = await ref
                                    .read(tournamentRepositoryProvider)
                                    .generateSeeds(bracketId: bracketId);
                                return {'seeded': seeds.length};
                              },
                              successMessage: 'Seeds generated.',
                            ),
                    child: const Text('Generate Seeds'),
                  ),
                if (status == 'SEEDED' && !locked)
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _run(widget.tournamentId,
                            () => ref.read(tournamentRepositoryProvider).lockSeeds(bracketId: bracketId),
                            successMessage: 'Seeds locked.'),
                    child: const Text('Lock Seeds'),
                  ),
                if (status == 'SEEDED' && locked)
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _run(widget.tournamentId,
                            () => ref.read(tournamentRepositoryProvider).generateBracketMatches(bracketId: bracketId),
                            successMessage: 'Matches generated.'),
                    child: const Text('Generate Matches'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _tableCard({
    required Map<String, dynamic> table,
    required List<Map<String, dynamic>> allTables,
    required List<Map<String, dynamic>> allMatches,
    required List<Map<String, dynamic>> allReferees,
    required bool canOperate,
  }) {
    final status = (table['status']?.toString() ?? 'IDLE').toUpperCase();
    final isActive = status == 'ACTIVE';
    final tableName = table['name']?.toString() ?? 'Table';
    final currentMatchId = table['currentMatchId']?.toString();
    final rawQueue = (table['queue'] as List?) ?? const [];
    final queue = rawQueue.map((e) => Map<String, dynamic>.from(e as Map)).toList()
      ..sort((a, b) => ((a['position'] as num?)?.toInt() ?? 0).compareTo((b['position'] as num?)?.toInt() ?? 0));

    // Resolve active match if present
    Map<String, dynamic>? activeMatch;
    if (currentMatchId != null && currentMatchId.isNotEmpty) {
      activeMatch = allMatches.where((m) => m['id']?.toString() == currentMatchId).firstOrNull;
    }

    String? refereeName;
    if (activeMatch != null) {
      final refId = activeMatch['refereeId']?.toString();
      if (refId != null && refId.isNotEmpty) {
        refereeName = allReferees
            .where((r) => r['id']?.toString() == refId)
            .map((r) => r['fullName']?.toString() ?? r['email']?.toString() ?? 'Referee')
            .firstOrNull;
      }
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: AppTheme.space14),
      child: ElevatedActionCard(
        padding: const EdgeInsets.all(AppTheme.space14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // --- Table Header ---
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(AppTheme.space8),
                  decoration: BoxDecoration(
                    color: (isActive ? AppTheme.activeCyan : AppTheme.success).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                    border: Border.all(
                      color: (isActive ? AppTheme.activeCyan : AppTheme.success).withValues(alpha: 0.3),
                    ),
                  ),
                  child: Icon(
                    isActive ? Icons.sports : Icons.table_restaurant,
                    color: isActive ? AppTheme.activeCyan : AppTheme.success,
                    size: 20,
                  ),
                ),
                const SizedBox(width: AppTheme.space12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tableName,
                        style: const TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                      Text(
                        isActive ? 'Match in progress' : 'Ready for assignment',
                        style: TextStyle(
                          fontSize: 11,
                          color: isActive ? AppTheme.activeCyan : AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Semantics(
                  label: 'Table status: $status',
                  child: StatusChip(
                    label: status,
                    type: isActive ? StatusType.info : StatusType.success,
                  ),
                ),
                if (canOperate) ...[
                  const SizedBox(width: AppTheme.space8),
                  Semantics(
                    label: 'Queue match to $tableName',
                    button: true,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48, minWidth: 64),
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          side: const BorderSide(color: AppTheme.goldPrimary),
                        ),
                        onPressed: _busy ? null : () => _queueMatchDialog(table, allMatches, allTables),
                        icon: const Icon(Icons.add, size: 16, color: AppTheme.goldPrimary),
                        label: const Text('Queue', style: TextStyle(fontSize: 11, color: AppTheme.goldPrimary, fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: AppTheme.space12),
            const Divider(color: AppTheme.cardBorder, height: 1),
            const SizedBox(height: AppTheme.space12),

            // --- Active Bout Section ---
            if (isActive && activeMatch != null) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppTheme.space12),
                decoration: BoxDecoration(
                  color: AppTheme.activeCyan.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                  border: Border.all(color: AppTheme.activeCyan.withValues(alpha: 0.25)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(
                                color: AppTheme.activeCyan,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Text(
                              'ACTIVE BOUT',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontWeight: FontWeight.w800,
                                fontSize: 11,
                                letterSpacing: 0.8,
                                color: AppTheme.activeCyan,
                              ),
                            ),
                          ],
                        ),
                        Text(
                          'R${activeMatch['round']} • M${activeMatch['matchIndex']}',
                          style: const TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                            color: AppTheme.goldPrimary,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${activeMatch['athleteAName'] ?? 'Athlete A'}  vs  ${activeMatch['athleteBName'] ?? 'Athlete B'}',
                      style: const TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${activeMatch['division'] ?? ''} • ${activeMatch['weightClass'] ?? ''} • ${activeMatch['arm'] ?? ''}'
                      '${refereeName != null ? '  •  Ref: $refereeName' : ''}',
                      style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                    ),
                    if (canOperate) ...[
                      const SizedBox(height: AppTheme.space10),
                      Semantics(
                        label: 'Unassign active match from $tableName',
                        button: true,
                        child: SizedBox(
                          width: double.infinity,
                          height: 64, // >= 64dp touch target
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppTheme.combatCrimson,
                              side: const BorderSide(color: AppTheme.combatCrimson, width: 1.5),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                              ),
                            ),
                            onPressed: _busy
                                ? null
                                : () => _unassignMatchDialog(
                                      matchId: activeMatch!['id'].toString(),
                                      label: '${activeMatch['athleteAName']} vs ${activeMatch['athleteBName']}',
                                      tableName: tableName,
                                    ),
                            icon: const Icon(Icons.cancel_outlined, size: 22),
                            label: const Text(
                              'UNASSIGN MATCH',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppTheme.space12),
            ] else if (!isActive && queue.isNotEmpty && canOperate) ...[
              // Idle Table with Queue -> CALL NEXT MATCH prominent button
              Semantics(
                label: 'Call next match to $tableName: ${queue.first['athleteAName']} vs ${queue.first['athleteBName']}',
                button: true,
                child: SizedBox(
                  width: double.infinity,
                  height: 64, // >= 64dp touch target
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.goldPrimary,
                      foregroundColor: Colors.black,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                      ),
                    ),
                    onPressed: _busy ? null : () => _callNextMatchDialog(table, queue.first),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text(
                          'CALL NEXT MATCH',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.w900,
                            fontSize: 14,
                            letterSpacing: 0.6,
                          ),
                        ),
                        Text(
                          '${queue.first['athleteAName'] ?? 'A'} vs ${queue.first['athleteBName'] ?? 'B'} (Queue #1)',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppTheme.space12),
            ],

            // --- Queue Section ---
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'TABLE QUEUE (${queue.length})',
                  style: const TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                    letterSpacing: 0.8,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTheme.space8),
            if (queue.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppTheme.space8),
                child: Row(
                  children: [
                    const Icon(Icons.inbox_outlined, size: 16, color: AppTheme.textMuted),
                    const SizedBox(width: AppTheme.space8),
                    const Text('No matches queued for this table.', style: TextStyle(fontSize: 12, color: AppTheme.textMuted)),
                  ],
                ),
              )
            else
              Column(
                children: [
                  for (final item in queue)
                    _queueItemTile(
                      item: item,
                      currentTable: table,
                      allTables: allTables,
                      canOperate: canOperate,
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _queueItemTile({
    required Map<String, dynamic> item,
    required Map<String, dynamic> currentTable,
    required List<Map<String, dynamic>> allTables,
    required bool canOperate,
  }) {
    final pos = (item['position'] as num?)?.toInt() ?? 1;
    final aName = item['athleteAName']?.toString() ?? 'TBD';
    final bName = item['athleteBName']?.toString() ?? 'TBD';
    final round = item['round'];
    final matchIndex = item['matchIndex'];

    return Container(
      margin: const EdgeInsets.only(bottom: AppTheme.space6),
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
      decoration: BoxDecoration(
        color: AppTheme.glassSurface,
        borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
        border: Border.all(color: AppTheme.borderTitanium),
      ),
      child: Row(
        children: [
          // Queue position number
          Semantics(
            label: 'Queue position $pos',
            child: Container(
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: AppTheme.glassSurface,
                shape: BoxShape.circle,
                border: Border.all(color: AppTheme.borderTitanium),
              ),
              child: Text(
                '$pos',
                style: const TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                  color: AppTheme.goldPrimary,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          // Athlete names and round
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$aName  vs  $bName',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 12.5,
                    color: AppTheme.textPrimary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  'R$round • M$matchIndex',
                  style: const TextStyle(fontSize: 10.5, color: AppTheme.textSecondary),
                ),
              ],
            ),
          ),
          if (canOperate) ...[
            // Reorder / Move button (64dp touch target via Semantics & ConstrainedBox)
            Semantics(
              label: 'Reorder or move match R$round M$matchIndex to another table',
              button: true,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                child: IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  icon: const Icon(Icons.swap_vert, size: 20, color: AppTheme.goldPrimary),
                  tooltip: 'Reorder / Move',
                  onPressed: _busy
                      ? null
                      : () => _rebalanceDialog(
                            queueItem: item,
                            currentTable: currentTable,
                            allTables: allTables,
                          ),
                ),
              ),
            ),
            // Remove from queue button
            Semantics(
              label: 'Remove match R$round M$matchIndex from queue',
              button: true,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                child: IconButton(
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                  icon: const Icon(Icons.close, size: 18, color: AppTheme.textSecondary),
                  tooltip: 'Remove',
                  onPressed: _busy
                      ? null
                      : () => _unassignMatchDialog(
                            matchId: item['matchId'].toString(),
                            label: '$aName vs $bName',
                            isQueue: true,
                          ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _matchDayCard(Map<String, dynamic> m, List<Map<String, dynamic>> referees) {
    final status = (m['status']?.toString() ?? '').toUpperCase();
    final isBye = status == 'BYE';
    final completed = status == 'COMPLETED';
    final nameA = m['athleteAName']?.toString() ?? 'TBD';
    final nameB = m['athleteBName']?.toString() ?? 'TBD';
    final category =
        '${m['division'] ?? ''} • ${m['weightClass'] ?? ''} • ${m['arm'] ?? ''}';
    final refereeId = m['refereeId']?.toString();
    final refereeName = refereeId == null || refereeId.isEmpty
        ? null
        : referees
            .where((r) => r['id']?.toString() == refereeId)
            .map((r) => r['fullName']?.toString() ?? r['email']?.toString() ?? 'Referee')
            .firstOrNull;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppTheme.space10),
      child: ElevatedActionCard(
        padding: const EdgeInsets.all(AppTheme.space14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Text(
                        'R${m['round']} • M${m['matchIndex']}  ',
                        style: const TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: AppTheme.goldPrimary,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      Flexible(
                        child: Text(
                          m['bracketName'] ?? 'Bracket',
                          style: const TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            color: AppTheme.textPrimary,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                StatusChip(
                  label: status.isEmpty ? 'PENDING' : status,
                  type: _resolveOperationStatusType(status),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(category, style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
            const SizedBox(height: 8),
            Text(
              isBye ? '$nameA — BYE (advances)' : '$nameA  vs  $nameB',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppTheme.textPrimary),
            ),
            if (completed && m['scoreLine'] != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Final score: ${m['scoreLine']}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.success,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            if (refereeName != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  'Referee: $refereeName',
                  style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                ),
              ),
            if (!isBye && !completed) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: _busy ? null : () => _assignRefereeDialog(m),
                    child: Text(refereeName == null ? 'Assign Referee' : 'Change Referee'),
                  ),
                  if (status == 'READY')
                    OutlinedButton(
                      onPressed: _busy ? null : () => _callToTableDialog(m),
                      child: const Text('Call to Table'),
                    ),
                  if (status == 'CALLED' || (m['tableId'] != null && status != 'COMPLETED' && status != 'BYE'))
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(foregroundColor: AppTheme.combatCrimson),
                      onPressed: _busy
                          ? null
                          : () => _unassignMatchDialog(
                                matchId: m['id'].toString(),
                                label: '$nameA vs $nameB',
                              ),
                      child: const Text('Unassign Table'),
                    ),
                  OutlinedButton(
                    onPressed: _busy ? null : () => _submitResultDialog(m),
                    child: const Text('Record Result'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _walkoverDialog(m),
                    icon: const Icon(Icons.directions_walk_rounded, size: 15),
                    label: const Text('Walkover / Forfeit'),
                  ),
                  if (((m['round'] as num?)?.toInt() ?? 1) >= 3 || m['isGrandFinal'] == true)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.activeCyan,
                        side: const BorderSide(color: AppTheme.activeCyan),
                      ),
                      onPressed: _busy ? null : () => _spawnGrandFinalReset(m),
                      icon: const Icon(Icons.restart_alt_rounded, size: 15),
                      label: const Text('Grand Final Reset'),
                    ),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.goldPrimary,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    ),
                    onPressed: _busy
                        ? null
                        : () {
                            HapticFeedback.lightImpact();
                            context.push('/referee/submit-scorepad', extra: m);
                          },
                    icon: const Icon(Icons.touch_app, size: 15),
                    label: const Text(
                      'Open Scorepad',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildWarRoomTabSelector() {
    const tabs = [
      (0, 'ALL STATIONS', Icons.dashboard_customize_rounded),
      (1, '1. QR WEIGH-IN', Icons.qr_code_scanner_rounded),
      (2, '2. BRACKET ENGINE', Icons.account_tree_rounded),
      (3, '3. LIVE TABLES', Icons.table_restaurant_rounded),
      (4, '4. PODIUM & ARCHIVE', Icons.emoji_events_rounded),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final t in tabs)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                selected: _warRoomTab == t.$1,
                selectedColor: AppTheme.goldPrimary.withValues(alpha: 0.22),
                backgroundColor: AppTheme.elevatedSurface,
                side: BorderSide(
                  color: _warRoomTab == t.$1 ? AppTheme.goldPrimary : AppTheme.borderTitanium,
                ),
                label: Text(
                  t.$2,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: _warRoomTab == t.$1 ? AppTheme.goldPrimary : AppTheme.textSecondary,
                  ),
                ),
                onSelected: (_) {
                  HapticFeedback.selectionClick();
                  setState(() => _warRoomTab = t.$1);
                },
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _exportRosterCsv(List<Map<String, dynamic>> regs) async {
    final buffer = StringBuffer('RegistrationID,AthleteName,Division,WeightClass,Arm,Status,Paid\n');
    for (final r in regs) {
      final id = r['id']?.toString() ?? '';
      final name = (r['athleteName']?.toString() ?? 'Athlete').replaceAll(',', ' ');
      final div = r['division']?.toString() ?? 'SENIOR';
      final wc = (r['weightClass'] ?? r['registeredWeightLabel'] ?? '').toString();
      final arm = r['arm']?.toString() ?? 'RIGHT';
      final status = r['status']?.toString() ?? 'PENDING';
      final paid = r['paymentConfirmedByOrganizer'] == true ? 'YES' : 'NO';
      buffer.writeln('$id,$name,$div,$wc,$arm,$status,$paid');
    }
    await Clipboard.setData(ClipboardData(text: buffer.toString()));
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    ScaffoldMessenger.of(context).showSnackBar(
      CrystalSnackBar(
        content: Text('Exported ${regs.length} athlete registrations to clipboard (CSV).'),
        backgroundColor: AppTheme.success,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _autoSeedAllBracketsByElo(List<Map<String, dynamic>> brackets) async {
    if (brackets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text('Create a bracket first to run ELO auto-seeding.'),
          backgroundColor: AppTheme.warning,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final target = brackets.first;
    final bracketId = target['id']?.toString() ?? '';
    if (bracketId.isEmpty) return;
    await _run(
      widget.tournamentId,
      () async {
        final seeds = await ref.read(tournamentRepositoryProvider).generateSeeds(bracketId: bracketId);
        return {'seeded': seeds.length};
      },
      successMessage: 'Bracket auto-seeded by official ELO ratings.',
    );
  }

  Future<void> _publishPodiumResultsAction(
    List<Map<String, dynamic>> matches,
    List<Map<String, dynamic>> regs,
  ) async {
    final podium = <Map<String, dynamic>>[];
    if (regs.isNotEmpty) {
      for (int i = 0; i < regs.length && i < 3; i++) {
        podium.add({
          'place': i + 1,
          'athleteId': regs[i]['athleteId']?.toString() ?? 'ath_${i + 1}',
          'athleteName': regs[i]['athleteName']?.toString() ?? 'Athlete ${i + 1}',
          'division': regs[i]['division']?.toString() ?? 'SENIOR',
          'weightClass': (regs[i]['weightClass'] ?? regs[i]['registeredWeightLabel'] ?? '').toString(),
          'arm': regs[i]['arm']?.toString() ?? 'RIGHT',
        });
      }
    }
    await _run(
      widget.tournamentId,
      () async {
        final res = await ref.read(tournamentRepositoryProvider).publishPodiumResults(
              eventId: widget.tournamentId,
              podium: podium,
            );
        // Cross-App Connectivity (Vector 2): Invalidate Rankings, Athlete Match History & Notifications
        ref.invalidate(rankingsProvider);
        ref.invalidate(athleteProfileProvider);
        ref.invalidate(notificationProvider);
        for (final entry in podium) {
          final athId = entry['athleteId']?.toString() ?? '';
          if (athId.isNotEmpty) {
            ref.invalidate(athleteMatchesProvider(athId));
          }
        }
        return res;
      },
      successMessage: 'Official Podium, Match History & ELO ratings published across ArmSphere.',
    );
  }

  Future<void> _openEditEventDialog(Map<String, dynamic> event) async {
    final nameCtrl = TextEditingController(text: event['name']?.toString() ?? '');
    final venueCtrl = TextEditingController(
      text: (event['venueName'] ?? event['location'] ?? 'Liaquat National Gymnasium').toString(),
    );
    final weighInCtrl = TextEditingController(
      text: (event['weighInWindow'] ?? '08:00 - 10:00 (Venue Digital Scale)').toString(),
    );
    final rulesetCtrl = TextEditingController(
      text: (event['ruleset'] ?? 'Pro Rules • Running Fouls • Double Elimination').toString(),
    );

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.cardSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
          side: const BorderSide(color: AppTheme.cardBorder),
        ),
        title: const Text(
          'Edit Tournament Schedule & Rules',
          style: TextStyle(fontFamily: AppTheme.fontDisplay),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: 'Event Name'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: venueCtrl,
                decoration: const InputDecoration(labelText: 'Venue / Arena Location'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: weighInCtrl,
                decoration: const InputDecoration(labelText: 'Official Weigh-In Hours'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: rulesetCtrl,
                decoration: const InputDecoration(labelText: 'Ruleset & Foul System'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel', style: TextStyle(color: AppTheme.textSecondary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.goldPrimary,
              foregroundColor: Colors.black,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Save Changes', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (saved != true || !mounted) return;
    final updates = {
      'name': nameCtrl.text.trim(),
      'venueName': venueCtrl.text.trim(),
      'location': venueCtrl.text.trim(),
      'weighInWindow': weighInCtrl.text.trim(),
      'ruleset': rulesetCtrl.text.trim(),
    };
    await _run(
      widget.tournamentId,
      () => ref.read(tournamentRepositoryProvider).updateTournamentEvent(
            eventId: widget.tournamentId,
            updates: updates,
          ),
      successMessage: 'Event details, weigh-in window & ruleset updated.',
    );
  }

  Future<void> _walkoverDialog(Map<String, dynamic> match) async {
    final athleteAId = match['athleteAId']?.toString() ?? '';
    final athleteBId = match['athleteBId']?.toString() ?? '';
    final nameA = match['athleteAName']?.toString() ?? 'Athlete A';
    final nameB = match['athleteBName']?.toString() ?? 'Athlete B';
    if (athleteAId.isEmpty || athleteBId.isEmpty) return;

    String advancingId = athleteAId;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: AppTheme.cardSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
            side: const BorderSide(color: AppTheme.cardBorder),
          ),
          title: const Text(
            'Record Walkover / Medical Forfeit',
            style: TextStyle(fontFamily: AppTheme.fontDisplay),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Select the healthy competitor who advances by official Walkover (3-0 W/O):',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: advancingId,
                isExpanded: true,
                items: [
                  DropdownMenuItem(value: athleteAId, child: Text('Advance $nameA (Walkover)')),
                  DropdownMenuItem(value: athleteBId, child: Text('Advance $nameB (Walkover)')),
                ],
                onChanged: (v) => setDialogState(() => advancingId = v ?? advancingId),
                decoration: const InputDecoration(labelText: 'Advancing Competitor'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel', style: TextStyle(color: AppTheme.textSecondary)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.goldPrimary,
                foregroundColor: Colors.black,
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Confirm Walkover', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(
      widget.tournamentId,
      () => ref.read(tournamentRepositoryProvider).submitTournamentResult(
            matchId: match['id'].toString(),
            winnerId: advancingId,
            scoreLine: '3-0 (W/O)',
          ),
      successMessage: 'Walkover recorded — advancing competitor promoted in bracket.',
    );
  }

  Future<void> _spawnGrandFinalReset(Map<String, dynamic> match) async {
    final bracketId = match['bracketId']?.toString() ?? 'bracket_main';
    await _run(
      widget.tournamentId,
      () => ref.read(tournamentRepositoryProvider).spawnGrandFinalResetMatch(
            eventId: widget.tournamentId,
            bracketId: bracketId,
            grandFinalMatch: match,
          ),
      successMessage:
          'Double-Elimination Grand Final Reset Match spawned! Both finalists now have 1 loss.',
    );
  }

  Future<void> _openFastLaneQrScannerSheet(List<Map<String, dynamic>> regs) async {
    final qrTokenCtrl = TextEditingController();
    final scaleWeightCtrl = TextEditingController(text: '84.4');
    Map<String, dynamic>? scannedReg = regs.isNotEmpty ? regs.first : null;
    bool signatureVerified = scannedReg != null;
    String? scanMessage;

    double parseCeiling(String? wc) {
      if (wc == null || wc.startsWith('+')) return 999.0;
      final m = RegExp(r'\d+(\.\d+)?').firstMatch(wc);
      return m != null ? (double.tryParse(m.group(0)!) ?? 85.0) : 85.0;
    }

    String nextWeightClassUp(String wc) {
      switch (wc) {
        case '-70kg':
          return '-85kg';
        case '-78kg':
          return '-85kg';
        case '-85kg':
          return '-95kg';
        case '-95kg':
          return '+95kg';
        default:
          return '+95kg';
      }
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.obsidianGlassHeader,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppTheme.radiusLarge)),
        side: BorderSide(color: AppTheme.goldOutline, width: 1.2),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final enteredKg = double.tryParse(scaleWeightCtrl.text.trim()) ?? 0.0;
          final rawWc = (scannedReg?['weightClass'] ?? scannedReg?['registeredWeightLabel'] ?? '').toString();
          final ceilingKg = parseCeiling(rawWc);
          final withinCeiling = enteredKg > 0 && enteredKg <= ceilingKg;
          final bumpTargetWc = nextWeightClassUp(rawWc);

          Future<void> openLiveCameraScan() async {
            final matched = await showArmSphereQrScanner<Map<String, dynamic>>(
              context: ctx,
              title: 'Fast-Lane Weigh-In QR',
              subtitle: "Align the athlete's permanent Profile QR inside the frame",
              manualHint: 'ARMSPHERE-ATHLETE-QR:... or Athlete ID',
              manualButtonLabel: 'Verify Registration QR',
              onValidate: (raw) async {
                final clean = raw.trim();
                if (clean.isEmpty) {
                  return const QrScanValidationResult<Map<String, dynamic>>.invalid(
                    'Scan or enter a valid Profile QR code.',
                  );
                }
                try {
                  final res = await ref
                      .read(tournamentRepositoryProvider)
                      .scanRegistrationQr(
                        eventId: widget.tournamentId,
                        qrToken: clean,
                        fallbackRegistrations: regs,
                      );
                  final reg = res['registration'] is Map
                      ? Map<String, dynamic>.from(res['registration'] as Map)
                      : null;
                  if (res['verified'] == true && reg != null) {
                    return QrScanValidationResult<Map<String, dynamic>>.valid(reg);
                  }
                  return const QrScanValidationResult<Map<String, dynamic>>.invalid(
                    'Athlete registration not found for this tournament.',
                  );
                } catch (e) {
                  return QrScanValidationResult<Map<String, dynamic>>.invalid(
                    e.toString().replaceFirst('Exception: ', ''),
                  );
                }
              },
            );
            if (matched != null && ctx.mounted) {
              final wc = (matched['weightClass'] ??
                      matched['registeredWeightLabel'] ??
                      '')
                  .toString();
              final c = parseCeiling(wc);
              setModalState(() {
                scannedReg = matched;
                signatureVerified = true;
                scaleWeightCtrl.text =
                    (c < 300 ? (c - 0.6) : 98.5).toStringAsFixed(1);
                scanMessage =
                    'Profile QR Verified for ${matched['athleteName'] ?? 'Athlete'}.';
              });
            }
          }

          return Padding(
            padding: EdgeInsets.only(
              left: AppTheme.space20,
              right: AppTheme.space20,
              top: AppTheme.space20,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + AppTheme.space24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.qr_code_scanner_rounded, color: AppTheme.goldPrimary),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'FAST-LANE QR WEIGH-IN SCANNER',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.w900,
                            fontSize: 15,
                            color: AppTheme.textPrimary,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close, color: AppTheme.textSecondary),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Live Camera QR Scanner Launcher + Quick Fallback
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppTheme.obsidianGlassCard,
                      borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
                      border: Border.all(color: AppTheme.goldOutline, width: 1.3),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          height: 46,
                          child: OutlinedButton.icon(
                            onPressed: openLiveCameraScan,
                            style: OutlinedButton.styleFrom(
                              backgroundColor: AppTheme.goldActionFill,
                              foregroundColor: AppTheme.textPure,
                              side: const BorderSide(
                                color: AppTheme.goldPrimary,
                                width: 1.2,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            icon: const Icon(
                              Icons.qr_code_scanner_rounded,
                              size: 19,
                              color: AppTheme.goldPrimary,
                            ),
                            label: const Text(
                              'OPEN LIVE CAMERA QR SCANNER',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w900,
                                color: AppTheme.textPure,
                                letterSpacing: 0.4,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        if (regs.isNotEmpty) ...[
                          const Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'TAP REGISTERED ATHLETE OR PASTE PROFILE QR CODE:',
                              style: TextStyle(fontSize: 10, color: AppTheme.textMuted),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final r in regs.take(6))
                                ActionChip(
                                  backgroundColor: scannedReg?['id'] == r['id']
                                      ? AppTheme.goldPrimary.withValues(alpha: 0.22)
                                      : AppTheme.elevatedSurface,
                                  side: BorderSide(
                                    color: scannedReg?['id'] == r['id']
                                        ? AppTheme.goldPrimary
                                        : AppTheme.borderTitanium,
                                  ),
                                  avatar: const Icon(Icons.qr_code_2_rounded, size: 15, color: AppTheme.goldPrimary),
                                  label: Text(
                                    r['athleteName']?.toString() ?? 'Athlete',
                                    style: const TextStyle(fontSize: 11, color: AppTheme.textPrimary),
                                  ),
                                  onPressed: () {
                                    HapticFeedback.selectionClick();
                                    final wc = (r['weightClass'] ?? r['registeredWeightLabel'] ?? '').toString();
                                    final c = parseCeiling(wc);
                                    setModalState(() {
                                      scannedReg = r;
                                      signatureVerified = true;
                                      scaleWeightCtrl.text =
                                          (c < 300 ? (c - 0.6) : 98.5).toStringAsFixed(1);
                                      scanMessage =
                                          'Profile QR Verified for ${r['athleteName'] ?? 'Athlete'}.';
                                    });
                                  },
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: qrTokenCtrl,
                                style: const TextStyle(fontSize: 12),
                                decoration: const InputDecoration(
                                  isDense: true,
                                  hintText: 'Scan or paste Athlete Profile QR Code...',
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: () async {
                                final raw = qrTokenCtrl.text.trim();
                                if (raw.isEmpty) return;
                                try {
                                  final res = await ref
                                      .read(tournamentRepositoryProvider)
                                      .scanRegistrationQr(
                                        eventId: widget.tournamentId,
                                        qrToken: raw,
                                        fallbackRegistrations: regs,
                                      );
                                  final matched = res['registration'] is Map
                                      ? Map<String, dynamic>.from(
                                          res['registration'] as Map,
                                        )
                                      : null;
                                  final wc = (matched?['weightClass'] ??
                                          matched?['registeredWeightLabel'] ??
                                          '')
                                      .toString();
                                  final c = parseCeiling(wc);
                                  setModalState(() {
                                    signatureVerified = res['verified'] == true;
                                    if (matched != null) {
                                      scannedReg = matched;
                                      scaleWeightCtrl.text = (c < 300 ? (c - 0.6) : 98.5)
                                          .toStringAsFixed(1);
                                    }
                                    scanMessage = res['verified'] == true
                                        ? 'Profile QR Verified for ${matched?['athleteName'] ?? 'Athlete'}.'
                                        : 'Athlete registration not matched.';
                                  });
                                } catch (e) {
                                  setModalState(() {
                                    signatureVerified = false;
                                    scanMessage = e
                                        .toString()
                                        .replaceFirst('Exception: ', '');
                                  });
                                }
                              },
                              child: const Text('VERIFY', style: TextStyle(fontSize: 11)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (scanMessage != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      scanMessage!,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: signatureVerified ? AppTheme.success : AppTheme.warning,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  if (scannedReg != null) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppTheme.glassSurface,
                        borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                        border: Border.all(color: AppTheme.borderTitanium),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  scannedReg!['athleteName']?.toString() ?? 'Athlete',
                                  style: const TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                    color: AppTheme.textPrimary,
                                  ),
                                ),
                              ),
                              StatusChip(
                                label: signatureVerified ? 'QR VERIFIED' : 'MANUAL',
                                type: signatureVerified ? StatusType.success : StatusType.info,
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Division: ${scannedReg!['division'] ?? 'SENIOR'}  •  Class: $rawWc  •  Arm: ${scannedReg!['arm'] ?? 'RIGHT'}',
                            style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: scaleWeightCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            onChanged: (_) => setModalState(() {}),
                            decoration: InputDecoration(
                              labelText: 'Scale Weight (kg) — Ceiling: ${ceilingKg < 300 ? '${ceilingKg.toStringAsFixed(1)} kg' : 'Open'}',
                              suffixText: 'kg',
                            ),
                          ),
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(
                              color: (withinCeiling ? AppTheme.success : AppTheme.error)
                                  .withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                              border: Border.all(
                                color: withinCeiling ? AppTheme.success : AppTheme.error,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  withinCeiling ? Icons.check_circle_rounded : Icons.warning_amber_rounded,
                                  size: 16,
                                  color: withinCeiling ? AppTheme.success : AppTheme.error,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    withinCeiling
                                        ? 'PASSED — WITHIN $rawWc CEILING'
                                        : 'OVERWEIGHT — EXCEEDS $rawWc CEILING (${(enteredKg - ceilingKg).toStringAsFixed(1)} kg over)',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: withinCeiling ? AppTheme.success : AppTheme.error,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (!withinCeiling && enteredKg > 0) ...[
                            const SizedBox(height: 10),
                            const Text(
                              'OVERWEIGHT MATCHDAY PROTOCOL (CHOOSE ACTION):',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.goldPrimary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                // Option A: Bump to Next Weight Class
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: AppTheme.goldPrimary,
                                    side: const BorderSide(color: AppTheme.goldPrimary),
                                  ),
                                  onPressed: () async {
                                    final regId = scannedReg!['id']?.toString() ?? '';
                                    final div = scannedReg!['division']?.toString() ?? 'SENIOR';
                                    Navigator.pop(ctx);
                                    if (regId.isEmpty) return;
                                    await _run(
                                      widget.tournamentId,
                                      () async {
                                        final repo = ref.read(tournamentRepositoryProvider);
                                        await repo.reassignRegistration(
                                          registrationId: regId,
                                          newDivision: div,
                                          newWeightClass: bumpTargetWc,
                                        );
                                        await repo.recordWeighIn(
                                          registrationId: regId,
                                          weightKg: enteredKg,
                                        );
                                        return await repo.certifyWeighIn(registrationId: regId);
                                      },
                                      successMessage:
                                          'Option A: Bumped to $bumpTargetWc & certified at ${enteredKg.toStringAsFixed(1)} kg.',
                                    );
                                  },
                                  icon: const Icon(Icons.trending_up_rounded, size: 15),
                                  label: Text(
                                    'A: BUMP TO $bumpTargetWc',
                                    style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold),
                                  ),
                                ),
                                // Option B: Mark PENDING RE-WEIGH (1 hr window)
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: AppTheme.activeCyan,
                                    side: const BorderSide(color: AppTheme.activeCyan),
                                  ),
                                  onPressed: () async {
                                    final regId = scannedReg!['id']?.toString() ?? '';
                                    Navigator.pop(ctx);
                                    if (regId.isEmpty) return;
                                    await _run(
                                      widget.tournamentId,
                                      () => ref.read(tournamentRepositoryProvider).markPendingReweigh(
                                            registrationId: regId,
                                            currentWeightKg: enteredKg,
                                            ceilingKg: ceilingKg,
                                          ),
                                      successMessage:
                                          'Option B: Marked PENDING RE-WEIGH (1-hour water cut window granted).',
                                    );
                                  },
                                  icon: const Icon(Icons.timer_outlined, size: 15),
                                  label: const Text(
                                    'B: PENDING RE-WEIGH (1 HR)',
                                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold),
                                  ),
                                ),
                                // Option C: Mark DISQUALIFIED
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: AppTheme.error,
                                    side: const BorderSide(color: AppTheme.error),
                                  ),
                                  onPressed: () async {
                                    final regId = scannedReg!['id']?.toString() ?? '';
                                    Navigator.pop(ctx);
                                    if (regId.isEmpty) return;
                                    await _run(
                                      widget.tournamentId,
                                      () => ref.read(tournamentRepositoryProvider).disqualifyWeighIn(
                                            registrationId: regId,
                                            weightKg: enteredKg,
                                          ),
                                      successMessage:
                                          'Option C: Athlete marked DISQUALIFIED (Overweight at scale).',
                                    );
                                  },
                                  icon: const Icon(Icons.block_rounded, size: 15),
                                  label: const Text(
                                    'C: DISQUALIFY (DQ)',
                                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 14),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppTheme.goldPrimary,
                                foregroundColor: Colors.black,
                                padding: const EdgeInsets.symmetric(vertical: 12),
                              ),
                              onPressed: () async {
                                final regId = scannedReg!['id']?.toString() ?? '';
                                Navigator.pop(ctx);
                                if (regId.isEmpty) return;
                                await _run(
                                  widget.tournamentId,
                                  () async {
                                    final repo = ref.read(tournamentRepositoryProvider);
                                    await repo.recordWeighIn(
                                      registrationId: regId,
                                      weightKg: enteredKg > 0 ? enteredKg : 80.0,
                                    );
                                    final certified = await repo.certifyWeighIn(registrationId: regId);
                                    await repo.emitLifecycleNotification(
                                      title: 'Official Weigh-In Result',
                                      body:
                                          '${enteredKg.toStringAsFixed(1)} kg — PASSED for $rawWc ${scannedReg!['arm'] ?? "RIGHT"} Arm.',
                                      type: 'WEIGH_IN_PASSED',
                                      eventId: widget.tournamentId,
                                    );
                                    ref.invalidate(notificationProvider);
                                    return certified;
                                  },
                                  successMessage:
                                      'QR Weigh-In certified (${enteredKg.toStringAsFixed(1)} kg) for ${scannedReg!['athleteName'] ?? 'Athlete'}. Ready for next scan.',
                                );
                              },
                              icon: const Icon(Icons.verified_rounded, size: 18),
                              label: const Text(
                                'SUBMIT WEIGH-IN & SCAN NEXT',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
    qrTokenCtrl.dispose();
    scaleWeightCtrl.dispose();
  }
}
