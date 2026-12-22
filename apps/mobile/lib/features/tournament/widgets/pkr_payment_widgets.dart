import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/motion/armsphere_motion_primitives.dart';
import '../../../core/providers/state_providers.dart';
import '../../../core/providers/tournament_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/forged_surface_card.dart';
import '../../../core/widgets/mythic_typography.dart';

/// Canonical UI payment status for an athlete's PKR tournament registration.
enum PkrPaymentUiStatus {
  free,
  awaitingSubmission,
  pendingVerification,
  cashDueAtVenue,
  verified,
  rejected,
}

/// Semantic accent tone resolved against [ArmSphereThemeTokens].
enum PkrPaymentStatusTone {
  neutral,
  primary,
  emerald,
  amber,
  crimson,
}

/// Immutable, truthful summary of an athlete's tournament payment state.
@immutable
class PkrRegistrationPaymentState {
  final PkrPaymentUiStatus status;
  final PkrPaymentStatusTone tone;
  final String chipLabel;
  final String shortActionLabel;
  final String? rejectionReason;
  final int amountPkr;
  final bool isWeighInCleared;
  final bool needsPaymentSubmission;
  final bool isPaidConfirmed;

  const PkrRegistrationPaymentState({
    required this.status,
    required this.tone,
    required this.chipLabel,
    required this.shortActionLabel,
    required this.amountPkr,
    required this.isWeighInCleared,
    required this.needsPaymentSubmission,
    required this.isPaidConfirmed,
    this.rejectionReason,
  });

  Color resolveColor(ArmSphereThemeTokens tokens) {
    switch (tone) {
      case PkrPaymentStatusTone.emerald:
        return tokens.semanticEmerald;
      case PkrPaymentStatusTone.amber:
        return tokens.semanticAmber;
      case PkrPaymentStatusTone.crimson:
        return tokens.combatCrimson;
      case PkrPaymentStatusTone.primary:
        return tokens.primaryAccent;
      case PkrPaymentStatusTone.neutral:
        return tokens.textSecondary;
    }
  }
}

/// Formats an integer PKR amount with comma grouping (e.g. `PKR 2,500`).
String formatPkrAmount(num? amount) {
  final rounded = (amount ?? 0).round();
  if (rounded <= 0) return 'FREE';
  final digits = rounded.toString();
  final buffer = StringBuffer();
  for (int i = 0; i < digits.length; i++) {
    final remaining = digits.length - i;
    if (i > 0 && remaining % 3 == 0) {
      buffer.write(',');
    }
    buffer.write(digits[i]);
  }
  return 'PKR ${buffer.toString()}';
}

/// Client-side normalization preview matching server TID normalization.
String normalizePkrReferenceClient(String raw) {
  return raw.trim().replaceAll(RegExp(r'[\s\-_]+'), '').toUpperCase();
}

int parsePkrFeeFromMaps(
  Map<String, dynamic>? primary, {
  Map<String, dynamic>? secondary,
}) {
  int? tryParse(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.round();
    final cleaned = value.toString().replaceAll(RegExp(r'[^0-9.]'), '');
    if (cleaned.isEmpty) return null;
    final parsed = double.tryParse(cleaned);
    return parsed?.round();
  }

  for (final map in [primary, secondary]) {
    if (map == null) continue;
    for (final key in [
      'paymentAmountPkr',
      'entryFeePkr',
      'amountPkr',
      'entryFee',
      'registrationFee',
    ]) {
      final parsed = tryParse(map[key]);
      if (parsed != null && parsed >= 0) return parsed;
    }
  }
  return 0;
}

/// Resolves truthful payment state for registration cards, Arena Next Competition,
/// My Competitions, and QR pass eligibility checks.
///
/// Never treats `PENDING_VERIFICATION`, `REJECTED`, or `AWAITING_SUBMISSION`
/// as cleared/paid/weigh-in ready.
PkrRegistrationPaymentState resolveRegistrationPaymentState(
  Map<String, dynamic> registration, {
  Map<String, dynamic>? event,
}) {
  final rawPaymentStatus =
      (registration['paymentStatus'] ?? '').toString().trim().toUpperCase();
  final rawRegStatus =
      (registration['status'] ?? '').toString().trim().toUpperCase();
  final amountPkr = parsePkrFeeFromMaps(registration, secondary: event);
  final confirmedByOrganizer = registration['paymentConfirmedByOrganizer'] == true;
  final rawRejectionReason = (registration['paymentRejectionReason'] ??
          registration['rejectionReason'] ??
          '')
      .toString()
      .trim();
  final rejectionReason =
      rawRejectionReason.isNotEmpty ? rawRejectionReason : null;

  if (rawPaymentStatus == 'REJECTED') {
    return PkrRegistrationPaymentState(
      status: PkrPaymentUiStatus.rejected,
      tone: PkrPaymentStatusTone.crimson,
      chipLabel: 'PAYMENT REJECTED — RESUBMIT',
      shortActionLabel: 'RESUBMIT PROOF',
      rejectionReason: rejectionReason,
      amountPkr: amountPkr,
      isWeighInCleared: false,
      needsPaymentSubmission: true,
      isPaidConfirmed: false,
    );
  }

  if (rawPaymentStatus == 'PENDING_VERIFICATION') {
    return PkrRegistrationPaymentState(
      status: PkrPaymentUiStatus.pendingVerification,
      tone: PkrPaymentStatusTone.amber,
      chipLabel: 'PAYMENT UNDER REVIEW',
      shortActionLabel: 'PAYMENT STATUS',
      amountPkr: amountPkr,
      isWeighInCleared: false,
      needsPaymentSubmission: false,
      isPaidConfirmed: false,
    );
  }

  if (rawPaymentStatus == 'CASH_DUE_AT_VENUE') {
    final feeTag = amountPkr > 0 ? ' • ${formatPkrAmount(amountPkr)}' : '';
    return PkrRegistrationPaymentState(
      status: PkrPaymentUiStatus.cashDueAtVenue,
      tone: PkrPaymentStatusTone.amber,
      chipLabel: 'CASH DUE AT VENUE$feeTag',
      shortActionLabel: 'PAY AT VENUE',
      amountPkr: amountPkr,
      isWeighInCleared: true,
      needsPaymentSubmission: false,
      isPaidConfirmed: false,
    );
  }

  if (rawPaymentStatus == 'VERIFIED' ||
      (confirmedByOrganizer && amountPkr > 0)) {
    return PkrRegistrationPaymentState(
      status: PkrPaymentUiStatus.verified,
      tone: PkrPaymentStatusTone.emerald,
      chipLabel: 'PAID & CONFIRMED',
      shortActionLabel: 'WEIGH-IN QR',
      amountPkr: amountPkr,
      isWeighInCleared: true,
      needsPaymentSubmission: false,
      isPaidConfirmed: true,
    );
  }

  if (rawPaymentStatus == 'AWAITING_SUBMISSION' ||
      rawRegStatus == 'PENDING_PAYMENT') {
    final feeTag = amountPkr > 0 ? ' • ${formatPkrAmount(amountPkr)}' : '';
    return PkrRegistrationPaymentState(
      status: PkrPaymentUiStatus.awaitingSubmission,
      tone: PkrPaymentStatusTone.amber,
      chipLabel: 'PAYMENT REQUIRED$feeTag',
      shortActionLabel: 'SUBMIT PAYMENT',
      amountPkr: amountPkr,
      isWeighInCleared: false,
      needsPaymentSubmission: true,
      isPaidConfirmed: false,
    );
  }

  if (rawPaymentStatus == 'FREE' || amountPkr <= 0) {
    return const PkrRegistrationPaymentState(
      status: PkrPaymentUiStatus.free,
      tone: PkrPaymentStatusTone.emerald,
      chipLabel: 'FREE ENTRY',
      shortActionLabel: 'WEIGH-IN QR',
      amountPkr: 0,
      isWeighInCleared: true,
      needsPaymentSubmission: false,
      isPaidConfirmed: false,
    );
  }

  // Paid event where registration was already approved via legacy flow
  // (CONFIRMED is the canonical backend confirmation status; explicit pending
  // or rejected payment statuses above always take precedence).
  if (rawRegStatus == 'CONFIRMED' ||
      rawRegStatus == 'APPROVED' ||
      rawRegStatus == 'CHECKED_IN' ||
      rawRegStatus == 'WEIGHED_IN' ||
      rawRegStatus == 'VERIFIED') {
    return PkrRegistrationPaymentState(
      status: PkrPaymentUiStatus.verified,
      tone: PkrPaymentStatusTone.emerald,
      chipLabel: 'PAID & CONFIRMED',
      shortActionLabel: 'WEIGH-IN QR',
      amountPkr: amountPkr,
      isWeighInCleared: true,
      needsPaymentSubmission: false,
      isPaidConfirmed: true,
    );
  }

  return PkrRegistrationPaymentState(
    status: PkrPaymentUiStatus.awaitingSubmission,
    tone: PkrPaymentStatusTone.amber,
    chipLabel: 'PAYMENT REQUIRED • ${formatPkrAmount(amountPkr)}',
    shortActionLabel: 'SUBMIT PAYMENT',
    amountPkr: amountPkr,
    isWeighInCleared: false,
    needsPaymentSubmission: true,
    isPaidConfirmed: false,
  );
}

