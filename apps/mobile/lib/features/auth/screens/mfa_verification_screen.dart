import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../providers/auth_provider.dart';
import '../../../core/motion/armsphere_interaction_primitives.dart';
import '../../../core/motion/armsphere_motion_primitives.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/crystal_stage_scaffold.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/error_formatter.dart';
import '../../../core/widgets/crystal_toast.dart';

class MfaVerificationScreen extends ConsumerStatefulWidget {
  final String? email;
  final String? password;

  const MfaVerificationScreen({
    super.key,
    this.email,
    this.password,
  });

  @override
  ConsumerState<MfaVerificationScreen> createState() => _MfaVerificationScreenState();
}

class _MfaVerificationScreenState extends ConsumerState<MfaVerificationScreen> {
  final _codeController = TextEditingController();
  bool _isLoading = false;
  bool _hasError = false;
  int _errorShakeCount = 0;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (_isLoading) return;
    final code = _codeController.text.trim();
    if (code.length != 6) {
      setState(() {
        _hasError = true;
        _errorShakeCount += 1;
      });
      return;
    }

    HapticFeedback.lightImpact();

    setState(() {
      _isLoading = true;
      _hasError = false;
    });

    try {
      await ref.read(authProvider.notifier).verifyMfa(code);
      // GoRouter handles redirection to dashboard because state changes
    } catch (e) {
      if (mounted) {
        HapticFeedback.heavyImpact();
        setState(() {
          _hasError = true;
          _errorShakeCount += 1;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(
              AppErrorFormatter.format(e),
              style: const TextStyle(fontFamily: AppTheme.fontBody),
            ),
            backgroundColor: AppTheme.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: const Text(
          'MFA Verification',
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontWeight: FontWeight.w700,
            fontSize: 18,
            color: AppTheme.textPrimary,
          ),
        ),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: CrystalBackButton(
          fallbackRoute: '/login',
          onPressed: () => context.go('/login'),
        ),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned.fill(
            child: CrystalStageBackdrop(domain: ArmSphereStageDomain.authWalkout),
          ),
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppTheme.space24),
              child: RepaintBoundary(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Column(
                        children: [
                          Container(
                            width: 72,
                            height: 72,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.transparent,
                              border: Border.all(
                                color: const Color(0x73D4AF5A),
                                width: 1.5,
                              ),
                              boxShadow: const [],
                            ),
                        child: const Icon(
                          Icons.security_outlined,
                          size: 36,
                          color: AppTheme.goldPrimary,
                        ),
                      ),
                      const SizedBox(height: AppTheme.space20),
                      const Text(
                        'Two-Factor Authentication',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w800,
                          fontSize: 22,
                          color: AppTheme.textPrimary,
                          letterSpacing: 0.3,
                        ),
                      ),
                      const SizedBox(height: AppTheme.space8),
                      const Text(
                        'Enter the 6-digit verification code from your authenticator application to verify your session.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: AppTheme.fontBody,
                          fontSize: 13,
                          color: AppTheme.textSecondary,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppTheme.space32),

                ElevatedActionCard(
                  padding: const EdgeInsets.all(AppTheme.space24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'ENTER 6-DIGIT CODE',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.0,
                          color: AppTheme.textMuted,
                        ),
                      ),
                      const SizedBox(height: AppTheme.space12),
                      ArmOtpDigitInput(
                        controller: _codeController,
                        enabled: !_isLoading,
                        hasError: _hasError,
                        errorTrigger: _errorShakeCount,
                        semanticLabel: 'Enter 6-digit authenticator code',
                        onChanged: (_) {
                          if (_hasError) {
                            setState(() => _hasError = false);
                          }
                        },
                        onCompleted: (_) => _verify(),
                      ),
                      const SizedBox(height: AppTheme.space24),
                      BiomechanicalPrimaryButton(
                        label: 'VERIFY & LOGIN',
                        icon: Icons.verified_user_outlined,
                        state: _isLoading
                            ? ActionButtonState.loading
                            : (_hasError
                                ? ActionButtonState.error
                                : ActionButtonState.idle),
                        onPressed: _isLoading ? null : _verify,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppTheme.space20),

                TextButton(
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    context.go('/login');
                  },
                  child: const Text(
                    'Back to Login',
                    style: TextStyle(
                      fontFamily: AppTheme.fontBody,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textSecondary,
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
}
