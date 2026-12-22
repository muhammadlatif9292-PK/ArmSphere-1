import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_slash_painter.dart';
import '../../../core/widgets/crystal_stage_scaffold.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/status_chip.dart';
import '../../auth/providers/auth_provider.dart';
import '../../tournament/services/tournament_offline_store.dart';
import '../../../core/widgets/profile_qr_matrix_view.dart';
import '../widgets/arena_theme_switcher_card.dart';
import '../widgets/biometric_settings_tile.dart';
import '../../../core/providers/athlete_provider.dart';
import '../../../core/providers/referee_provider.dart';
import '../../../core/widgets/certification_issuer_card.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/official_qr_pass_sheet.dart';
import '../../verification/providers/verification_provider.dart';
import '../../dev_motion_lab/motion_lab_models.dart';

/// Account & Settings hub (spec §36). Every section maps to a real surface.
class SettingsHubScreen extends ConsumerWidget {
  const SettingsHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final double bottomDockGap = MainShellScope.dockTopBoundary(context);
    final auth = ref.watch(authProvider);
    final profile = auth.userProfile;
    final settingsQrPayload = TournamentOfflineStore.buildSettingsIdentityQr(profile);
    final userId = (profile?['id'] ?? profile?['userId'] ?? profile?['athleteId'] ?? profile?['sub'] ?? 'ath-local').toString();
    final userName = (profile?['displayName'] ??
            profile?['fullName'] ??
            profile?['name'] ??
            profile?['username'] ??
            (profile?['email'] != null
                ? profile!['email'].toString().split('@').first
                : null) ??
            'Verified Athlete')
        .toString();