/// Extracts strictly organizer-enabled payment methods from backend options payload.
List<Map<String, dynamic>> extractEnabledPkrMethods(
  Map<String, dynamic> paymentOptions,
) {
  final raw = paymentOptions['enabledMethods'];
  if (raw is! List) return const <Map<String, dynamic>>[];
  return raw
      .whereType<Map>()
      .map((item) => Map<String, dynamic>.from(item))
      .where((item) => (item['method'] ?? '').toString().trim().isNotEmpty)
      .toList();
}

/// Compact semantic status chip for payment states.
class PkrPaymentStatusChip extends StatelessWidget {
  final PkrRegistrationPaymentState paymentState;
  final bool compact;

  const PkrPaymentStatusChip({
    super.key,
    required this.paymentState,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final accent = paymentState.resolveColor(tokens);
    final IconData icon = switch (paymentState.status) {
      PkrPaymentUiStatus.verified => Icons.verified_rounded,
      PkrPaymentUiStatus.free => Icons.check_circle_outline_rounded,
      PkrPaymentUiStatus.pendingVerification => Icons.hourglass_top_rounded,
      PkrPaymentUiStatus.cashDueAtVenue => Icons.payments_outlined,
      PkrPaymentUiStatus.rejected => Icons.error_outline_rounded,
      PkrPaymentUiStatus.awaitingSubmission => Icons.account_balance_wallet_outlined,
    };

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 4 : 5,
      ),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: accent.withValues(alpha: 0.48), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: compact ? 12 : 14, color: accent),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              paymentState.chipLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: compact ? 9.5 : 10.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
                color: accent,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Payload passed when an athlete submits a manual PKR payment from the UI.
class PkrPaymentSubmitPayload {
  final String paymentMethod;
  final String? transactionReference;
  final String? receiptImageBase64;
  final String? receiptMimeType;
  final String? receiptFileName;

  const PkrPaymentSubmitPayload({
    required this.paymentMethod,
    this.transactionReference,
    this.receiptImageBase64,
    this.receiptMimeType,
    this.receiptFileName,
  });
}

/// Picked receipt image payload used by [PkrPaymentSubmissionPanel].
class PkrPickedReceipt {
  final Uint8List bytes;
  final String mimeType;
  final String fileName;

  const PkrPickedReceipt({
    required this.bytes,
    required this.mimeType,
    required this.fileName,
  });
}

/// Athlete Manual PKR Payment Submission Panel.
///
/// Renders ONLY organizer-enabled methods, copyable receiving details with haptic
/// feedback, electronic transfer TID + JPEG/PNG receipt upload, clean Cash at
/// Venue selection (zero ref/receipt required), truthful status banners, and
/// Rejected resubmission support.
class PkrPaymentSubmissionPanel extends StatefulWidget {
  final int entryFeePkr;
  final Map<String, dynamic> paymentOptions;
  final PkrRegistrationPaymentState paymentState;
  final Map<String, dynamic>? latestSubmission;
  final bool isSubmitting;
  final Future<void> Function(PkrPaymentSubmitPayload payload) onSubmitPayment;
  final Future<PkrPickedReceipt?> Function()? onPickReceipt;

  const PkrPaymentSubmissionPanel({
    super.key,
    required this.entryFeePkr,
    required this.paymentOptions,
    required this.paymentState,
    required this.onSubmitPayment,
    this.latestSubmission,
    this.isSubmitting = false,
    this.onPickReceipt,
  });

  @override
  State<PkrPaymentSubmissionPanel> createState() =>
      _PkrPaymentSubmissionPanelState();
}

class _PkrPaymentSubmissionPanelState extends State<PkrPaymentSubmissionPanel> {
  final TextEditingController _tidController = TextEditingController();
  final ImagePicker _picker = ImagePicker();
  String? _selectedMethod;
  PkrPickedReceipt? _pickedReceipt;
  String? _localValidationError;
  bool _showResubmitForm = false;
  String? _copiedFieldKey;

  @override
  void initState() {
    super.initState();
    _syncDefaultSelectedMethod();
    if (widget.paymentState.status == PkrPaymentUiStatus.rejected) {
      _showResubmitForm = false;
    }
  }

  @override
  void didUpdateWidget(covariant PkrPaymentSubmissionPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncDefaultSelectedMethod();
  }

