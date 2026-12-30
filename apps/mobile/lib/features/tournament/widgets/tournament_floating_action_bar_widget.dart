import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/core/theme/app_theme.dart';
import '../../../core/providers/athlete_provider.dart';
import '../../../core/providers/dependency_providers.dart';
import '../../../core/providers/tournament_provider.dart';
import '../../../core/widgets/tactile_press_wrapper.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../auth/providers/auth_provider.dart';
import '../services/tournament_offline_store.dart';
import '../../verification/widgets/verification_status_widgets.dart';

class TournamentFloatingActionBarWidget extends ConsumerWidget {
  final Map<String, dynamic> tournament;

  const TournamentFloatingActionBarWidget({
    super.key,
    required this.tournament,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = (tournament['status'] ?? 'UPCOMING').toString().toUpperCase();
    final auth = ref.watch(authProvider);
    final hive = ref.watch(hiveStorageProvider);
    final athleteProf = ref.watch(athleteProfileProvider).valueOrNull;
    final myRegs = ref.watch(myRegistrationsProvider).valueOrNull;
    final activeReg =
        TournamentOfflineStore.findAthleteRegistrationForTournament(
      tournament: tournament,
      tournamentIdOverride: tournament['id']?.toString(),
      userProfile: auth.userProfile,
      athleteProfile: athleteProf,
      myRegistrations: myRegs,
      hive: hive,
    );
    final bool isRegistered = activeReg != null;

    // Primary action selection logic (ONE primary action at all times)
    String buttonText = 'REGISTER FOR TOURNAMENT';
    IconData buttonIcon = Icons.how_to_reg_rounded;
    Color gradientStart = AppTheme.goldPrimary;
    Color gradientEnd = AppTheme.goldDark;
    Color textColor = Colors.black;

    if (status == 'COMPLETED' || status == 'FINISHED') {
      buttonText = 'VIEW CHAMPIONSHIP RESULTS';
      buttonIcon = Icons.emoji_events_rounded;
      gradientStart = AppTheme.goldPrimary;
      gradientEnd = AppTheme.goldDark;
      textColor = Colors.black;
    } else if (status == 'LIVE') {
      buttonText = 'WATCH LIVE BROADCAST';
      buttonIcon = Icons.live_tv_rounded;
      gradientStart = const Color(0xFFFF2A6D);
      gradientEnd = const Color(0xFFFF5252);
      textColor = Colors.white;
    } else if (status == 'IN_PROGRESS' || status == 'ONGOING') {
      buttonText = 'VIEW LIVE BRACKET';
      buttonIcon = Icons.account_tree_rounded;
      gradientStart = const Color(0xFF00E5FF);
      gradientEnd = const Color(0xFF00B0FF);
      textColor = Colors.black;
    } else if (isRegistered) {
      buttonText = 'MY REGISTRATION & PASS';
      buttonIcon = Icons.verified_user_rounded;
      gradientStart = const Color(0xFF00E676);
      gradientEnd = const Color(0xFF00C853);
      textColor = Colors.black;
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
      decoration: BoxDecoration(
        color: AppTheme.obsidianGlassHeader,
        border: Border(
          top: BorderSide(
            color: AppTheme.goldPrimary.withValues(alpha: 0.3),
            width: 1.2,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.8),
            blurRadius: 20,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: TactilePressWrapper(
          onTap: () async {
            HapticFeedback.heavyImpact();
            if (status == 'COMPLETED' || status == 'FINISHED') {
              ScaffoldMessenger.of(context).showSnackBar(
                CrystalSnackBar(content: Text('✓ Opening Official Championship Results Modal...'), backgroundColor: AppTheme.goldPrimary),
              );
            } else if (status == 'LIVE') {
              ScaffoldMessenger.of(context).showSnackBar(
                CrystalSnackBar(content: Text('✓ Tuning into ArmSphere TV HD Live Stream...'), backgroundColor: Color(0xFFFF2A6D)),
              );
            } else if (status == 'IN_PROGRESS' || status == 'ONGOING') {
              ScaffoldMessenger.of(context).showSnackBar(
                CrystalSnackBar(content: Text('✓ Launching Interactive Bracket Tree...'), backgroundColor: Color(0xFF00E5FF)),
              );
            } else if (isRegistered) {
              ScaffoldMessenger.of(context).showSnackBar(
                CrystalSnackBar(content: Text('✓ Opening Digital Weigh-In Pass & QR Code...'), backgroundColor: Color(0xFF00E676)),
              );
            } else {
              final evtId = tournament['id']?.toString() ?? '';
              final allowed = await ensureOfficialEventVerified(
                context: context,
                ref: ref,
                returnRoute: '/tournament/$evtId/register',
              );
              if (!allowed || !context.mounted) return;
              context.push('/tournament/$evtId/register', extra: tournament);
            }
          },
          child: Container(
            height: 52,
            width: double.infinity,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(
                colors: [gradientStart, gradientEnd],
              ),
              boxShadow: [
                BoxShadow(
                  color: gradientStart.withValues(alpha: 0.4),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(buttonIcon, size: 20, color: textColor),
                const SizedBox(width: 10),
                Text(
                  buttonText,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                    color: textColor,
                    letterSpacing: 0.8,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


// ============================================================================
// PART 17 — LOADING (Premium Glass Skeleton UI with Animated Shimmer)
// ============================================================================

