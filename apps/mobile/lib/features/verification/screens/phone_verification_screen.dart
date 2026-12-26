// lib/features/verification/screens/phone_verification_screen.dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/motion/armsphere_interaction_primitives.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../models/verification_models.dart';
import '../providers/verification_provider.dart';

/// Tier 1 — Pakistani WhatsApp Phone Number Verification Screen.
///
/// Accepts local (`03XXXXXXXXX`) and international (`+923XXXXXXXXX`) formats,
/// sends a server-generated 6-digit OTP through Meta WhatsApp Cloud API,
/// enforces resend cooldown and duplicate-account sign-in/recovery guidance,
/// and never reports false verification when delivery fails.
class PhoneVerificationScreen extends ConsumerStatefulWidget {
  final String? returnTo;

  const PhoneVerificationScreen({super.key, this.returnTo});

  @override
  ConsumerState<PhoneVerificationScreen> createState() =>
      _PhoneVerificationScreenState();
}

class _PhoneVerificationScreenState
    extends ConsumerState<PhoneVerificationScreen> {
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _otpCtrl = TextEditingController();

  PhoneOtpChallengeResponse? _challenge;
  bool _isSending = false;
  bool _isVerifying = false;
  bool _isReleasing = false;
  bool _duplicateAccountConflict = false;
  String? _errorMessage;
  int _cooldownSeconds = 0;
  int _cooldownTotalSeconds = 60;
  int _otpErrorShakeCount = 0;
  bool _otpHasError = false;
  Timer? _cooldownTimer;

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _phoneCtrl.dispose();
    _otpCtrl.dispose();
    super.dispose();
  }

  void _startCooldown(int seconds) {
    _cooldownTimer?.cancel();
    setState(() {
      _cooldownSeconds = seconds;
      _cooldownTotalSeconds = seconds > 0 ? seconds : 60;
    });
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_cooldownSeconds <= 1) {
        timer.cancel();
        setState(() => _cooldownSeconds = 0);
      } else {
        setState(() => _cooldownSeconds -= 1);
      }
    });
  }

  Future<void> _requestOtp() async {
    final normalized = normalizePakistaniPhone(_phoneCtrl.text);
    if (normalized == null) {
      setState(() {
        _errorMessage =
            'Enter a valid Pakistani mobile number (e.g. 03001234567 or +923001234567).';
        _duplicateAccountConflict = false;
      });
      return;
    }

    setState(() {
      _isSending = true;
      _errorMessage = null;
      _duplicateAccountConflict = false;
    });

    try {
      final challenge = await ref
          .read(verificationRepositoryProvider)
          .requestPhoneOtp(phoneNumber: normalized);
      if (!mounted) return;
      final tokens = ArmSphereThemeTokens.of(context);
      setState(() {
        _challenge = challenge;
        _isSending = false;
      });
      _startCooldown(challenge.resendCooldownSeconds);
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text(
            'WhatsApp verification code sent to ${challenge.maskedPhoneNumber}.',
          ),
          backgroundColor: tokens.semanticEmerald,
        ),
      );
    } on VerificationApiException catch (e) {
      if (!mounted) return;
      final retry = (e.details?['retryAfterSeconds'] as num?)?.toInt();
      if (retry != null && retry > 0) {
        _startCooldown(retry);
      }
      setState(() {
        _isSending = false;
        _errorMessage = e.message;
        _duplicateAccountConflict =
            e.code == 'PHONE_ALREADY_VERIFIED_ON_ANOTHER_ACCOUNT';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSending = false;
        _errorMessage = e.toString();
      });
    }
  }

  Future<void> _verifyOtp() async {
    final challenge = _challenge;
    if (challenge == null) return;

    final normalized = normalizePakistaniPhone(_phoneCtrl.text);
    final code = _otpCtrl.text.trim();
    if (normalized == null || !RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() {
        _errorMessage = 'Enter the 6-digit code sent to your WhatsApp.';
        _otpHasError = true;
        _otpErrorShakeCount += 1;
      });
      return;
    }

    setState(() {
      _isVerifying = true;
      _errorMessage = null;
      _otpHasError = false;
    });

    try {
      await ref.read(verificationRepositoryProvider).verifyPhoneOtp(
            challengeId: challenge.challengeId,
            phoneNumber: normalized,
            otpCode: code,
          );
      ref.invalidate(verificationStatusProvider);
      if (!mounted) return;
      final tokens = ArmSphereThemeTokens.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text(
            'Pakistani WhatsApp number verified (Tier 1 complete).',
          ),
          backgroundColor: tokens.semanticEmerald,
        ),
      );
      if (context.canPop()) {
        context.pop(true);
      } else {
        final returnParam = widget.returnTo != null && widget.returnTo!.isNotEmpty
            ? '?returnTo=${Uri.encodeQueryComponent(widget.returnTo!)}'
            : '';
        context.go('/verification$returnParam');
      }
    } on VerificationApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isVerifying = false;
        _errorMessage = e.message;
        _otpHasError = true;
        _otpErrorShakeCount += 1;
        _duplicateAccountConflict =
            e.code == 'PHONE_ALREADY_VERIFIED_ON_ANOTHER_ACCOUNT';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isVerifying = false;
        _errorMessage = e.toString();
        _otpHasError = true;
        _otpErrorShakeCount += 1;
      });
    }
  }

  Future<void> _releaseCurrentPhone() async {
    setState(() {
      _isReleasing = true;
      _errorMessage = null;
    });
    try {
      await ref.read(verificationRepositoryProvider).releaseVerifiedPhone(
            reason: 'USER_INITIATED_PHONE_OR_SIM_CHANGE',
          );
      ref.invalidate(verificationStatusProvider);
      if (!mounted) return;
      final tokens = ArmSphereThemeTokens.of(context);
      setState(() {
        _isReleasing = false;
        _challenge = null;
        _otpCtrl.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text(
            'Previous number released. You can now verify your new Pakistani WhatsApp number.',
          ),
          backgroundColor: tokens.primaryAccent,
        ),
      );
    } on VerificationApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _isReleasing = false;
        _errorMessage = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final statusAsync = ref.watch(verificationStatusProvider);
    final status = statusAsync.valueOrNull;
    final normalizedPreview = normalizePakistaniPhone(_phoneCtrl.text);
    final Color jadeForeground =
        tokens.semanticEmerald.computeLuminance() > 0.34
            ? const Color(0xFF0D261E)
            : const Color(0xFFFFFFFF);

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.arenaBackdrop,
      backdropMode: MythicBackdropMode.section,
      enableEmberVignette: true,
      appBar: const MythicAppBar(
        title: 'WhatsApp Verification',
        subtitle: 'Tier 1 • Account Security',
        leading: CrystalBackButton(),
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: tokens.denseCardSurface,
                  gradient: tokens.cardGlassGradient,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: tokens.cardElevationShadows,
                  border: Border.all(
                    color: tokens.primaryAccent.withValues(alpha: 0.35),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'PAKISTANI WHATSAPP NUMBER',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: tokens.primaryAccent,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Confirm your Pakistani WhatsApp number via a 6-digit one-time code.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: tokens.textSecondary,
                        height: 1.4,
                      ),
                    ),
                    if (status != null &&
                        status.phoneVerificationStatus ==
                            PhoneVerificationStatus.verified) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: tokens.jadeBadgeSurface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: tokens.jadeBadgeBorder),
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
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Currently Verified',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: tokens.semanticEmerald,
                                      fontSize: 12,
                                    ),
                                  ),
                                  Text(
                                    status.maskedPhoneNumber ?? 'Verified',
                                    style: TextStyle(
                                      color: tokens.textPure,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            TextButton(
                              onPressed:
                                  _isReleasing ? null : _releaseCurrentPhone,
                              child: _isReleasing
                                  ? SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: tokens.primaryAccent,
                                      ),
                                    )
                                  : Text(
                                      'Change SIM',
                                      style: TextStyle(
                                        color: tokens.primaryAccent,
                                        fontWeight: FontWeight.w700,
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
              const SizedBox(height: 16),

              // Phone Input Card
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: tokens.denseCardSurface,
                  gradient: tokens.cardGlassGradient,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: tokens.cardElevationShadows,
                  border: Border.all(color: tokens.cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: _phoneCtrl,
                      keyboardType: TextInputType.phone,
                      onChanged: (_) => setState(() {}),
                      style: TextStyle(
                        color: tokens.textPure,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Pakistani WhatsApp Number',
                        hintText: '03001234567 or +923001234567',
                        prefixIcon: Icon(
                          Icons.phone_android_rounded,
                          color: tokens.primaryAccent,
                        ),
                        filled: true,
                        fillColor: tokens.recessedSurface,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      normalizedPreview != null
                          ? 'Normalized E.164: $normalizedPreview'
                          : 'Accepted formats: 03XXXXXXXXX or +923XXXXXXXXX',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: normalizedPreview != null
                            ? tokens.semanticEmerald
                            : tokens.textMuted,
                      ),
                    ),
                    const SizedBox(height: 14),
                    ArmOtpResendRing(
                      remainingSeconds: _cooldownSeconds,
                      totalSeconds: _cooldownTotalSeconds,
                      isSending: _isSending,
                      hasRequestedOnce: _challenge != null,
                      sendLabel: 'Send WhatsApp Code',
                      resendLabel: 'Resend WhatsApp Code',
                      onPressed: _requestOtp,
                    ),
                  ],
                ),
              ),

              if (_challenge != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: tokens.denseCardSurface,
                    gradient: tokens.cardGlassGradient,
                    borderRadius: BorderRadius.circular(18),
                    boxShadow: tokens.cardElevationShadows,
                    border: Border.all(color: tokens.jadeBadgeBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'ENTER 6-DIGIT CODE SENT TO ${_challenge!.maskedPhoneNumber}',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: tokens.semanticEmerald,
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 10),
                      ArmOtpDigitInput(
                        controller: _otpCtrl,
                        enabled: !_isVerifying,
                        hasError: _otpHasError,
                        errorTrigger: _otpErrorShakeCount,
                        semanticLabel: 'Enter 6-digit WhatsApp verification code',
                        onChanged: (_) {
                          if (_otpHasError) {
                            setState(() => _otpHasError = false);
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: tokens.semanticEmerald,
                            foregroundColor: jadeForeground,
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: _isVerifying ? null : _verifyOtp,
                          icon: _isVerifying
                              ? SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: jadeForeground,
                                  ),
                                )
                              : const Icon(Icons.verified_rounded, size: 18),
                          label: const Text(
                            'Confirm WhatsApp Code',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              if (_errorMessage != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: tokens.combatCrimson.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: tokens.combatCrimson.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _errorMessage!,
                        style: TextStyle(
                          color: tokens.textPure,
                          fontSize: 12.5,
                          height: 1.4,
                        ),
                      ),
                      if (_duplicateAccountConflict) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton(
                              onPressed: () => context.push('/login'),
                              child: const Text('Sign In to Existing Account'),
                            ),
                            OutlinedButton(
                              onPressed: () => context.push('/support'),
                              child: const Text('SIM Reassignment / Recovery'),
                            ),
                          ],
                        ),
                      ],
                    ],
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