  void _syncDefaultSelectedMethod() {
    final methods = extractEnabledPkrMethods(widget.paymentOptions);
    if (methods.isEmpty) {
      _selectedMethod = null;
      return;
    }
    final validCodes = methods.map((m) => m['method'].toString()).toSet();
    if (_selectedMethod == null || !validCodes.contains(_selectedMethod)) {
      _selectedMethod = methods.first['method'].toString();
    }
  }

  @override
  void dispose() {
    _tidController.dispose();
    super.dispose();
  }

  Future<void> _copyField(
    String label,
    String value, {
    bool emitHaptic = true,
  }) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (emitHaptic) {
      await HapticFeedback.selectionClick();
    }
    if (!mounted) return;
    showCrystalSnackBar(
      context,
      message: 'Copied $label',
      type: CrystalToastType.success,
    );
  }

  Future<void> _pickReceiptImage() async {
    setState(() => _localValidationError = null);
    try {
      if (widget.onPickReceipt != null) {
        final custom = await widget.onPickReceipt!();
        if (custom != null && mounted) {
          setState(() => _pickedReceipt = custom);
        }
        return;
      }

      final file = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1800,
        imageQuality: 85,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.lengthInBytes > 5 * 1024 * 1024) {
        if (mounted) {
          setState(() {
            _localValidationError =
                'Receipt image exceeds 5 MB limit. Please pick a smaller JPEG or PNG screenshot.';
          });
        }
        return;
      }
      final lower = file.name.toLowerCase();
      final mimeType = lower.endsWith('.png') ? 'image/png' : 'image/jpeg';
      if (mounted) {
        setState(() {
          _pickedReceipt = PkrPickedReceipt(
            bytes: bytes,
            mimeType: mimeType,
            fileName: file.name,
          );
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _localValidationError =
              'Could not open receipt image. Please select a JPEG or PNG screenshot.';
        });
      }
    }
  }

  Future<void> _handleSubmit() async {
    final method = _selectedMethod;
    if (method == null || method.isEmpty) {
      setState(() => _localValidationError = 'Please select an enabled payment method.');
      return;
    }

    if (method == 'CASH_AT_VENUE') {
      setState(() => _localValidationError = null);
      await widget.onSubmitPayment(
        const PkrPaymentSubmitPayload(paymentMethod: 'CASH_AT_VENUE'),
      );
      return;
    }

    final rawTid = _tidController.text.trim();
    final normalized = normalizePkrReferenceClient(rawTid);
    if (normalized.length < 4) {
      setState(() {
        _localValidationError =
            'Enter a valid transaction reference / TID (at least 4 characters).';
      });
      return;
    }
    if (_pickedReceipt == null) {
      setState(() {
        _localValidationError =
            'Upload a JPEG or PNG payment receipt screenshot before submitting.';
      });
      return;
    }

    setState(() => _localValidationError = null);
    await widget.onSubmitPayment(
      PkrPaymentSubmitPayload(
        paymentMethod: method,
        transactionReference: rawTid,
        receiptImageBase64: base64Encode(_pickedReceipt!.bytes),
        receiptMimeType: _pickedReceipt!.mimeType,
        receiptFileName: _pickedReceipt!.fileName,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final methods = extractEnabledPkrMethods(widget.paymentOptions);
    final instructions =
        (widget.paymentOptions['paymentInstructions'] ?? '').toString().trim();
    final feeText = formatPkrAmount(widget.entryFeePkr);
    final status = widget.paymentState.status;

    // Terminal / waiting status views
    if (status == PkrPaymentUiStatus.verified) {
      return ForgedSurfaceCard(
        edgeAccentColor: tokens.semanticEmerald,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                WaxSealAuthorityStamp(
                  child: Icon(Icons.verified_rounded, color: tokens.semanticEmerald, size: 20),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: StaticSafeNameText(
                    'PAID & CONFIRMED',
                    maxLines: 1,
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: tokens.semanticEmerald,
                    ),
                  ),
                ),
                TabularMetricText(
                  feeText,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: tokens.textPure,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Your PKR entry payment has been verified by the tournament organizer. You are cleared for official weigh-in.',
              style: TextStyle(
                fontFamily: AppTheme.fontBody,
                fontSize: 12.5,
                height: 1.4,
                color: tokens.textSecondary,
              ),
            ),
          ],
        ),
      );
    }

    if (status == PkrPaymentUiStatus.pendingVerification) {
      final latestRef =
          (widget.latestSubmission?['normalizedReference'] ??
                  widget.latestSubmission?['transactionReference'] ??
                  '')
              .toString()
              .trim();
      final latestMethod =
          (widget.latestSubmission?['paymentMethod'] ?? '').toString().trim();
      return ForgedSurfaceCard(
        edgeAccentColor: tokens.semanticAmber,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.hourglass_top_rounded, color: tokens.semanticAmber, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: StaticSafeNameText(
                    'PAYMENT UNDER REVIEW',
                    maxLines: 1,
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: tokens.semanticAmber,
                    ),
                  ),
                ),
                TabularMetricText(
                  feeText,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: tokens.textPure,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Your transfer receipt has been submitted for manual organizer verification. Entry confirmation and weigh-in clearance unlock once approved.',
              style: TextStyle(
                fontFamily: AppTheme.fontBody,
                fontSize: 12.5,
                height: 1.4,
                color: tokens.textSecondary,
              ),
            ),
            if (latestMethod.isNotEmpty || latestRef.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: tokens.canvas.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: tokens.cardBorder),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        latestMethod.isNotEmpty
                            ? 'Method: ${latestMethod.replaceAll('_', ' ')}'
                            : 'Manual PKR Transfer',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTheme.fontBody,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                    if (latestRef.isNotEmpty)
                      TabularMetricText(
                        'TID: $latestRef',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: tokens.primaryAccent,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      );
    }

    if (status == PkrPaymentUiStatus.cashDueAtVenue) {
      return ForgedSurfaceCard(
        edgeAccentColor: tokens.semanticAmber,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.payments_outlined, color: tokens.semanticAmber, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: StaticSafeNameText(
                    'CASH DUE AT VENUE',
                    maxLines: 1,
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: tokens.semanticAmber,
                    ),
                  ),
                ),
                TabularMetricText(
                  feeText,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: tokens.textPure,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'No online transfer or receipt upload is required. Pay $feeText in cash at the official tournament check-in desk so the organizer can confirm your entry.',
              style: TextStyle(
                fontFamily: AppTheme.fontBody,
                fontSize: 12.5,
                height: 1.4,
                color: tokens.textSecondary,
              ),
            ),
          ],
        ),
      );
    }

    final isRejected = status == PkrPaymentUiStatus.rejected;
    final showSubmissionControls = !isRejected || _showResubmitForm;

    Map<String, dynamic>? activeMethod;
    for (final m in methods) {
      if (m['method']?.toString() == _selectedMethod) {
        activeMethod = m;
        break;
      }
    }
    final isCashSelected = _selectedMethod == 'CASH_AT_VENUE';

    return ForgedSurfaceCard(
      edgeAccentColor: isRejected ? tokens.combatCrimson : tokens.primaryAccent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header with exact PKR fee
          Row(
            children: [
              Icon(
                Icons.account_balance_wallet_rounded,
                size: 18,
                color: isRejected ? tokens.combatCrimson : tokens.primaryAccent,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: StaticSafeNameText(
                  'PKR TOURNAMENT ENTRY FEE',
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.9,
                    color: tokens.textPure,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: tokens.primaryAccent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: tokens.primaryAccent.withValues(alpha: 0.45),
                  ),
                ),
                child: TabularMetricText(
                  feeText,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                    color: tokens.primaryAccentLight,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Manual transfer verification (v1): transfer the exact PKR fee directly to the organizer account below, then submit your TID and receipt for review. ArmSphere does not automatically debit accounts.',
            style: TextStyle(
              fontFamily: AppTheme.fontBody,
              fontSize: 12,
              height: 1.4,
              color: tokens.textSecondary,
            ),
          ),

          // Rejection banner + Resubmit CTA
          if (isRejected) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: tokens.combatCrimson.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: tokens.combatCrimson.withValues(alpha: 0.5),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        size: 18,
                        color: tokens.combatCrimson,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'PAYMENT REJECTED',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                            color: tokens.combatCrimson,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (widget.paymentState.rejectionReason != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Organizer reason: ${widget.paymentState.rejectionReason}',
                      style: TextStyle(
                        fontFamily: AppTheme.fontBody,
                        fontSize: 12.5,
                        height: 1.35,
                        color: tokens.textPure,
                      ),
                    ),
                  ],
                  if (!_showResubmitForm) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: () {
                          setState(() {
                            _showResubmitForm = true;
                            _localValidationError = null;
                          });
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: tokens.combatCrimson,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        icon: const Icon(Icons.upload_file_rounded, size: 18),
                        label: const Text(
                          'RESUBMIT PAYMENT PROOF',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],

          if (showSubmissionControls) ...[
            const SizedBox(height: 14),
            if (methods.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: tokens.semanticAmber.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: tokens.semanticAmber.withValues(alpha: 0.45),
                  ),
                ),
                child: Text(
                  'The organizer has not configured PKR receiving accounts yet. Check back soon or contact the tournament director.',
                  style: TextStyle(
                    fontFamily: AppTheme.fontBody,
                    fontSize: 12.5,
                    height: 1.4,
                    color: tokens.textPrimary,
                  ),
                ),
              )
            else ...[
              Text(
                'SELECT ENABLED PAYMENT METHOD',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.0,
                  color: tokens.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: methods.map((m) {
                  final code = m['method'].toString();
                  final label = (m['label'] ?? code).toString();
                  final selected = code == _selectedMethod;
                  return InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: widget.isSubmitting
                        ? null
                        : () {
                            HapticFeedback.selectionClick();
                            setState(() {
                              _selectedMethod = code;
                              _localValidationError = null;
                            });
                          },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? tokens.primaryAccent.withValues(alpha: 0.18)
                            : tokens.canvas.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: selected
                              ? tokens.primaryAccent
                              : tokens.cardBorder,
                          width: selected ? 1.5 : 1.0,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            code == 'CASH_AT_VENUE'
                                ? Icons.payments_outlined
                                : Icons.account_balance_rounded,
                            size: 15,
                            color: selected
                                ? tokens.primaryAccentLight
                                : tokens.textSecondary,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            label,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: selected
                                  ? tokens.textPure
                                  : tokens.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),

              if (activeMethod != null) ...[
                const SizedBox(height: 14),
                if (isCashSelected)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: tokens.semanticAmber.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: tokens.semanticAmber.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.storefront_rounded,
                              size: 18,
                              color: tokens.semanticAmber,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Pay Cash at Venue Check-In',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w800,
                                  color: tokens.textPure,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'No transaction ID or receipt screenshot is required. Bring $feeText in cash to the official weigh-in check-in desk.',
                          style: TextStyle(
                            fontFamily: AppTheme.fontBody,
                            fontSize: 12.5,
                            height: 1.4,
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  )
                else ...[
                  // Receiving account details with one-tap copy
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: tokens.canvas.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: tokens.cardBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ORGANIZER RECEIVING DETAILS',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.0,
                            color: tokens.primaryAccentLight,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ...(((activeMethod['copyableFields'] ??
                                activeMethod['fields']) as List? ??
                            const [])
                            .whereType<Map>()
                            .map((field) {
                          final fLabel = (field['label'] ?? '').toString();
                          final fValue = (field['value'] ?? '').toString();
                          final copyable = field['copyable'] != false;
                          final rowKey = '$fLabel::$fValue';
                          final isJustCopied = _copiedFieldKey == rowKey;
                          return AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: isJustCopied
                                  ? tokens.primaryAccent.withValues(alpha: 0.08)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isJustCopied
                                    ? tokens.primaryAccent.withValues(alpha: 0.55)
                                    : Colors.transparent,
                                width: 1.0,
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        fLabel,
                                        style: TextStyle(
                                          fontFamily: AppTheme.fontBody,
                                          fontSize: 11,
                                          color: tokens.textMuted,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      TabularMetricText(
                                        fValue,
                                        maxLines: 2,
                                        style: TextStyle(
                                          fontFamily: AppTheme.fontDisplay,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: tokens.textPure,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (copyable)
                                  ReceiptSealCopyButton(
                                    tooltip: 'Copy $fLabel',
                                    color: tokens.primaryAccentLight,
                                    size: 18,
                                    onCopy: () => _copyField(
                                      fLabel,
                                      fValue,
                                      emitHaptic: false,
                                    ),
                                    onCopiedChanged: (copied) {
                                      if (!mounted) return;
                                      setState(() {
                                        if (copied) {
                                          _copiedFieldKey = rowKey;
                                        } else if (_copiedFieldKey == rowKey) {
                                          _copiedFieldKey = null;
                                        }
                                      });
                                    },
                                  ),
                              ],
                            ),
                          );
                        })),
                        if (instructions.isNotEmpty) ...[
                          Divider(color: tokens.cardBorder, height: 14),
                          Text(
                            instructions,
                            style: TextStyle(
                              fontFamily: AppTheme.fontBody,
                              fontSize: 12,
                              height: 1.35,
                              color: tokens.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Transaction reference / TID field
                  Text(
                    'TRANSACTION REFERENCE / TID *',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.9,
                      color: tokens.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _tidController,
                    enabled: !widget.isSubmitting,
                    style: TextStyle(
                      fontFamily: AppTheme.fontBody,
                      fontSize: 14,
                      color: tokens.textPure,
                    ),
                    decoration: InputDecoration(
                      hintText: 'e.g. TID-9845123456',
                      hintStyle: TextStyle(color: tokens.textMuted),
                      filled: true,
                      fillColor: tokens.canvas,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: tokens.cardBorder),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: tokens.cardBorder),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(
                          color: tokens.primaryAccent,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Receipt screenshot uploader
                  Text(
                    'TRANSFER RECEIPT SCREENSHOT (JPEG / PNG, MAX 5 MB) *',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.9,
                      color: tokens.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  OutlinedButton.icon(
                    onPressed: widget.isSubmitting ? null : _pickReceiptImage,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: tokens.textPure,
                      side: BorderSide(
                        color: _pickedReceipt != null
                            ? tokens.semanticEmerald
                            : tokens.cardBorder,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    icon: Icon(
                      _pickedReceipt != null
                          ? Icons.check_circle_rounded
                          : Icons.add_photo_alternate_outlined,
                      size: 18,
                      color: _pickedReceipt != null
                          ? tokens.semanticEmerald
                          : tokens.primaryAccentLight,
                    ),
                    label: Text(
                      _pickedReceipt != null
                          ? 'RECEIPT ATTACHED (${_pickedReceipt!.fileName})'
                          : 'UPLOAD RECEIPT SCREENSHOT',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (_pickedReceipt != null) ...[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.memory(
                        _pickedReceipt!.bytes,
                        height: 140,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    ),
                  ],
                ],

                if (_localValidationError != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _localValidationError!,
                    style: TextStyle(
                      fontFamily: AppTheme.fontBody,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: tokens.combatCrimson,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: widget.isSubmitting ? null : _handleSubmit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: tokens.primaryAccent,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: widget.isSubmitting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.black,
                            ),
                          )
                        : Icon(
                            isCashSelected
                                ? Icons.check_circle_outline_rounded
                                : Icons.send_rounded,
                            size: 18,
                          ),
                    label: Text(
                      widget.isSubmitting
                          ? 'SUBMITTING...'
                          : isCashSelected
                              ? 'CONFIRM CASH AT VENUE ($feeText)'
                              : isRejected
                                  ? 'RESUBMIT PAYMENT PROOF'
                                  : 'SUBMIT PAYMENT PROOF ($feeText)',
                      style: const TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.7,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ],
        ],
      ),
    );
  }
}

/// Opens an opaque Dual-Theme modal sheet for organizers to configure event-level
/// (and optionally organization-default) PKR manual receiving accounts.
Future<bool?> showOrganizerPkrPaymentSetupSheet(
  BuildContext context, {
  required String eventId,
  String? organizationId,
  int initialEntryFeePkr = 0,
}) {
  final tokens = ArmSphereThemeTokens.of(context);
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: tokens.modalSurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _OrganizerPkrPaymentSetupSheetContent(
      eventId: eventId,
      organizationId: organizationId,
      initialEntryFeePkr: initialEntryFeePkr,
    ),
  );
}

class _OrganizerPkrPaymentSetupSheetContent extends ConsumerStatefulWidget {
  final String eventId;
  final String? organizationId;
  final int initialEntryFeePkr;

  const _OrganizerPkrPaymentSetupSheetContent({
    required this.eventId,
    this.organizationId,
    this.initialEntryFeePkr = 0,
  });

  @override
  ConsumerState<_OrganizerPkrPaymentSetupSheetContent> createState() =>
      _OrganizerPkrPaymentSetupSheetContentState();
}

class _OrganizerPkrPaymentSetupSheetContentState
    extends ConsumerState<_OrganizerPkrPaymentSetupSheetContent> {
  final _feeCtrl = TextEditingController();
  final _raastCtrl = TextEditingController();
  final _easypaisaCtrl = TextEditingController();
  final _jazzcashCtrl = TextEditingController();
  final _bankNameCtrl = TextEditingController();
  final _bankIbanCtrl = TextEditingController();
  final _bankTitleCtrl = TextEditingController();
  final _instructionsCtrl = TextEditingController();

  bool _allowCashAtVenue = false;
  bool _alsoSaveOrgDefault = false;
  bool _isLoading = true;
  bool _isSaving = false;
  String? _errorText;
  String? _resolvedOrgId;

  @override
  void initState() {
    super.initState();
    _feeCtrl.text = widget.initialEntryFeePkr > 0
        ? widget.initialEntryFeePkr.toString()
        : '0';
    _resolvedOrgId = widget.organizationId;
    _loadExisting();
  }

  Future<void> _loadExisting() async {
    try {
      final repo = ref.read(tournamentRepositoryProvider);
      final data = await repo.getEventPaymentConfig(eventId: widget.eventId);
      final effective = data['effectiveConfig'] is Map
          ? Map<String, dynamic>.from(data['effectiveConfig'] as Map)
          : <String, dynamic>{};
      final fee = (data['entryFeePkr'] as num?)?.round() ??
          widget.initialEntryFeePkr;
      if (mounted) {
        setState(() {
          _feeCtrl.text = fee.toString();
          _raastCtrl.text = (effective['raastId'] ?? '').toString();
          _easypaisaCtrl.text = (effective['easypaisaNumber'] ?? '').toString();
          _jazzcashCtrl.text = (effective['jazzcashNumber'] ?? '').toString();
          _bankNameCtrl.text = (effective['bankName'] ?? '').toString();
          _bankIbanCtrl.text = (effective['bankIban'] ?? '').toString();
          _bankTitleCtrl.text =
              (effective['bankAccountTitle'] ?? '').toString();
          _instructionsCtrl.text =
              (effective['paymentInstructions'] ?? '').toString();
          _allowCashAtVenue = effective['allowCashAtVenue'] == true;
          _resolvedOrgId ??= data['organizationId']?.toString();
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  void dispose() {
    _feeCtrl.dispose();
    _raastCtrl.dispose();
    _easypaisaCtrl.dispose();
    _jazzcashCtrl.dispose();
    _bankNameCtrl.dispose();
    _bankIbanCtrl.dispose();
    _bankTitleCtrl.dispose();
    _instructionsCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final parsedFee = int.tryParse(_feeCtrl.text.trim()) ?? 0;
    if (parsedFee < 0) {
      setState(() => _errorText = 'Entry fee must be 0 or greater.');
      return;
    }

    setState(() {
      _isSaving = true;
      _errorText = null;
    });

    final payload = <String, dynamic>{
      'entryFeePkr': parsedFee,
      'raastId': _raastCtrl.text.trim().isEmpty ? null : _raastCtrl.text.trim(),
      'easypaisaNumber': _easypaisaCtrl.text.trim().isEmpty
          ? null
          : _easypaisaCtrl.text.trim(),
      'jazzcashNumber': _jazzcashCtrl.text.trim().isEmpty
          ? null
          : _jazzcashCtrl.text.trim(),
      'bankName':
          _bankNameCtrl.text.trim().isEmpty ? null : _bankNameCtrl.text.trim(),
      'bankIban':
          _bankIbanCtrl.text.trim().isEmpty ? null : _bankIbanCtrl.text.trim(),
      'bankAccountTitle': _bankTitleCtrl.text.trim().isEmpty
          ? null
          : _bankTitleCtrl.text.trim(),
      'paymentInstructions': _instructionsCtrl.text.trim().isEmpty
          ? null
          : _instructionsCtrl.text.trim(),
      'allowCashAtVenue': _allowCashAtVenue,
    };

    try {
      final repo = ref.read(tournamentRepositoryProvider);
      await repo.updateEventPaymentConfig(
        eventId: widget.eventId,
        data: payload,
      );
      if (_alsoSaveOrgDefault &&
          _resolvedOrgId != null &&
          _resolvedOrgId!.trim().isNotEmpty) {
        final orgPayload = Map<String, dynamic>.from(payload)
          ..remove('entryFeePkr');
        await repo.updateOrganizationPaymentConfig(
          orgId: _resolvedOrgId!,
          data: orgPayload,
        );
      }
      ref.invalidate(organizerPaymentConfigProvider(widget.eventId));
      ref.invalidate(athletePaymentOptionsProvider(widget.eventId));
      ref.invalidate(eventDetailProvider(widget.eventId));
      if (!mounted) return;
      showCrystalSnackBar(
        context,
        message: 'PKR receiving payment setup saved',
        type: CrystalToastType.success,
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSaving = false;
          _errorText = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Widget _buildField(
    ArmSphereThemeTokens tokens,
    String label,
    TextEditingController ctrl, {
    String? hint,
    TextInputType keyboardType = TextInputType.text,
    int maxLines = 1,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
              color: tokens.textSecondary,
            ),
          ),
          const SizedBox(height: 5),
          TextField(
            controller: ctrl,
            keyboardType: keyboardType,
            maxLines: maxLines,
            style: TextStyle(
              fontFamily: AppTheme.fontBody,
              fontSize: 13.5,
              color: tokens.textPure,
            ),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: TextStyle(color: tokens.textMuted),
              filled: true,
              fillColor: tokens.canvas,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 11,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: tokens.cardBorder),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: tokens.cardBorder),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(color: tokens.primaryAccent, width: 1.5),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: tokens.cardBorder,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Icon(
                    Icons.account_balance_rounded,
                    color: tokens.primaryAccent,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StaticSafeNameText(
                      'PKR RECEIVING ACCOUNTS (MANUAL v1)',
                      maxLines: 2,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.8,
                        color: tokens.textPure,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Athletes will ONLY see the payment methods you fill in below. Leave any field empty to hide that method.',
                style: TextStyle(
                  fontFamily: AppTheme.fontBody,
                  fontSize: 12,
                  height: 1.4,
                  color: tokens.textSecondary,
                ),
              ),
              const SizedBox(height: 14),
              if (_isLoading)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: CircularProgressIndicator(
                      color: tokens.primaryAccent,
                    ),
                  ),
                )
              else ...[
                _buildField(
                  tokens,
                  'ENTRY FEE (PKR — 0 FOR FREE TOURNAMENT)',
                  _feeCtrl,
                  hint: 'e.g. 2500',
                  keyboardType: TextInputType.number,
                ),
                _buildField(
                  tokens,
                  'RAAST ID (OPTIONAL)',
                  _raastCtrl,
                  hint: 'e.g. 03001234567 or IBAN',
                ),
                _buildField(
                  tokens,
                  'EASYPAISA NUMBER (OPTIONAL)',
                  _easypaisaCtrl,
                  hint: 'e.g. 0345-1234567',
                  keyboardType: TextInputType.phone,
                ),
                _buildField(
                  tokens,
                  'JAZZCASH NUMBER (OPTIONAL)',
                  _jazzcashCtrl,
                  hint: 'e.g. 0301-1234567',
                  keyboardType: TextInputType.phone,
                ),
                _buildField(
                  tokens,
                  'BANK NAME (FOR IBFT)',
                  _bankNameCtrl,
                  hint: 'e.g. Meezan Bank',
                ),
                _buildField(
                  tokens,
                  'BANK IBAN (FOR IBFT)',
                  _bankIbanCtrl,
                  hint: 'e.g. PK36MEZN0002140105123456',
                ),
                _buildField(
                  tokens,
                  'ACCOUNT TITLE (OPTIONAL)',
                  _bankTitleCtrl,
                  hint: 'e.g. Pakistan Armwrestling Federation',
                ),
                _buildField(
                  tokens,
                  'PAYMENT INSTRUCTIONS (OPTIONAL)',
                  _instructionsCtrl,
                  hint: 'e.g. Mention athlete full name in transfer note',
                  maxLines: 2,
                ),
                SwitchListTile.adaptive(
                  value: _allowCashAtVenue,
                  onChanged: (v) => setState(() => _allowCashAtVenue = v),
                  contentPadding: EdgeInsets.zero,
                  activeThumbColor: tokens.primaryAccent,
                  title: Text(
                    'Allow Cash at Venue',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: tokens.textPure,
                    ),
                  ),
                  subtitle: Text(
                    'Athletes can choose Cash at Venue without uploading a receipt; confirm collection at check-in.',
                    style: TextStyle(
                      fontFamily: AppTheme.fontBody,
                      fontSize: 11.5,
                      color: tokens.textSecondary,
                    ),
                  ),
                ),
                if (_resolvedOrgId != null && _resolvedOrgId!.isNotEmpty)
                  CheckboxListTile(
                    value: _alsoSaveOrgDefault,
                    onChanged: (v) =>
                        setState(() => _alsoSaveOrgDefault = v == true),
                    contentPadding: EdgeInsets.zero,
                    activeColor: tokens.primaryAccent,
                    title: Text(
                      'Also save as Organization Default for future events',
                      style: TextStyle(
                        fontFamily: AppTheme.fontBody,
                        fontSize: 12.5,
                        color: tokens.textPrimary,
                      ),
                    ),
                  ),
                if (_errorText != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _errorText!,
                    style: TextStyle(
                      fontFamily: AppTheme.fontBody,
                      fontSize: 12,
                      color: tokens.combatCrimson,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _isSaving ? null : _save,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: tokens.primaryAccent,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      _isSaving ? 'SAVING...' : 'SAVE PKR PAYMENT SETUP',
                      style: const TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens an opaque Dual-Theme modal sheet for organizers to inspect PKR payment
/// submissions, view short-lived private receipt previews, Approve, Reject (with
/// required reason), and Confirm Cash at Venue collection.
Future<void> showOrganizerPkrPaymentReviewSheet(
  BuildContext context, {
  required String eventId,
}) {
  final tokens = ArmSphereThemeTokens.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: tokens.modalSurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => SizedBox(
      height: MediaQuery.of(ctx).size.height * 0.85,
      child: _OrganizerPkrPaymentReviewSheetContent(eventId: eventId),
    ),
  );
}

class _OrganizerPkrPaymentReviewSheetContent extends ConsumerStatefulWidget {
  final String eventId;

  const _OrganizerPkrPaymentReviewSheetContent({required this.eventId});

  @override
  ConsumerState<_OrganizerPkrPaymentReviewSheetContent> createState() =>
      _OrganizerPkrPaymentReviewSheetContentState();
}

class _OrganizerPkrPaymentReviewSheetContentState
    extends ConsumerState<_OrganizerPkrPaymentReviewSheetContent> {
  String _filter = 'ALL';
  String? _busySubmissionId;

  Future<void> _openReceiptPreview(String submissionId) async {
    final tokens = ArmSphereThemeTokens.of(context);
    setState(() => _busySubmissionId = submissionId);
    try {
      final repo = ref.read(tournamentRepositoryProvider);
      final res =
          await repo.getPkrReceiptPreviewUrl(submissionId: submissionId);
      final signedUrl = (res['signedUrl'] ?? '').toString().trim();
      if (!mounted) return;
      if (signedUrl.isEmpty) {
        showCrystalSnackBar(
          context,
          message: 'No receipt preview available for this submission.',
          type: CrystalToastType.warning,
        );
        return;
      }

      await showDialog<void>(
        context: context,
        builder: (dCtx) => Dialog(
          backgroundColor: tokens.modalSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: tokens.cardBorder),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: StaticSafeNameText(
                        'PRIVATE RECEIPT PREVIEW',
                        maxLines: 1,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: tokens.textPure,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(dCtx).pop(),
                      icon: Icon(Icons.close_rounded, color: tokens.textPrimary),
                    ),
                  ],
                ),
                Text(
                  'Short-lived authorized URL (expires automatically).',
                  style: TextStyle(
                    fontFamily: AppTheme.fontBody,
                    fontSize: 11.5,
                    color: tokens.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 380),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: InteractiveViewer(
                      child: Image.network(
                        signedUrl,
                        fit: BoxFit.contain,
                        errorBuilder: (_, __, ___) => Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'Unable to load receipt image. Retry to generate a fresh signed preview URL.',
                            style: TextStyle(
                              fontFamily: AppTheme.fontBody,
                              color: tokens.combatCrimson,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        showCrystalSnackBar(
          context,
          message: e.toString().replaceFirst('Exception: ', ''),
          type: CrystalToastType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _busySubmissionId = null);
    }
  }

  Future<void> _approveSubmission(Map<String, dynamic> sub) async {
    final id = sub['id'].toString();
    final version = ((sub['reviewVersion'] ?? sub['version']) as num?)?.toInt();
    setState(() => _busySubmissionId = id);
    try {
      final repo = ref.read(tournamentRepositoryProvider);
      await repo.reviewPkrPaymentSubmission(
        submissionId: id,
        decision: 'APPROVE',
        expectedVersion: version,
      );
      ref.invalidate(eventPkrPaymentsProvider(widget.eventId));
      ref.invalidate(eventRegistrationsProvider(widget.eventId));
      if (mounted) {
        showCrystalSnackBar(
          context,
          message: 'Payment approved & athlete registration confirmed.',
          type: CrystalToastType.success,
        );
      }
    } catch (e) {
      if (mounted) {
        showCrystalSnackBar(
          context,
          message: e.toString().replaceFirst('Exception: ', ''),
          type: CrystalToastType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _busySubmissionId = null);
    }
  }

  Future<void> _rejectSubmission(Map<String, dynamic> sub) async {
    final tokens = ArmSphereThemeTokens.of(context);
    final reasonCtrl = TextEditingController();
    String? dialogError;

    final reason = await showDialog<String>(
      context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setDialogState) => AlertDialog(
          backgroundColor: tokens.modalSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: tokens.cardBorder),
          ),
          title: Text(
            'Reject Payment Proof',
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: tokens.textPure,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Provide a clear reason (shown to the athlete so they can resubmit valid proof).',
                style: TextStyle(
                  fontFamily: AppTheme.fontBody,
                  fontSize: 12.5,
                  color: tokens.textSecondary,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: reasonCtrl,
                maxLines: 3,
                style: TextStyle(
                  fontFamily: AppTheme.fontBody,
                  color: tokens.textPure,
                ),
                decoration: InputDecoration(
                  hintText: 'e.g. TID not found in bank statement / blurry receipt',
                  hintStyle: TextStyle(color: tokens.textMuted),
                  filled: true,
                  fillColor: tokens.canvas,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: tokens.cardBorder),
                  ),
                ),
              ),
              if (dialogError != null) ...[
                const SizedBox(height: 6),
                Text(
                  dialogError!,
                  style: TextStyle(
                    fontFamily: AppTheme.fontBody,
                    fontSize: 12,
                    color: tokens.combatCrimson,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dCtx).pop(),
              child: Text('Cancel', style: TextStyle(color: tokens.textSecondary)),
            ),
            ElevatedButton(
              onPressed: () {
                final val = reasonCtrl.text.trim();
                if (val.length < 3) {
                  setDialogState(() {
                    dialogError = 'Rejection reason must be at least 3 characters.';
                  });
                  return;
                }
                Navigator.of(dCtx).pop(val);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: tokens.combatCrimson,
                foregroundColor: Colors.white,
              ),
              child: const Text('REJECT PAYMENT'),
            ),
          ],
        ),
      ),
    );
    reasonCtrl.dispose();
    if (reason == null || reason.isEmpty) return;

    final id = sub['id'].toString();
    final version = ((sub['reviewVersion'] ?? sub['version']) as num?)?.toInt();
    setState(() => _busySubmissionId = id);
    try {
      final repo = ref.read(tournamentRepositoryProvider);
      await repo.reviewPkrPaymentSubmission(
        submissionId: id,
        decision: 'REJECT',
        rejectionReason: reason,
        expectedVersion: version,
      );
      ref.invalidate(eventPkrPaymentsProvider(widget.eventId));
      ref.invalidate(eventRegistrationsProvider(widget.eventId));
      if (mounted) {
        showCrystalSnackBar(
          context,
          message: 'Payment rejected. Athlete notified to resubmit.',
          type: CrystalToastType.warning,
        );
      }
    } catch (e) {
      if (mounted) {
        showCrystalSnackBar(
          context,
          message: e.toString().replaceFirst('Exception: ', ''),
          type: CrystalToastType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _busySubmissionId = null);
    }
  }

  Future<void> _confirmCash(Map<String, dynamic> sub) async {
    final id = sub['id'].toString();
    final version = ((sub['reviewVersion'] ?? sub['version']) as num?)?.toInt();
    setState(() => _busySubmissionId = id);
    try {
      final repo = ref.read(tournamentRepositoryProvider);
      await repo.confirmCashAtVenuePayment(
        submissionId: id,
        expectedVersion: version,
      );
      ref.invalidate(eventPkrPaymentsProvider(widget.eventId));
      ref.invalidate(eventRegistrationsProvider(widget.eventId));
      if (mounted) {
        showCrystalSnackBar(
          context,
          message: 'At-venue cash payment confirmed & entry approved.',
          type: CrystalToastType.success,
        );
      }
    } catch (e) {
      if (mounted) {
        showCrystalSnackBar(
          context,
          message: e.toString().replaceFirst('Exception: ', ''),
          type: CrystalToastType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _busySubmissionId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final paymentsAsync = ref.watch(eventPkrPaymentsProvider(widget.eventId));

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: tokens.cardBorder,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(Icons.fact_check_rounded, color: tokens.primaryAccent),
                const SizedBox(width: 8),
                Expanded(
                  child: StaticSafeNameText(
                    'PKR PAYMENT VERIFICATION QUEUE',
                    maxLines: 1,
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.7,
                      color: tokens.textPure,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () =>
                      ref.invalidate(eventPkrPaymentsProvider(widget.eventId)),
                  icon: Icon(Icons.refresh_rounded, color: tokens.textPrimary),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final entry in const [
                    ('ALL', 'All'),
                    ('PENDING_VERIFICATION', 'Pending Review'),
                    ('CASH_DUE_AT_VENUE', 'Cash at Venue'),
                    ('VERIFIED', 'Verified'),
                    ('REJECTED', 'Rejected'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(
                          entry.$2,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: _filter == entry.$1
                                ? Colors.black
                                : tokens.textPrimary,
                          ),
                        ),
                        selected: _filter == entry.$1,
                        selectedColor: tokens.primaryAccent,
                        backgroundColor: tokens.canvas,
                        side: BorderSide(color: tokens.cardBorder),
                        onSelected: (_) => setState(() => _filter = entry.$1),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: paymentsAsync.when(
                loading: () => Center(
                  child: CircularProgressIndicator(color: tokens.primaryAccent),
                ),
                error: (err, _) => Center(
                  child: Text(
                    'Could not load PKR payment queue: $err',
                    style: TextStyle(
                      fontFamily: AppTheme.fontBody,
                      color: tokens.combatCrimson,
                    ),
                  ),
                ),
                data: (payload) {
                  final rawList = (payload['submissions'] as List? ?? const [])
                      .whereType<Map>()
                      .map((e) => Map<String, dynamic>.from(e))
                      .toList();
                  final filtered = _filter == 'ALL'
                      ? rawList
                      : rawList
                          .where(
                            (s) =>
                                (s['status'] ?? '').toString().toUpperCase() ==
                                _filter,
                          )
                          .toList();

                  if (filtered.isEmpty) {
                    return Center(
                      child: Text(
                        'No PKR payment submissions in this filter.',
                        style: TextStyle(
                          fontFamily: AppTheme.fontBody,
                          color: tokens.textSecondary,
                        ),
                      ),
                    );
                  }

                  return ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, idx) {
                      final sub = filtered[idx];
                      final id = sub['id'].toString();
                      final status =
                          (sub['status'] ?? '').toString().toUpperCase();
                      final method =
                          (sub['paymentMethod'] ?? '').toString().toUpperCase();
                      final amountPkr = (sub['amountPkr'] as num?)?.round() ?? 0;
                      final athleteName =
                          (sub['athleteName'] ?? 'ArmSphere Athlete').toString();
                      final refCode = (sub['normalizedReference'] ??
                              sub['transactionReference'] ??
                              '')
                          .toString();
                      final hasReceipt = sub['hasReceipt'] == true;
                      final rejectionReason =
                          (sub['rejectionReason'] ?? '').toString().trim();
                      final isBusy = _busySubmissionId == id;

                      final paymentState = resolveRegistrationPaymentState({
                        'paymentStatus': status,
                        'paymentAmountPkr': amountPkr,
                        'paymentRejectionReason': rejectionReason,
                      });

                      return ForgedSurfaceCard(
                        padding: const EdgeInsets.all(14),
                        edgeAccentColor: paymentState.resolveColor(tokens),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: StaticSafeNameText(
                                    athleteName,
                                    maxLines: 1,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                      color: tokens.textPure,
                                    ),
                                  ),
                                ),
                                TabularMetricText(
                                  formatPkrAmount(amountPkr),
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: tokens.primaryAccentLight,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                PkrPaymentStatusChip(
                                  paymentState: paymentState,
                                  compact: true,
                                ),
                                Text(
                                  method.replaceAll('_', ' '),
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.textSecondary,
                                  ),
                                ),
                                if (refCode.isNotEmpty)
                                  TabularMetricText(
                                    'TID: $refCode',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: tokens.textPrimary,
                                    ),
                                  ),
                              ],
                            ),
                            if (rejectionReason.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                'Reason: $rejectionReason',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontBody,
                                  fontSize: 12,
                                  color: tokens.combatCrimson,
                                ),
                              ),
                            ],
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                if (hasReceipt)
                                  OutlinedButton.icon(
                                    onPressed: isBusy
                                        ? null
                                        : () => _openReceiptPreview(id),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: tokens.textPure,
                                      side: BorderSide(color: tokens.cardBorder),
                                    ),
                                    icon: const Icon(
                                      Icons.receipt_long_rounded,
                                      size: 16,
                                    ),
                                    label: const Text('VIEW RECEIPT'),
                                  ),
                                if (status == 'PENDING_VERIFICATION') ...[
                                  ElevatedButton.icon(
                                    onPressed: isBusy
                                        ? null
                                        : () => _approveSubmission(sub),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: tokens.semanticEmerald,
                                      foregroundColor: Colors.black,
                                    ),
                                    icon: const Icon(
                                      Icons.check_rounded,
                                      size: 16,
                                    ),
                                    label: const Text('APPROVE'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: isBusy
                                        ? null
                                        : () => _rejectSubmission(sub),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: tokens.combatCrimson,
                                      side: BorderSide(
                                        color: tokens.combatCrimson,
                                      ),
                                    ),
                                    icon: const Icon(
                                      Icons.close_rounded,
                                      size: 16,
                                    ),
                                    label: const Text('REJECT'),
                                  ),
                                ],
                                if (status == 'CASH_DUE_AT_VENUE')
                                  ElevatedButton.icon(
                                    onPressed: isBusy
                                        ? null
                                        : () => _confirmCash(sub),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: tokens.semanticEmerald,
                                      foregroundColor: Colors.black,
                                    ),
                                    icon: const Icon(
                                      Icons.payments_rounded,
                                      size: 16,
                                    ),
                                    label: const Text('CONFIRM CASH RECEIVED'),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
