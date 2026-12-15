import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/providers/biometric_provider.dart';
import '../../../core/storage/device_account_store.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/forged_surface_card.dart';
import '../../../core/widgets/mythic_fighter_avatar.dart';
import '../providers/auth_provider.dart';

/// Themed multi-account device switcher modal bottom sheet.
///
/// Used both:
/// 1. Inside `Settings -> Switch Account` while signed in (allows switching to
///    another saved account on this device or adding a new account without
///    destroying the current user's saved shortcut).
/// 2. From `WelcomeScreen` / `LoginScreen` while signed out (allows one-tap
///    session resume or email-prefilled sign-in when returning from logout or
///    Organization Portal).
class AccountSwitcherSheet extends ConsumerStatefulWidget {
  final bool isFromSettings;

  const AccountSwitcherSheet({
    super.key,
    this.isFromSettings = false,
  });

  static Future<void> show(
    BuildContext context,
    WidgetRef ref, {
    bool isFromSettings = false,
  }) async {
    await ref.read(savedDeviceAccountsProvider.notifier).refresh();
    if (!context.mounted) return;
    final tokens = ArmSphereThemeTokens.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: tokens.modalSurface,
      barrierColor: const Color(0xBD000000),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => AccountSwitcherSheet(isFromSettings: isFromSettings),
    );
  }

  @override
  ConsumerState<AccountSwitcherSheet> createState() =>
      _AccountSwitcherSheetState();
}

class _AccountSwitcherSheetState extends ConsumerState<AccountSwitcherSheet> {
  String? _busyUserId;
  bool _addingAccount = false;

  Future<void> _handleSelectAccount(SavedDeviceAccount account) async {
    if (_busyUserId != null || _addingAccount) return;
    HapticFeedback.selectionClick();
    setState(() => _busyUserId = account.userId);

    try {
      final result = await ref
          .read(authProvider.notifier)
          .switchToSavedAccount(account.userId);
      if (!mounted) return;

      final navigator = Navigator.of(context);
      final router = GoRouter.of(context);

      switch (result.outcome) {
        case AccountSwitchOutcome.alreadyActive:
          navigator.pop();
          return;
        case AccountSwitchOutcome.switched:
          navigator.pop();
          CrystalToast.success(
            context,
            'Switched to ${result.displayName ?? account.displayName}',
          );
          final nextStatus = ref.read(authProvider).status;
          router.go(
            nextStatus == AuthStatus.onboardingRequired
                ? '/onboarding'
                : '/home',
          );
          return;
        case AccountSwitchOutcome.reauthRequired:
          navigator.pop();
          final email = result.prefillEmail ?? account.email;
          CrystalToast.info(
            context,
            'Enter password to sign in as ${account.displayName}.',
          );
          final encodedEmail = Uri.encodeQueryComponent(email);
          router.go('/login?email=$encodedEmail');
          return;
        case AccountSwitchOutcome.failed:
          CrystalToast.error(
            context,
            result.message ?? 'Could not switch account right now.',
          );
          return;
      }
    } catch (_) {
      if (mounted) {
        CrystalToast.error(context, 'Unable to switch account right now.');
      }
    } finally {
      if (mounted) {
        setState(() => _busyUserId = null);
      }
    }
  }

  Future<void> _handleAddAnotherAccount() async {
    if (_busyUserId != null || _addingAccount) return;
    HapticFeedback.selectionClick();
    setState(() => _addingAccount = true);

    try {
      final authState = ref.read(authProvider);
      final isSignedIn = authState.status == AuthStatus.authenticated ||
          authState.status == AuthStatus.onboardingRequired;
      if (isSignedIn) {
        await ref.read(authProvider.notifier).prepareAddAnotherAccount();
      }
      if (!mounted) return;
      final router = GoRouter.of(context);
      Navigator.of(context).pop();
      if (isSignedIn) {
        router.go('/login');
      } else {
        router.push('/login');
      }
    } finally {
      if (mounted) {
        setState(() => _addingAccount = false);
      }
    }
  }

