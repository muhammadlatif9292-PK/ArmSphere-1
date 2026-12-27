import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/dependency_providers.dart';
import '../../../core/providers/organization_session_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/display_formatters.dart';
import '../../../core/widgets/organization_crest_avatar.dart';
import '../../../core/widgets/sync_status_pill.dart';
import '../../../core/widgets/tactile_press_wrapper.dart';
import '../../tournament/screens/tournament_operator_dashboard_screen.dart';

/// Standalone Autonomous Dockless Organization Deck Screen
///
/// The Organization Portal is a standalone, dockless operational workstation.
/// It contains ZERO bottom navigation buttons (no Arena, Discover, Events,
/// Community, or Passport tabs) and hosts the Tournament Operator 4-stage engine
/// scoped strictly to the authenticated Sanctioning Organization.
class OrganizationDeckScreen extends ConsumerStatefulWidget {
  const OrganizationDeckScreen({super.key});

  @override
  ConsumerState<OrganizationDeckScreen> createState() =>
      _OrganizationDeckScreenState();
}

class _OrganizationDeckScreenState
    extends ConsumerState<OrganizationDeckScreen> with WidgetsBindingObserver {
  bool _isSubViewActive = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _ensureOfflineSyncActive();
      ref.read(organizationSessionProvider.notifier).refreshSessionFromServer();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _ensureOfflineSyncActive();
    }
  }

  void _ensureOfflineSyncActive() {
    try {
      final manager = ref.read(offlineSyncManagerProvider);
      final orgId = ref.read(organizationSessionProvider).orgId;
      manager.startListening();
      unawaited(manager.syncQueue(activeOrgId: orgId).catchError((_) {}));
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _confirmExitWorkstation(BuildContext context) async {
    HapticFeedback.mediumImpact();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final dTokens = ArmSphereThemeTokens.of(dialogContext);
        return AlertDialog(
          backgroundColor: dTokens.modalSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(
              color: dTokens.primaryAccent.withValues(alpha: 0.45),
              width: 1.2,
            ),
          ),
          title: Row(
            children: [
              Icon(
                Icons.lock_outline_rounded,
                color: dTokens.primaryAccent,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'LOCK WORKSTATION',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.1,
                    color: dTokens.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            'Exit Organization Deck? This will lock the workstation.',
            style: TextStyle(
              fontFamily: AppTheme.fontBody,
              fontSize: 14,
              height: 1.45,
              color: dTokens.textSecondary,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(
                'CANCEL',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.w700,
                  color: dTokens.textSecondary,
                ),
              ),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: dTokens.combatCrimson,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              icon: const Icon(Icons.logout_rounded, size: 16),
              label: const Text(
                'LOCK & EXIT',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.w900,
                  fontSize: 12.5,
                ),
              ),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      await ref.read(organizationSessionProvider.notifier).lockOrLogout();
      if (context.mounted) {
        context.go('/welcome');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(organizationSessionProvider);
    final orgName = ArmSphereFormatters.formatOrganizationName(
      session.orgName,
      fallback: 'Sanctioning Organization',
    );
    final orgId = session.orgId ?? '';
    final jurisdiction = ArmSphereFormatters.formatCleanAddress([
      session.city,
      session.province,
    ]);

    final tokens = ArmSphereThemeTokens.of(context);
    return Scaffold(
      backgroundColor: tokens.canvas,
      // Single-owner keyboard resize: embedded TournamentOperatorDashboardScreen's
      // inner Scaffold owns resizeToAvoidBottomInset: true, preventing double-inset black voids.
      resizeToAvoidBottomInset: false,
      // Explicitly null: ZERO bottom navigation buttons on the Organization Deck
      bottomNavigationBar: null,
      body: Column(
        children: [
          // Streamlined Executive Header: ONLY rendered on the main list screen!
          // Hidden completely on all sub-screens (Card 1 setup, Hub, Brackets, Weigh-ins, etc.)
          if (!_isSubViewActive)
            _buildMinimalTopHeader(context, session, orgName, orgId, jurisdiction),

          // Autonomous 4-Stage Tournament Operator Workstation Body
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: !_isSubViewActive,
              child: TournamentOperatorDashboardScreen(
                organizationId: orgId,
                organizationName: orgName,
                embeddedInOrganizationDeck: true,
                onSubViewChanged: (isSub) {
                  if (_isSubViewActive != isSub) {
                    setState(() {
                      _isSubViewActive = isSub;
                    });
                  }
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMinimalTopHeader(
    BuildContext context,
    OrganizationSessionState session,
    String orgName,
    String orgId,
    String jurisdiction,
  ) {
    final tokens = ArmSphereThemeTokens.of(context);
    final topPadding = MediaQuery.paddingOf(context).top;

    Widget actionPill({
      required Key key,
      required IconData icon,
      required String label,
      required Color accent,
      required VoidCallback onTap,
      bool filled = false,
    }) {
      return Expanded(
        child: Semantics(
          button: true,
          label: label,
          child: FocusableActionDetector(
            shortcuts: const <ShortcutActivator, Intent>{
              SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
              SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
            },
            actions: <Type, Action<Intent>>{
              ActivateIntent: CallbackAction<ActivateIntent>(
                onInvoke: (_) {
                  onTap();
                  return null;
                },
              ),
            },
            child: TactilePressWrapper(
              onTap: onTap,
              child: Container(
            key: key,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
            decoration: BoxDecoration(
              color: filled
                  ? accent.withValues(alpha: 0.16)
                  : tokens.denseCardSurface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: accent.withValues(alpha: filled ? 0.58 : 0.40),
                width: 0.9,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 14, color: accent),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: filled ? accent : tokens.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        ),
        ),
      );
    }

    return Container(
      padding: EdgeInsets.fromLTRB(16, topPadding + 8, 16, 10),
      decoration: BoxDecoration(
        color: tokens.appBarSurface,
        border: Border(
          bottom: BorderSide(
            color: tokens.primaryAccent.withValues(alpha: 0.25),
            width: 1.0,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: tokens.isLight ? 0.10 : 0.40),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Row 1: Full untruncated Organization Name + Crest + Jurisdiction
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              OrganizationCrestAvatar(
                key: const ValueKey('org_deck_header_crest'),
                logoUrl: session.logoUrl,
                organizationName: orgName,
                abbreviation: session.abbreviation,
                size: 40,
                borderColor: tokens.primaryAccent.withValues(alpha: 0.8),
                borderWidth: 1.35,
                enableFullScreenViewer: true,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      orgName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 15.5,
                        height: 1.15,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.15,
                        color: tokens.textPure,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Icon(
                          Icons.verified_rounded,
                          size: 12.5,
                          color: tokens.primaryAccent,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            jurisdiction.isNotEmpty
                                ? jurisdiction
                                : (session.abbreviation?.isNotEmpty == true
                                    ? session.abbreviation!
                                    : 'Verified Organization'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: AppTheme.fontBody,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: tokens.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Row 2: Spaced Action Bar so header text never clips at 360dp
          Row(
            children: [
              actionPill(
                key: const ValueKey('org_deck_edit_profile_button'),
                icon: Icons.edit_outlined,
                label: 'Edit',
                accent: tokens.primaryAccent,
                onTap: () {
                  HapticFeedback.selectionClick();
                  context.push('/organization/edit');
                },
              ),
              const SizedBox(width: 7),
              actionPill(
                key: const ValueKey('org_deck_certifications_button'),
                icon: Icons.verified_user_rounded,
                label: 'Referees',
                accent: tokens.primaryAccent,
                onTap: () {
                  HapticFeedback.selectionClick();
                  context.push('/organization/certifications');
                },
              ),
              const SizedBox(width: 7),
              actionPill(
                key: const ValueKey('org_deck_lock_exit_button'),
                icon: Icons.lock_outline_rounded,
                label: 'Lock',
                accent: tokens.combatCrimson,
                onTap: () => _confirmExitWorkstation(context),
              ),
              const SizedBox(width: 7),
              const Flexible(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: SyncStatusPill(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
