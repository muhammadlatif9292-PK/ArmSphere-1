import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/providers/state_providers.dart';
import '../../../core/theme/app_theme.dart';

Future<bool?> showTournamentPaymentSheet({
  required BuildContext context,
  required WidgetRef ref,
  required String eventId,
  required String registrationId,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.obsidian,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => _TournamentPaymentSheet(
      eventId: eventId,
      registrationId: registrationId,
    ),
  );
}

class _TournamentPaymentSheet extends ConsumerStatefulWidget {
  final String eventId;
  final String registrationId;

  const _TournamentPaymentSheet({
    required this.eventId,
    required this.registrationId,
  });

  @override
  ConsumerState<_TournamentPaymentSheet> createState() =>
      _TournamentPaymentSheetState();
}

class _TournamentPaymentSheetState
    extends ConsumerState<_TournamentPaymentSheet> {
  final _referenceController = TextEditingController();
  final _picker = ImagePicker();
  Map<String, dynamic>? _options;
  Map<String, dynamic>? _existingPayment;
  XFile? _receipt;
  String? _selectedMethod;
  String? _error;
  bool _loading = true;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _referenceController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final repository = ref.read(tournamentRepositoryProvider);
      final results = await Future.wait([
        repository.getTournamentPaymentOptions(eventId: widget.eventId),
        repository.getMyTournamentPayment(eventId: widget.eventId),
      ]);
      if (!mounted) return;
      final options = results[0] as Map<String, dynamic>;
      final payment = results[1] as Map<String, dynamic>?;
      final methods = (options['methods'] as List? ?? const [])
          .map((method) => method.toString())
          .toList();
      setState(() {
        _options = options;
        _existingPayment = payment;
        _selectedMethod = methods.isNotEmpty ? methods.first : null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _errorMessage(error);
        _loading = false;
      });
    }
  }

  String _errorMessage(Object error) {
    final message = error.toString().replaceFirst(RegExp(r'^Exception: '), '');
    return message.length > 180 ? '${message.substring(0, 177)}...' : message;
  }

  Future<void> _pickReceipt() async {
    try {
      final image = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 1600,
      );
      if (!mounted || image == null) return;
      final bytes = await image.length();
      if (bytes > 5 * 1024 * 1024) {
        setState(() => _error = 'Choose a receipt image under 5 MB.');
        return;
      }
      setState(() {
        _receipt = image;
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    }
  }

  Future<void> _submit() async {
    final method = _selectedMethod;
    if (method == null) return;
    final cash = method == 'CASH_AT_VENUE';
    if (!cash && _referenceController.text.trim().length < 4) {
      setState(() => _error = 'Enter the transaction reference from your receipt.');
      return;
    }
    if (!cash && _receipt == null) {
      setState(() => _error = 'Upload a screenshot of the payment receipt.');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final image = _receipt;
      final mimeType = image == null
          ? null
          : (image.name.toLowerCase().endsWith('.png')
              ? 'image/png'
              : 'image/jpeg');
      await ref.read(tournamentRepositoryProvider).submitTournamentPayment(
            eventId: widget.eventId,
            registrationId: widget.registrationId,
            method: method,
            transactionReference:
                cash ? null : _referenceController.text.trim(),
            receiptMimeType: mimeType,
            receiptImageBase64:
                image == null ? null : base64Encode(await image.readAsBytes()),
          );
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _errorMessage(error);
        _submitting = false;
      });
    }
  }

  String _methodLabel(String method) {
    switch (method) {
      case 'RAAST':
        return 'Raast';
      case 'EASYPAISA':
        return 'EasyPaisa';
      case 'JAZZCASH':
        return 'JazzCash';
      case 'BANK_IBFT':
        return 'Bank IBFT';
      case 'CASH_AT_VENUE':
        return 'Cash at venue';
      default:
        return method;
    }
  }

  Future<void> _copy(String value, String label) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$label copied')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final methods = (_options?['methods'] as List? ?? const [])
        .map((method) => method.toString())
        .toList();
    final accounts = _options?['payoutAccounts'] is Map
        ? Map<String, dynamic>.from(_options!['payoutAccounts'] as Map)
        : const <String, dynamic>{};
    final amount = (_options?['amountPkr'] as num?)?.toInt() ?? 0;
    final currentStatus =
        _existingPayment?['status']?.toString().toUpperCase();
    final hasActivePayment = currentStatus == 'PENDING_VERIFICATION' ||
        currentStatus == 'VERIFIED' ||
        currentStatus == 'CASH_DUE_AT_VENUE';

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: _loading
            ? const SizedBox(
                height: 240,
                child: Center(
                  child: CircularProgressIndicator(color: AppTheme.goldPrimary),
                ),
              )
            : SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'TOURNAMENT PAYMENT',
                            style: TextStyle(
                              color: AppTheme.goldPrimary,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.1,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(context).maybePop(),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    Text(
                      'PKR $amount',
                      style: const TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (currentStatus == 'REJECTED') ...[
                      _PaymentMessage(
                        message:
                            'Payment rejected: ${_existingPayment?['reviewNotes'] ?? 'Please submit a new receipt.'}',
                        icon: Icons.error_outline_rounded,
                        color: AppTheme.crimson,
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (currentStatus == 'VERIFIED' ||
                        currentStatus == 'PENDING_VERIFICATION' ||
                        currentStatus == 'CASH_DUE_AT_VENUE')
                      _PaymentStatusCard(
                        status: currentStatus!,
                        reference:
                            _existingPayment?['transactionReference']?.toString(),
                      )
                    else if (methods.isEmpty)
                      const _PaymentMessage(
                        message:
                            'The organizer has not configured a payment method yet.',
                        icon: Icons.info_outline_rounded,
                      )
                    else ...[
                      const Text(
                        'Choose a method',
                        style: TextStyle(
                          color: AppTheme.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: methods.map((method) {
                          final selected = method == _selectedMethod;
                          return ChoiceChip(
                            label: Text(_methodLabel(method)),
                            selected: selected,
                            onSelected: _submitting
                                ? null
                                : (_) => setState(() => _selectedMethod = method),
                            selectedColor:
                                AppTheme.goldPrimary.withValues(alpha: 0.18),
                            labelStyle: TextStyle(
                              color: selected
                                  ? AppTheme.goldPrimary
                                  : AppTheme.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          );
                        }).toList(),
                      ),
                      if (_selectedMethod != 'CASH_AT_VENUE') ...[
                        const SizedBox(height: 16),
                        for (final entry in [
                          ('Raast ID', accounts['raastId']),
                          ('EasyPaisa', accounts['easypaisaNumber']),
                          ('JazzCash', accounts['jazzcashNumber']),
                          ('Bank IBAN', accounts['bankIban']),
                        ])
                          if (entry.$2 != null &&
                              entry.$2.toString().trim().isNotEmpty &&
                              _accountMatches(entry.$1))
                            _AccountRow(
                              label: entry.$1,
                              value: entry.$2.toString(),
                              onCopy: () => _copy(entry.$2.toString(), entry.$1),
                            ),
                        if ((accounts['bankName'] ?? '').toString().isNotEmpty)
                          _AccountRow(
                            label: 'Bank',
                            value: accounts['bankName'].toString(),
                          ),
                        if ((accounts['accountTitle'] ?? '').toString().isNotEmpty)
                          _AccountRow(
                            label: 'Account title',
                            value: accounts['accountTitle'].toString(),
                          ),
                        if ((accounts['instructions'] ?? '').toString().isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              accounts['instructions'].toString(),
                              style: const TextStyle(
                                color: AppTheme.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _referenceController,
                          enabled: !_submitting,
                          decoration: const InputDecoration(
                            labelText: 'Transaction ID / reference',
                            hintText: 'Enter the bank or wallet reference',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: _submitting ? null : _pickReceipt,
                          icon: Icon(_receipt == null
                              ? Icons.upload_file_rounded
                              : Icons.check_circle_outline_rounded),
                          label: Text(_receipt == null
                              ? 'Upload payment receipt'
                              : 'Receipt selected: ${_receipt!.name}'),
                        ),
                      ] else
                        const Padding(
                          padding: EdgeInsets.only(top: 14),
                          child: _PaymentMessage(
                            message:
                                'Pay the organizer at the venue. The payment remains due until they confirm receipt.',
                            icon: Icons.storefront_rounded,
                          ),
                        ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          style: const TextStyle(
                            color: AppTheme.crimson,
                            fontSize: 12,
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: _submitting ? null : _submit,
                          child: _submitting
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('Submit for verification'),
                        ),
                      ),
                    ],
                    if (_error != null && methods.isEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        style: const TextStyle(
                          color: AppTheme.crimson,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
      ),
    );
  }

  bool _accountMatches(String label) {
    switch (_selectedMethod) {
      case 'RAAST':
        return label == 'Raast ID';
      case 'EASYPAISA':
        return label == 'EasyPaisa';
      case 'JAZZCASH':
        return label == 'JazzCash';
      case 'BANK_IBFT':
        return label == 'Bank IBAN';
      default:
        return false;
    }
  }
}

class _AccountRow extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback? onCopy;

  const _AccountRow({
    required this.label,
    required this.value,
    this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(
            width: 102,
            child: Text(
              label,
              style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                color: AppTheme.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (onCopy != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: onCopy,
              icon: const Icon(Icons.copy_rounded, size: 16),
              tooltip: 'Copy $label',
            ),
        ],
      ),
    );
  }
}

class _PaymentStatusCard extends StatelessWidget {
  final String status;
  final String? reference;

  const _PaymentStatusCard({required this.status, this.reference});

  @override
  Widget build(BuildContext context) {
    final verified = status == 'VERIFIED';
    final label = switch (status) {
      'VERIFIED' => 'Payment verified',
      'CASH_DUE_AT_VENUE' => 'Cash due at venue',
      _ => 'Pending organizer verification',
    };
    return _PaymentMessage(
      message: reference == null || reference!.isEmpty
          ? label
          : '$label • $reference',
      icon: verified ? Icons.verified_rounded : Icons.hourglass_top_rounded,
      color: verified ? AppTheme.emerald : AppTheme.goldPrimary,
    );
  }
}

class _PaymentMessage extends StatelessWidget {
  final String message;
  final IconData icon;
  final Color color;

  const _PaymentMessage({
    required this.message,
    required this.icon,
    this.color = AppTheme.textSecondary,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.obsidianGlassCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.obsidianGlassBorder),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(color: AppTheme.textPrimary, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