  Future<void> _confirmRemoveAccount(SavedDeviceAccount account) async {
    if (_busyUserId != null || _addingAccount) return;
    HapticFeedback.selectionClick();
    final tokens = ArmSphereThemeTokens.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) {
        final dTokens = ArmSphereThemeTokens.of(dialogCtx);
        return AlertDialog(
          backgroundColor: dTokens.modalSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: dTokens.cardBorder),
          ),
          title: Text(
            'Remove Saved Account?',
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontWeight: FontWeight.w800,
              fontSize: 17,
              color: dTokens.textPure,
            ),
          ),
          content: Text(
            'Remove ${account.displayName} (${account.email}) from saved accounts on this device? This only removes the quick-switch entry on this phone and will NOT delete your ArmSphere account.',
            style: TextStyle(
              fontFamily: AppTheme.fontBody,
              fontSize: 13.5,
              height: 1.45,
              color: dTokens.textSecondary,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: Text(
                'Cancel',
                style: TextStyle(
                  color: dTokens.textSecondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: dTokens.combatCrimson,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () => Navigator.of(dialogCtx).pop(true),
              child: const Text(
                'Remove',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;
    await ref
        .read(savedDeviceAccountsProvider.notifier)
        .removeAccount(account.userId);
    if (mounted) {
      CrystalToast.info(
        context,
        'Removed ${account.displayName} from this device.',
      );
    }
    // Keep tokens referenced cleanly for theme consistency.
    assert(tokens.modalSurface != Colors.transparent);
  }

  String _formatRoleLabel(String role) {
    switch (role.trim().toUpperCase()) {
      case 'REFEREE':
        return 'REFEREE';
      case 'SYSTEM_ADMIN':
      case 'SUPER_ADMIN':
      case 'ADMIN':
        return 'ADMIN';
      case 'ORGANIZATION':
        return 'ORG';
      default:
        return 'ATHLETE';
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final accounts = ref.watch(savedDeviceAccountsProvider);
    final authState = ref.watch(authProvider);
    final activeUserId = (authState.status == AuthStatus.authenticated ||
            authState.status == AuthStatus.onboardingRequired)
        ? resolveAuthenticatedUserId(authState)
        : null;

    return SafeArea(
      child: Container(
        key: const ValueKey<String>('device_account_switcher_sheet'),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        decoration: BoxDecoration(
          color: tokens.modalSurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(
            top: BorderSide(
              color: tokens.primaryAccent.withValues(alpha: 0.65),
              width: 1.2,
            ),
          ),
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
            const SizedBox(height: 16),
            Row(
              children: [
                Container(
                  width: 3.5,
                  height: 18,
                  decoration: BoxDecoration(
                    color: tokens.primaryAccent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.isFromSettings
                            ? 'SWITCH ACCOUNT'
                            : 'SAVED ACCOUNTS',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                          letterSpacing: 0.8,
                          color: tokens.primaryAccentLight,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        accounts.isEmpty
                            ? 'Sign in to remember accounts on this device'
                            : 'Tap an account to continue or switch instantly',
                        style: TextStyle(
                          fontFamily: AppTheme.fontBody,
                          fontSize: 12,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Close account switcher',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(
                    Icons.close_rounded,
                    color: tokens.textSecondary,
                    size: 20,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (accounts.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Column(
                  children: [
                    Icon(
                      Icons.switch_account_outlined,
                      size: 36,
                      color: tokens.textMuted,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'No saved accounts on this device yet.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: AppTheme.fontBody,
                        fontSize: 13,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ],
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  physics: const BouncingScrollPhysics(),
                  itemCount: accounts.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final account = accounts[index];
                    final isActive =
                        activeUserId != null && activeUserId == account.userId;
                    final isBusy = _busyUserId == account.userId;

                    return ForgedSurfaceCard(
                      key: ValueKey<String>(
                        'saved_account_tile_${account.userId}',
                      ),
                      dense: true,
                      borderRadius: 16,
                      borderColor: isActive
                          ? tokens.verifiedJade.withValues(alpha: 0.72)
                          : tokens.cardBorder,
                      edgeAccentColor:
                          isActive ? tokens.verifiedJade : null,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 11,
                      ),
                      onTap: isBusy ? null : () => _handleSelectAccount(account),
                      child: Row(
                        children: [
                          MythicFighterAvatar(
                            imageUrl: account.avatarUrl,
                            initial: account.displayName,
                            size: 44,
                            ringColor: isActive
                                ? tokens.verifiedJade
                                : tokens.primaryAccent,
                            enableRingGlow: false,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        account.displayName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontFamily: AppTheme.fontDisplay,
                                          fontWeight: FontWeight.w800,
                                          fontSize: 14,
                                          color: tokens.textPure,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: tokens.primaryAccent
                                            .withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: tokens.primaryAccent
                                              .withValues(alpha: 0.35),
                                        ),
                                      ),
                                      child: Text(
                                        _formatRoleLabel(account.role),
                                        style: TextStyle(
                                          fontFamily: AppTheme.fontDisplay,
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 0.5,
                                          color: tokens.primaryAccentLight,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  account.email,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontBody,
                                    fontSize: 12,
                                    color: tokens.textSecondary,
                                  ),
                                ),
                                if (!isActive) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    account.hasSavedSession
                                        ? 'Quick switch ready'
                                        : 'Password required to sign in',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontBody,
                                      fontSize: 11,
                                      color: account.hasSavedSession
                                          ? tokens.verifiedJade
                                          : tokens.textMuted,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          if (isBusy)
                            SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: tokens.primaryAccentLight,
                              ),
                            )
                          else if (isActive)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.verifiedJade
                                    .withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: tokens.verifiedJade
                                      .withValues(alpha: 0.55),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.check_circle_rounded,
                                    size: 14,
                                    color: tokens.verifiedJade,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    'Active',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: tokens.verifiedJade,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            IconButton(
                              key: ValueKey<String>(
                                'remove_saved_account_${account.userId}',
                              ),
                              tooltip: 'Remove from this device',
                              onPressed: () => _confirmRemoveAccount(account),
                              icon: Icon(
                                Icons.delete_outline_rounded,
                                size: 19,
                                color: tokens.textMuted,
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            const SizedBox(height: 16),
            SizedBox(
              height: 48,
              child: OutlinedButton.icon(
                key: const ValueKey<String>('switcher_add_another_account_btn'),
                onPressed: (_busyUserId != null || _addingAccount)
                    ? null
                    : _handleAddAnotherAccount,
                style: OutlinedButton.styleFrom(
                  backgroundColor: tokens.cardSurface,
                  foregroundColor: tokens.primaryAccentLight,
                  side: BorderSide(
                    color: tokens.primaryAccent.withValues(alpha: 0.7),
                    width: 1.15,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: _addingAccount
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: tokens.primaryAccentLight,
                        ),
                      )
                    : Icon(
                        Icons.person_add_alt_1_rounded,
                        size: 18,
                        color: tokens.primaryAccentLight,
                      ),
                label: const Text(
                  'Add / Sign In to Another Account',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    letterSpacing: 0.25,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
