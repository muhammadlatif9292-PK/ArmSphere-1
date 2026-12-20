import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/dependency_providers.dart';
import '../../../core/providers/organization_session_provider.dart';
import '../../../core/providers/tournament_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/display_formatters.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/organization_crest_avatar.dart';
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
    extends ConsumerState<OrganizationDeckScreen> {
  bool _isSubViewActive = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(organizationSessionProvider.notifier).refreshSessionFromServer();
      }
    });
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

    return Container(
      padding: EdgeInsets.fromLTRB(16, topPadding + 2, 12, 6),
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
      child: Row(
        children: [
          // Compact Organization Crest Emblem (34x34)
          OrganizationCrestAvatar(
            key: const ValueKey('org_deck_header_crest'),
            logoUrl: session.logoUrl,
            organizationName: orgName,
            abbreviation: session.abbreviation,
            size: 34,
            borderColor: tokens.primaryAccent.withValues(alpha: 0.75),
            borderWidth: 1.25,
          ),
          const SizedBox(width: 10),

          // Organization Name & Status subtitle
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  orgName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 13.5,
                    height: 1.15,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.2,
                    color: tokens.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    Icon(
                      Icons.verified_rounded,
                      size: 11,
                      color: tokens.primaryAccent,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        jurisdiction.isNotEmpty
                            ? '$jurisdiction • Sanctioning Org'
                            : (session.abbreviation?.isNotEmpty == true
                                ? '${session.abbreviation} • Verified Org'
                                : 'Verified Sanctioning Org'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTheme.fontBody,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: tokens.textSecondary.withValues(alpha: 0.9),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),

          // Edit Organization Profile Entry (Logo, Short Code, Bio, Contact)
          IconButton(
            key: const ValueKey('org_deck_edit_profile_button'),
            tooltip: 'Edit Profile',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            style: IconButton.styleFrom(
              backgroundColor: tokens.denseCardSurface,
              side: BorderSide(
                color: tokens.primaryAccent.withValues(alpha: 0.45),
                width: 0.9,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () {
              HapticFeedback.selectionClick();
              context.push('/organization/edit');
            },
            icon: Icon(
              Icons.edit_outlined,
              color: tokens.primaryAccent,
              size: 16,
            ),
          ),
          const SizedBox(width: 5),

          // First-Class Organization Referee Certifications Entry
          IconButton(
            key: const ValueKey('org_deck_certifications_button'),
            tooltip: 'Referee Certifications',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            style: IconButton.styleFrom(
              backgroundColor: tokens.primaryAccent.withValues(alpha: 0.14),
              side: BorderSide(
                color: tokens.primaryAccent.withValues(alpha: 0.55),
                width: 0.9,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () {
              HapticFeedback.selectionClick();
              context.push('/organization/certifications');
            },
            icon: Icon(
              Icons.verified_user_rounded,
              color: tokens.primaryAccent,
              size: 17,
            ),
          ),
          const SizedBox(width: 6),

          // Compact Sync / Refresh Action
          IconButton(
            key: const ValueKey('org_deck_refresh_button'),
            tooltip: 'Sync & Refresh Events',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            style: IconButton.styleFrom(
              backgroundColor: tokens.denseCardSurface,
              side: BorderSide(
                color: tokens.semanticEmerald.withValues(alpha: 0.4),
                width: 0.9,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () {
              HapticFeedback.selectionClick();
              try {
                ref.read(offlineSyncManagerProvider).syncQueue();
              } catch (_) {}
              ref.read(organizationSessionProvider.notifier).refreshSessionFromServer();
              ref.invalidate(organizationsProvider);
              ref.invalidate(allOrganizationsProvider);
              if (orgId.isNotEmpty) {
                ref.invalidate(organizationDetailProvider(orgId));
              }
              ref.invalidate(tournamentProvider);
              CrystalToast.info(
                context,
                'Synced federation tournament desk.',
              );
            },
            icon: Icon(
              Icons.sync_rounded,
              color: tokens.semanticEmerald,
              size: 17,
            ),
          ),
          const SizedBox(width: 6),

          // Compact Lock / Exit Action
          IconButton(
            key: const ValueKey('org_deck_lock_exit_button'),
            tooltip: 'Lock & Exit Workstation',
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
            style: IconButton.styleFrom(
              backgroundColor: tokens.combatCrimson.withValues(alpha: 0.13),
              side: BorderSide(
                color: tokens.combatCrimson.withValues(alpha: 0.5),
                width: 0.9,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () => _confirmExitWorkstation(context),
            icon: Icon(
              Icons.lock_outline_rounded,
              color: tokens.combatCrimson,
              size: 16,
            ),
          ),
        ],
      ),
    );
  }
}