    final tokens = ArmSphereThemeTokens.of(context);

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.arenaBackdrop,
      classicAssetOverride: ArmSphereAssets.stagePassportVault9x16,
      enableEmberVignette: true,
      extendBody: true,
      extendBodyBehindAppBar: false,
      safeAreaBottom: false,
      backdropDimming: 0.24,
      appBar: const MythicAppBar(
        leading: CrystalBackButton(),
        title: 'Settings',
        actions: [CrystalHomeButton()],
      ),
      body: CrystalVaporDissolve(
        bottomMargin: bottomDockGap,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            AppTheme.space16,
            AppTheme.space12,
            AppTheme.space16,
            MainShellScope.dockedScrollBottomPadding(context),
          ),
            children: [
              _sectionHeader(context, 'ATHLETE & OFFICIAL QR IDENTITY'),
              GestureDetector(
                onTap: () {
                  OfficialQrPassSheet.show(context: context, ref: ref);
                },
                onLongPress: () {
                  HapticFeedback.heavyImpact();
                  Clipboard.setData(ClipboardData(text: userId));
                  ScaffoldMessenger.of(context).showSnackBar(
                    CrystalSnackBar(
                      content: const Text('Athlete ID copied to clipboard'),
                      backgroundColor: tokens.semanticEmerald,
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                },
                child: ElevatedActionCard(
                  key: const ValueKey('settings_athlete_identity_qr_card'),
                  borderColor: tokens.primaryAccent.withValues(alpha: 0.55),
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: ArmSphereQrMatrixView(
                          data: settingsQrPayload,
                          size: 78,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'OFFICIAL ATHLETE QR IDENTITY',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 11.5,
                                      color: tokens.primaryAccent,
                                      letterSpacing: 0.6,
                                    ),
                                  ),
                                ),
                                StatusChip(
                                  label: 'OFFLINE READY',
                                  color: tokens.semanticEmerald,
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '$userName • ID: $userId',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontWeight: FontWeight.w800,
                                fontSize: 13.5,
                                color: tokens.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Tap to enlarge QR • Hold to copy ID',
                              style: TextStyle(
                                fontSize: 10.5,
                                color: tokens.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppTheme.space20),

                  _sectionHeader(context, 'ACCOUNT'),
                  ElevatedActionCard(
                    padding: EdgeInsets.zero,
                    enableSlashes: false,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(17),
                      child: Column(
                        children: [
                          const _SmartAccountRolesSettingsTile(rowIndex: 0),
                          const Divider(
                            height: 1,
                            thickness: 1,
                            color: Color(0x22FFFFFF),
                          ),
                          const BiometricSettingsTile(rowIndex: 1),
                          const Divider(
                            height: 1,
                            thickness: 1,
                            color: Color(0x22FFFFFF),
                          ),
                          _SettingsTile(
                            rowIndex: 2,
                            icon: Icons.shield_outlined,
                            title: 'Security & Active Sessions',
                            onTap: () => context.push('/session'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppTheme.space20),

                  _sectionHeader(context, 'RADAR & LOCATION PRIVACY'),
                  _RadarLocationPrivacyCard(
                    fallbackVisibility:
                        profile?['locationVisibility']?.toString(),
                  ),
                  const SizedBox(height: AppTheme.space20),

                  _sectionHeader(context, 'PREFERENCES'),
                  const ArenaThemeSwitcherCard(),
                  const SizedBox(height: AppTheme.space12),
                  ElevatedActionCard(
                    padding: EdgeInsets.zero,
                    enableSlashes: false,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(17),
                      child: Column(
                        children: [
                          _SettingsTile(
                            rowIndex: 3,
                            icon: Icons.notifications_outlined,
                            title: 'Notifications',
                            onTap: () => context.push('/notifications'),
                          ),
                          const Divider(
                            height: 1,
                            thickness: 1,
                            color: Color(0x22FFFFFF),
                          ),
                          _SettingsTile(
                            rowIndex: 4,
                            icon: Icons.payment,
                            title: 'Payment Methods',
                            onTap: () =>
                                context.push('/settings/payment-methods'),
                          ),
                          const Divider(
                            height: 1,
                            thickness: 1,
                            color: Color(0x22FFFFFF),
                          ),
                          _SettingsTile(
                            rowIndex: 5,
                            icon: Icons.confirmation_number_outlined,
                            title: 'My Tickets & Passes',
                            onTap: () => context.push('/settings/tickets'),
                          ),
                          const Divider(
                            height: 1,
                            thickness: 1,
                            color: Color(0x22FFFFFF),
                          ),
                          _SettingsTile(
                            rowIndex: 6,
                            icon: Icons.block_flipped,
                            title: 'Blocked Users',
                            onTap: () => context.push('/settings/blocked'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppTheme.space20),

                  _sectionHeader(context, 'SUPPORT & LEGAL'),
                  ElevatedActionCard(
                    padding: EdgeInsets.zero,
                    enableSlashes: false,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(17),
                      child: Column(
                        children: [
                          _SettingsTile(
                            rowIndex: 7,
                            icon: Icons.contact_support_outlined,
                            title: 'Support Requests',
                            onTap: () => context.push('/support'),
                          ),
                          const Divider(
                            height: 1,
                            thickness: 1,
                            color: Color(0x22FFFFFF),
                          ),
                          _SettingsTile(
                            rowIndex: 8,
                            icon: Icons.description_outlined,
                            title: 'Terms of Service',
                            onTap: () => context.push('/settings/terms'),
                          ),
                          const Divider(
                            height: 1,
                            thickness: 1,
                            color: Color(0x22FFFFFF),
                          ),
                          _SettingsTile(
                            rowIndex: 9,
                            icon: Icons.privacy_tip_outlined,
                            title: 'Privacy Policy',
                            onTap: () => context.push('/settings/privacy'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppTheme.space20),

                  if (MotionLabAccess.canAccess()) ...[
                    _sectionHeader(context, 'DEVELOPER'),
                    ElevatedActionCard(
                      padding: EdgeInsets.zero,
                      enableSlashes: false,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(17),
                        child: KeyedSubtree(
                          key: const ValueKey('settings_motion_lab_dev_tile'),
                          child: _SettingsTile(
                            rowIndex: 10,
                            icon: Icons.science_outlined,
                            title: 'Motion Lab (Dev)',
                            subtitle:
                                'Isolated table physics & theme preview sandbox',
                            onTap: () => context.push('/dev/motion-lab'),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppTheme.space20),
                  ],

                  _sectionHeader(context, 'DANGER ZONE'),
                  ElevatedActionCard(
                    padding: EdgeInsets.zero,
                    enableSlashes: false,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(17),
                      child: Column(
                        children: [
                          _SettingsTile(
                            rowIndex: 10,
                            icon: Icons.delete_forever,
                            iconColor: AppTheme.error,
                            title: 'Delete Account',
                            titleColor: AppTheme.error,
                            onTap: () => context.push('/settings/deletion'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppTheme.space24),
                ],
              ),
            ),
        );
  }

  void _showSupportModal(BuildContext context) {
    HapticFeedback.lightImpact();
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) {
        return CrystalModalSheet(
          title: 'ARMSPHERE HELPDESK',
          subtitle: 'Official Support & Federation Operations Assistance',
          headerIcon: Icons.support_agent_rounded,
          primaryActionLabel: 'Close',
          onPrimaryAction: () => Navigator.of(ctx).pop(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Need assistance with your account, rules, disputes, or tournament operations? Our dedicated support team is available.',
                style: TextStyle(fontSize: 13, color: AppTheme.textSecondary, height: 1.4),
              ),
              const SizedBox(height: AppTheme.space16),
              Container(
                padding: const EdgeInsets.all(AppTheme.space14),
                decoration: BoxDecoration(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0x38FFFFFF)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'DIRECT EMAIL SUPPORT',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1.1, color: AppTheme.textMuted),
                    ),
                    const SizedBox(height: AppTheme.space8),
                    Row(
                      children: [
                        const Icon(Icons.email_outlined, size: 18, color: AppTheme.primaryOrange),
                        const SizedBox(width: 8),
                        const SelectableText(
                          'support@armsphere.pk',
                          style: TextStyle(fontWeight: FontWeight.w600, color: AppTheme.textPrimary, fontSize: 14),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppTheme.space6),
                    const Text(
                      'All verified inquiries are routed into the official ArmSphere Helpdesk queue.',
                      style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _sectionHeader(BuildContext context, String label) {
    final tokens = ArmSphereThemeTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTheme.space8, left: AppTheme.space4),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
              letterSpacing: 1.2,
              fontWeight: FontWeight.bold,
              color: tokens.textSecondary,
            ),
      ),
    );
  }
}

class _SettingsTile extends StatelessWidget {
  final int rowIndex;
  final IconData icon;
  final Color? iconColor;
  final String title;
  final Color? titleColor;
  final String? subtitle;
  final VoidCallback onTap;

  const _SettingsTile({
    this.rowIndex = 0,
    required this.icon,
    this.iconColor,
    required this.title,
    this.titleColor,
    this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return CrystalSlashWrapper.sequentialRow(
      rowIndex: rowIndex,
      borderRadius: BorderRadius.zero,
      child: Material(
        color: Colors.transparent,
        child: ListTile(
          leading: Icon(icon, color: iconColor ?? tokens.textPrimary, size: 22),
          title: Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: titleColor ?? tokens.textPrimary,
              fontSize: 14,
              shadows: AppTheme.crystalTextShadows,
            ),
          ),
          subtitle: subtitle != null
              ? Text(
                  subtitle!,
                  style: TextStyle(fontSize: 12, color: tokens.textSecondary),
                )
              : null,
          trailing: Icon(Icons.chevron_right, size: 20, color: tokens.textMuted),
          onTap: () {
            HapticFeedback.lightImpact();
            onTap();
          },
        ),
      ),
    );
  }
}

/// In-app account deletion (Apple requirement for account-based apps).
class AccountDeletionScreen extends ConsumerStatefulWidget {
  const AccountDeletionScreen({super.key});

  @override
  ConsumerState<AccountDeletionScreen> createState() => _AccountDeletionScreenState();
}

class _AccountDeletionScreenState extends ConsumerState<AccountDeletionScreen> {
  bool _acknowledged = false;
  bool _deleting = false;

  Future<void> _confirmAndDeleteAccount() async {
    HapticFeedback.mediumImpact();
    final tokens = ArmSphereThemeTokens.of(context);
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final dialogTokens = ArmSphereThemeTokens.of(ctx);
        return AlertDialog(
          backgroundColor: dialogTokens.modalSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppTheme.radiusLarge),
            side: BorderSide(color: dialogTokens.cardBorder),
          ),
          title: Row(
            children: [
              Icon(
                Icons.warning_amber_rounded,
                color: dialogTokens.combatCrimson,
                size: 24,
              ),
              const SizedBox(width: AppTheme.space8),
              Expanded(
                child: Text(
                  'Confirm Account Deletion',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    fontFamily: AppTheme.fontDisplay,
                    color: dialogTokens.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            'Are you absolutely sure you want to permanently delete your ArmSphere account? '
            'All athlete passport data, rankings, and active sessions will be permanently purged. '
            'This action cannot be undone.',
            style: TextStyle(
              fontSize: 13,
              color: dialogTokens.textSecondary,
              height: 1.4,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Keep Account'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: tokens.combatCrimson,
              ),
              child: const Text('Permanently Delete'),
            ),
          ],
        );
      },
    );

    if (confirm == true) {
      await _deleteAccount();
    }
  }

  Future<void> _deleteAccount() async {
    HapticFeedback.heavyImpact();
    setState(() => _deleting = true);
    try {
      await ref.read(authProvider.notifier).deleteAccount();
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (e) {
      if (!mounted) return;
      setState(() => _deleting = false);
      final tokens = ArmSphereThemeTokens.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text('Could not delete account: $e'),
          backgroundColor: tokens.combatCrimson,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.arenaBackdrop,
      classicAssetOverride: ArmSphereAssets.stagePassportVault9x16,
      enableEmberVignette: true,
      extendBodyBehindAppBar: false,
      safeAreaTop: true,
      safeAreaBottom: false,
      backdropDimming: 0.24,
      appBar: const MythicAppBar(
        leading: CrystalBackButton(),
        title: 'Delete Account',
        actions: [CrystalHomeButton()],
      ),
      body: CrystalVaporDissolve(
        bottomMargin: MediaQuery.paddingOf(context).bottom + 8.0,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            AppTheme.space16,
            AppTheme.space12,
            AppTheme.space16,
            MediaQuery.paddingOf(context).bottom + 24.0,
          ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ElevatedActionCard(
              padding: const EdgeInsets.all(AppTheme.space20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(AppTheme.space8),
                        decoration: BoxDecoration(
                          color: Colors.transparent,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: tokens.combatCrimson.withValues(alpha: 0.5),
                          ),
                        ),
                        child: Icon(
                          Icons.warning_amber_rounded,
                          color: tokens.combatCrimson,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: AppTheme.space12),
                      Text(
                        'This action is irreversible',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: tokens.textPrimary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppTheme.space16),
                  Text(
                    'Deleting your account will:',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: tokens.textPrimary,
                    ),
                  ),
                  const SizedBox(height: AppTheme.space10),
                  const _Bullet('Permanently terminate your login — you will never be able to sign in again with this email.'),
                  const _Bullet('Anonymize your name and contact details from the platform index.'),
                  const _Bullet('Remove your athlete profile from all public searches and leaderboards.'),
                  const _Bullet('Sign out and revoke every device session immediately.'),
                  const SizedBox(height: AppTheme.space12),
                  Text(
                    'Your historical match outcomes remain part of official federation records '
                    'for competitive integrity but will be detached from your personal identity.',
                    style: TextStyle(
                      fontSize: 12,
                      color: tokens.textSecondary,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppTheme.space16),
            // ElevatedActionCard paints its background with a DecoratedBox;
            // CheckboxListTile needs its own Material ancestor for ink/splash.
            Material(
              type: MaterialType.transparency,
              child: CheckboxListTile(
                value: _acknowledged,
                activeColor: tokens.combatCrimson,
                onChanged: _deleting
                    ? null
                    : (v) {
                        HapticFeedback.lightImpact();
                        setState(() => _acknowledged = v ?? false);
                      },
                title: const Text(
                  'I understand that this permanently deletes my account.',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
                ),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
              ),
            ),
            const SizedBox(height: AppTheme.space16),
            Builder(
              builder: (context) {
                final bool isEnabled = _acknowledged && !_deleting;
                return AnimatedContainer(
                  key: const ValueKey<String>('delete_account_cta_container'),
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  height: 52,
                  decoration: BoxDecoration(
                    gradient: isEnabled
                        ? const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color(0xFFC81E1E),
                              Color(0xFF991B1B),
                            ],
                          )
                        : null,
                    color: isEnabled
                        ? null
                        : tokens.cardSurface.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isEnabled
                          ? Colors.white.withValues(alpha: 0.28)
                          : tokens.cardBorder.withValues(alpha: 0.55),
                      width: isEnabled ? 1.2 : 1.0,
                    ),
                    boxShadow: isEnabled
                        ? [
                            BoxShadow(
                              color: const Color(0xFFC81E1E)
                                  .withValues(alpha: 0.35),
                              blurRadius: 14,
                              offset: const Offset(0, 4),
                            ),
                          ]
                        : const [],
                  ),
                  child: ElevatedButton(
                    key: const ValueKey<String>('delete_account_submit_btn'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      disabledBackgroundColor: Colors.transparent,
                      foregroundColor: Colors.white,
                      disabledForegroundColor:
                          tokens.textMuted.withValues(alpha: 0.65),
                      elevation: 0,
                      shadowColor: Colors.transparent,
                      minimumSize: const Size.fromHeight(52),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: isEnabled ? _confirmAndDeleteAccount : null,
                    child: _deleting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text(
                            'Permanently Delete My Account',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.3,
                              color: isEnabled
                                  ? Colors.white
                                  : tokens.textMuted.withValues(alpha: 0.68),
                            ),
                          ),
                  ),
                );
              },
            ),
          ],
        ),
        ),
      ),
    );
  }
}

/// Terms of Service — static legal content describing actual platform rules.
class TermsScreen extends StatelessWidget {
  const TermsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.arenaBackdrop,
      classicAssetOverride: ArmSphereAssets.stagePassportVault9x16,
      enableEmberVignette: true,
      extendBodyBehindAppBar: false,
      safeAreaTop: true,
      safeAreaBottom: false,
      backdropDimming: 0.24,
      appBar: const MythicAppBar(
        leading: CrystalBackButton(),
        title: 'Terms of Service',
        actions: [CrystalHomeButton()],
      ),
      body: CrystalVaporDissolve(
        bottomMargin: MediaQuery.paddingOf(context).bottom + 8.0,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            AppTheme.space16,
            AppTheme.space12,
            AppTheme.space16,
            MediaQuery.paddingOf(context).bottom + 24.0,
          ),
        children: const [
          ElevatedActionCard(
            padding: EdgeInsets.all(AppTheme.space20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _LegalHeading('1. The Service'),
                _LegalBody(
                    'ArmSphere is a platform for armwrestling athletes, referees, '
                    'clubs and event organizers. It provides rankings, competition '
                    'management, officiating tools and community features.'),
                SizedBox(height: 16),
                _LegalHeading('2. Your Account'),
                _LegalBody(
                    'You must provide accurate registration information and are '
                    'responsible for activity under your account. You may delete '
                    'your account at any time from Settings; deletion is permanent '
                    'and anonymizes your identity.'),
                SizedBox(height: 16),
                _LegalHeading('3. Competition Data'),
                _LegalBody(
                    'Match results, ELO ratings and certifications recorded through '
                    'the platform constitute official competition history. Attempting '
                    'to manipulate scores, ratings or other users\' data is prohibited.'),
                SizedBox(height: 16),
                _LegalHeading('4. Payments'),
                _LegalBody(
                    'Tournament entry fees are processed through our payment provider. '
                    'Refunds are governed by the organizer\'s published policy for the '
                    'specific event.'),
                SizedBox(height: 16),
                _LegalHeading('5. Community Conduct'),
                _LegalBody(
                    'Harassment, hate speech and illegal content are prohibited. '
                    'Reported content is reviewed through the platform governance '
                    'workflow, and accounts may be suspended for violations.'),
                SizedBox(height: 16),
                _LegalHeading('6. Changes'),
                _LegalBody(
                    'These terms may be updated as the platform evolves. Material '
                    'changes are announced in-app before taking effect.'),
              ],
            ),
          ),
        ],
        ),
      ),
    );
  }
}

/// Privacy Policy — describes the actual data handling implemented by the API.
class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.arenaBackdrop,
      classicAssetOverride: ArmSphereAssets.stagePassportVault9x16,
      enableEmberVignette: true,
      extendBodyBehindAppBar: false,
      safeAreaTop: true,
      safeAreaBottom: false,
      backdropDimming: 0.24,
      appBar: const MythicAppBar(
        leading: CrystalBackButton(),
        title: 'Privacy Policy',
        actions: [CrystalHomeButton()],
      ),
      body: CrystalVaporDissolve(
        bottomMargin: MediaQuery.paddingOf(context).bottom + 8.0,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            AppTheme.space16,
            AppTheme.space12,
            AppTheme.space16,
            MediaQuery.paddingOf(context).bottom + 24.0,
          ),
        children: const [
          ElevatedActionCard(
            padding: EdgeInsets.all(AppTheme.space20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _LegalHeading('Data We Collect'),
                _LegalBody(
                    'Account details (email, name), athlete profile data (province, '
                    'city, biometrics you enter), competition results, and technical '
                    'session metadata such as device type and IP address used for '
                    'account security.'),
                SizedBox(height: 16),
                _LegalHeading('How It Is Used'),
                _LegalBody(
                    'To operate rankings and competitions, secure your account, '
                    'process payments, and deliver notifications you opt into. '
                    'We do not sell personal data.'),
                SizedBox(height: 16),
                _LegalHeading('Profile Visibility Controls'),
                _LegalBody(
                    'Your profile visibility and searchability can be adjusted from '
                    'your profile settings. Private profiles are excluded from '
                    'public search results.'),
                SizedBox(height: 16),
                _LegalHeading('Data Retention & Deletion'),
                _LegalBody(
                    'Deleting your account deactivates your credential, anonymizes '
                    'your identity fields and revokes all sessions immediately. '
                    'Competition integrity records are retained without personal '
                    'identifiers. Audit logs never contain passwords or tokens.'),
                SizedBox(height: 16),
                _LegalHeading('Security'),
                _LegalBody(
                    'Passwords are stored only as salted hashes. Sessions use '
                    'rotating refresh tokens with reuse detection. All privileged '
                    'actions are recorded in a tamper-evident audit trail.'),
                SizedBox(height: 16),
                _LegalHeading('Your Rights'),
                _LegalBody(
                    'You may access and correct your data in-app, export what is '
                    'shown on your profile, control visibility, and delete your '
                    'account permanently at any time.'),
              ],
            ),
          ),
        ],
        ),
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  final String text;
  const _Bullet(this.text);

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Icon(Icons.circle, size: 6, color: tokens.combatCrimson),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13,
                height: 1.35,
                color: tokens.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LegalHeading extends StatelessWidget {
  final String text;
  const _LegalHeading(this.text);

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return Text(
      text,
      style: TextStyle(
        fontFamily: AppTheme.fontDisplay,
        fontWeight: FontWeight.bold,
        fontSize: 15,
        color: tokens.textPrimary,
      ),
    );
  }
}

class _LegalBody extends StatelessWidget {
  final String text;
  const _LegalBody(this.text);

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(
        text,
        style: TextStyle(fontSize: 13, height: 1.5, color: tokens.textSecondary),
      ),
    );
  }
}

class _RadarLocationPrivacyCard extends ConsumerStatefulWidget {
  final String? fallbackVisibility;

  const _RadarLocationPrivacyCard({this.fallbackVisibility});

  @override
  ConsumerState<_RadarLocationPrivacyCard> createState() =>
      _RadarLocationPrivacyCardState();
}

class _RadarLocationPrivacyCardState
    extends ConsumerState<_RadarLocationPrivacyCard> {
  String? _optimisticMode;
  bool _saving = false;

  static const _options = <({
    String value,
    String title,
    String subtitle,
    IconData icon,
    Color accent,
  })>[
    (
      value: 'AREA',
      title: 'Area Visible',
      subtitle:
          'Show approximate city/area (~1 km fuzzed, never your exact home address).',
      icon: Icons.radar_rounded,
      accent: AppTheme.cyan,
    ),
    (
      value: 'TRAVEL_ONLY',
      title: 'Traveling Only',
      subtitle:
          'Stay hidden by default. Only appear on Radar when you drop a Travel or Sparring Beacon.',
      icon: Icons.flight_takeoff_rounded,
      accent: AppTheme.goldPrimary,
    ),
    (
      value: 'GHOST',
      title: 'Ghost Mode',
      subtitle:
          'Completely invisible on ArmSphere Radar — hides both your home area and beacons.',
      icon: Icons.visibility_off_rounded,
      accent: AppTheme.crimson,
    ),
  ];

  String _resolveCurrentMode(AsyncValue<Map<String, dynamic>> profileAsync) {
    if (_optimisticMode != null) return _optimisticMode!;
    final fromAsync = profileAsync.valueOrNull?['locationVisibility']?.toString();
    final raw = (fromAsync ?? widget.fallbackVisibility ?? 'AREA').toUpperCase();
    if (raw == 'TRAVEL_ONLY' || raw == 'GHOST' || raw == 'AREA') {
      return raw;
    }
    return 'AREA';
  }

  Future<void> _selectMode(String mode, String label) async {
    if (_saving) return;
    HapticFeedback.selectionClick();
    final previous = _optimisticMode;
    setState(() {
      _optimisticMode = mode;
      _saving = true;
    });

    try {
      await ref
          .read(athleteProfileProvider.notifier)
          .updateLocationVisibility(mode);
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text('Radar privacy updated: $label'),
          backgroundColor: AppTheme.emerald,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _optimisticMode = previous;
        _saving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text(
            'Could not update Radar privacy. Check your connection and try again.',
          ),
          backgroundColor: AppTheme.crimson,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final profileAsync = ref.watch(athleteProfileProvider);
    final selectedMode = _resolveCurrentMode(profileAsync);

    return ElevatedActionCard(
      key: const ValueKey('settings_radar_location_privacy_card'),
      padding: EdgeInsets.zero,
      enableSlashes: false,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(17),
        child: Column(
          children: [
            for (var i = 0; i < _options.length; i++) ...[
              Builder(
                builder: (context) {
                  final opt = _options[i];
                  final isSelected = selectedMode == opt.value;
                  return InkWell(
                    onTap: _saving
                        ? null
                        : () => _selectMode(opt.value, opt.title),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? opt.accent.withValues(alpha: 0.09)
                            : Colors.transparent,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: opt.accent.withValues(
                                alpha: isSelected ? 0.22 : 0.10,
                              ),
                              border: Border.all(
                                color: opt.accent.withValues(
                                  alpha: isSelected ? 0.85 : 0.30,
                                ),
                              ),
                            ),
                            child: Icon(
                              opt.icon,
                              size: 17,
                              color: isSelected
                                  ? opt.accent
                                  : AppTheme.textSecondary,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        opt.title,
                                        style: TextStyle(
                                          fontFamily: AppTheme.fontDisplay,
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13.5,
                                          color: isSelected
                                              ? AppTheme.textPure
                                              : AppTheme.textPrimary,
                                        ),
                                      ),
                                    ),
                                    if (isSelected && _saving)
                                      const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: AppTheme.goldPrimary,
                                        ),
                                      )
                                    else
                                      Icon(
                                        isSelected
                                            ? Icons.radio_button_checked_rounded
                                            : Icons.radio_button_off_rounded,
                                        size: 20,
                                        color: isSelected
                                            ? opt.accent
                                            : AppTheme.textMuted,
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  opt.subtitle,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    height: 1.35,
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const Divider(
                height: 1,
                thickness: 1,
                color: Color(0x22FFFFFF),
              ),
            ],
            _SettingsTile(
              rowIndex: 2,
              icon: Icons.radar_rounded,
              iconColor: AppTheme.crimson,
              title: 'Open ArmSphere Radar',
              onTap: () {
                HapticFeedback.selectionClick();
                context.push('/radar');
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Top-of-Settings Role Switch / Certification Application state.
enum SettingsRoleEntryKind {
  switchToReferee,
  switchToAthlete,
  refereePending,
  applyEligible,
  applyNeedsVerification,
}

class SettingsRoleEntrySpec {
  final SettingsRoleEntryKind kind;
  final String title;
  final String subtitle;
  final String? actionLabel;
  final String? issuerBadge;

  const SettingsRoleEntrySpec({
    required this.kind,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.issuerBadge,
  });
}

/// Pure resolver deciding what the top-of-Settings Role Action Card shows.
SettingsRoleEntrySpec resolveSettingsRoleEntry({
  required String? activeRole,
  required List<String> verifiedRoles,
  required List<Map<String, dynamic>> certifications,
  required List<Map<String, dynamic>> pendingApplications,
  required bool isVerifiedAthlete,
}) {
  final currentRole = (activeRole ?? 'ATHLETE').trim().toUpperCase();
  final hasRefereeRole =
      verifiedRoles.any((r) => r.trim().toUpperCase() == 'REFEREE');

  Map<String, dynamic>? activeCert;
  final now = DateTime.now();
  for (final cert in certifications) {
    final status = (cert['status'] ?? 'ACTIVE').toString().trim().toUpperCase();
    if (status != 'ACTIVE') continue;
    final exp = cert['expiresAt']?.toString();
    if (exp != null && exp.isNotEmpty && exp != 'null') {
      final parsed = DateTime.tryParse(exp);
      if (parsed != null && !parsed.isAfter(now)) continue;
    }
    activeCert = cert;
    break;
  }

  if (hasRefereeRole || activeCert != null) {
    final issuerInfo =
        activeCert != null ? resolveCertificationIssuerInfo(activeCert) : null;
    final issuerText = issuerInfo != null
        ? issuerInfo.badgeLabel
        : 'Official Table Scoring & Verification';

    if (currentRole == 'REFEREE') {
      return SettingsRoleEntrySpec(
        kind: SettingsRoleEntryKind.switchToAthlete,
        title: 'Referee Mode Active',
        subtitle: '$issuerText • Tap to return to Athlete mode',
        actionLabel: 'Switch to Athlete',
        issuerBadge: issuerInfo?.badgeLabel,
      );
    }
    return SettingsRoleEntrySpec(
      kind: SettingsRoleEntryKind.switchToReferee,
      title: 'Referee Console',
      subtitle: issuerText,
      actionLabel: 'Switch',
      issuerBadge: issuerInfo?.badgeLabel,
    );
  }

  Map<String, dynamic>? pendingRefApp;
  for (final app in pendingApplications) {
    final requested = (app['requestedRole'] ?? '').toString().trim().toUpperCase();
    final status = (app['status'] ?? 'PENDING').toString().trim().toUpperCase();
    if (requested == 'REFEREE' && (status == 'PENDING' || status.isEmpty)) {
      pendingRefApp = app;
      break;
    }
  }

  if (pendingRefApp != null) {
    final rawTargetIssuer = (pendingRefApp['targetIssuerShortLabel'] ??
            pendingRefApp['targetIssuerDisplayName'] ??
            pendingRefApp['organizationAbbreviation'] ??
            pendingRefApp['organizationName'] ??
            pendingRefApp['teamName'] ??
            '')
        .toString()
        .trim();
    final targetIssuer = rawTargetIssuer.isNotEmpty
        ? rawTargetIssuer
        : ((pendingRefApp['targetIssuerType'] ?? '').toString().toUpperCase() ==
                'ORGANIZATION'
            ? 'Organization'
            : ((pendingRefApp['targetIssuerType'] ?? '')
                        .toString()
                        .toUpperCase() ==
                    'TEAM'
                ? 'Eligible Team'
                : 'ArmSphere'));
    return SettingsRoleEntrySpec(
      kind: SettingsRoleEntryKind.refereePending,
      title: 'Referee Certification Pending',
      subtitle: 'Certification Pending • Sent to $targetIssuer',
    );
  }

  if (isVerifiedAthlete) {
    return const SettingsRoleEntrySpec(
      kind: SettingsRoleEntryKind.applyEligible,
      title: 'Referee Certification',
      subtitle: 'Apply through ArmSphere, an Organization, or Eligible Team',
      actionLabel: 'Apply for Certification',
    );
  }

  return const SettingsRoleEntrySpec(
    kind: SettingsRoleEntryKind.applyNeedsVerification,
    title: 'Referee Certification',
    subtitle: 'Verify your identity to apply for Referee certification',
    actionLabel: 'Verify Identity',
  );
}

enum SmartAccountRolesTileMode {
  standard,
  directSwitchToReferee,
  directSwitchToAthlete,
  multiRolePicker,
}

@immutable
class SmartAccountRolesTileSpec {
  final SmartAccountRolesTileMode mode;
  final String title;
  final String? subtitle;
  final String? badgeCountLabel;
  final String? targetRole;

  const SmartAccountRolesTileSpec({
    required this.mode,
    required this.title,
    this.subtitle,
    this.badgeCountLabel,
    this.targetRole,
  });
}

/// Resolves the smart `Account Roles` row inside Settings -> `ACCOUNT`:
/// - Athlete-only: normal role discovery/certification flow.
/// - Dual-role (Athlete + Certified Referee ONLY, no Admin): direct switch confirmation.
/// - Admin / 3+ authorized roles: `Switch Role` with role count badge opening `/settings/roles`.
SmartAccountRolesTileSpec resolveSmartAccountRolesTile({
  required String? activeRole,
  required List<String> verifiedRoles,
  required List<Map<String, dynamic>> certifications,
}) {
  final current = (activeRole ?? 'ATHLETE').trim().toUpperCase();
  final authorized = <String>{'ATHLETE'};
  for (final r in verifiedRoles) {
    final upper = r.trim().toUpperCase();
    if (upper.isNotEmpty) authorized.add(upper);
  }
  if (current.isNotEmpty) {
    authorized.add(current);
  }

  final now = DateTime.now();
  for (final cert in certifications) {
    final status = (cert['status'] ?? 'ACTIVE').toString().trim().toUpperCase();
    if (status != 'ACTIVE') continue;
    final exp = cert['expiresAt']?.toString();
    if (exp != null && exp.isNotEmpty && exp != 'null') {
      final parsed = DateTime.tryParse(exp);
      if (parsed != null && !parsed.isAfter(now)) continue;
    }
    authorized.add('REFEREE');
    break;
  }

  final bool isAdmin =
      authorized.contains('SYSTEM_ADMIN') || authorized.contains('ADMIN');
  final bool hasReferee = authorized.contains('REFEREE');

  if (isAdmin || authorized.length >= 3) {
    return SmartAccountRolesTileSpec(
      mode: SmartAccountRolesTileMode.multiRolePicker,
      title: 'Switch Role',
      subtitle: '${authorized.length} authorized roles',
      badgeCountLabel: '${authorized.length}',
    );
  }

  if (hasReferee && authorized.length == 2) {
    if (current == 'REFEREE') {
      return const SmartAccountRolesTileSpec(
        mode: SmartAccountRolesTileMode.directSwitchToAthlete,
        title: 'Switch to Athlete Role',
        subtitle: 'Currently active in Referee mode',
        targetRole: 'ATHLETE',
      );
    }
    return const SmartAccountRolesTileSpec(
      mode: SmartAccountRolesTileMode.directSwitchToReferee,
      title: 'Switch to Referee Role',
      subtitle: 'Certified Referee • Tap to switch',
      targetRole: 'REFEREE',
    );
  }

  return const SmartAccountRolesTileSpec(
    mode: SmartAccountRolesTileMode.standard,
    title: 'Account Roles',
    subtitle: 'Referee certification & role access',
  );
}

class _SmartAccountRolesSettingsTile extends ConsumerStatefulWidget {
  final int rowIndex;

  const _SmartAccountRolesSettingsTile({required this.rowIndex});

  @override
  ConsumerState<_SmartAccountRolesSettingsTile> createState() =>
      _SmartAccountRolesSettingsTileState();
}

class _SmartAccountRolesSettingsTileState
    extends ConsumerState<_SmartAccountRolesSettingsTile> {
  bool _switching = false;

  Future<void> _confirmAndSwitch(String targetRole) async {
    if (_switching) return;
    final tokens = ArmSphereThemeTokens.of(context);
    final isToReferee = targetRole.toUpperCase() == 'REFEREE';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: tokens.modalSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: tokens.cardBorder),
        ),
        title: Text(
          isToReferee ? 'Switch to Referee Role?' : 'Switch to Athlete Role?',
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontWeight: FontWeight.w800,
            color: tokens.textPrimary,
          ),
        ),
        content: Text(
          isToReferee
              ? 'You will enter Referee officiating mode for assigned bouts and tables.'
              : 'You will return to your personal Athlete Arena and Passport.',
          style: TextStyle(color: tokens.textSecondary, fontSize: 13.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: Text('Cancel', style: TextStyle(color: tokens.textMuted)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: tokens.primaryAccent,
              foregroundColor:
                  tokens.isLight ? Colors.white : const Color(0xFF0E0A06),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: Text(
              isToReferee ? 'Switch to Referee' : 'Switch to Athlete',
              style: const TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final router = GoRouter.maybeOf(context);
    setState(() => _switching = true);
    try {
      final upper = targetRole.toUpperCase();
      if (upper == 'REFEREE' &&
          !ref.read(authProvider).verifiedRoles.contains('REFEREE')) {
        await ref.read(authProvider.notifier).refreshUserRoles();
      }
      await ref.read(authProvider.notifier).switchActiveRole(upper);
      if (!mounted) return;
      if (router != null) {
        router.go(upper == 'REFEREE' ? '/referee/dashboard' : '/home');
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text('Could not switch role: $e'),
          backgroundColor: tokens.combatCrimson,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final auth = ref.watch(authProvider);
    final certs = ref.watch(refereeCertificationsProvider).valueOrNull ??
        const <Map<String, dynamic>>[];
    final spec = resolveSmartAccountRolesTile(
      activeRole: auth.activeRole ?? auth.userProfile?['role']?.toString(),
      verifiedRoles: auth.verifiedRoles,
      certifications: certs,
    );

    final bool isDirectSwitch =
        spec.mode == SmartAccountRolesTileMode.directSwitchToReferee ||
            spec.mode == SmartAccountRolesTileMode.directSwitchToAthlete;
    final IconData iconData = isDirectSwitch
        ? Icons.swap_horiz_rounded
        : (spec.mode == SmartAccountRolesTileMode.multiRolePicker
            ? Icons.admin_panel_settings_outlined
            : Icons.badge_outlined);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const ValueKey<String>('settings_smart_account_roles_tile'),
        onTap: _switching
            ? null
            : () {
                HapticFeedback.selectionClick();
                if (isDirectSwitch && spec.targetRole != null) {
                  _confirmAndSwitch(spec.targetRole!);
                } else {
                  context.push('/settings/roles');
                }
              },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: tokens.recessedSurface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: tokens.cardBorder,
                    width: 1.0,
                  ),
                ),
                child: Icon(
                  iconData,
                  size: 18,
                  color: isDirectSwitch
                      ? tokens.primaryAccent
                      : tokens.textSecondary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      spec.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: tokens.textPrimary,
                      ),
                    ),
                    if (spec.subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        spec.subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (spec.badgeCountLabel != null) ...[
                Container(
                  key: const ValueKey<String>('settings_roles_count_badge'),
                  margin: const EdgeInsets.only(right: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2.5,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.primaryAccent.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: tokens.primaryAccent.withValues(alpha: 0.45),
                      width: 0.9,
                    ),
                  ),
                  child: Text(
                    spec.badgeCountLabel!,
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: tokens.primaryAccentLight,
                    ),
                  ),
                ),
              ],
              if (_switching)
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: tokens.primaryAccent,
                  ),
                )
              else
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: tokens.textMuted,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
