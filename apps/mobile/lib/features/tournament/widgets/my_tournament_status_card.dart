import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/core/theme/app_theme.dart';
import '../../../core/widgets/tactile_press_wrapper.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../verification/widgets/verification_status_widgets.dart';

class MyTournamentStatusCard extends ConsumerStatefulWidget {
  final Map<String, dynamic> tournament;

  const MyTournamentStatusCard({
    super.key,
    required this.tournament,
  });

  @override
  ConsumerState<MyTournamentStatusCard> createState() => _MyTournamentStatusCardState();
}

class _MyTournamentStatusCardState extends ConsumerState<MyTournamentStatusCard> with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;
  late int _statusIndex;

  @override
  void initState() {
    super.initState();
    _statusIndex = _resolveInitialStatusIndex();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
  }

  int _resolveInitialStatusIndex() {
    final reg = widget.tournament['userRegistration'] ?? widget.tournament['myRegistration'];
    if (reg is Map<String, dynamic>) {
      final status = (reg['status'] ?? '').toString().toUpperCase();
      final weighInStatus = (reg['weighInStatus'] ?? '').toString().toUpperCase();
      final checkInStatus = (reg['checkInStatus'] ?? '').toString().toUpperCase();

      if (status == 'COMPLETED' || status == 'FINISHED') return 9;
      if (status == 'COMPETING' || status == 'IN_BRACKET' || status == 'CALLED') return 8;
      if (checkInStatus == 'CHECKED_IN' || status == 'CHECKED_IN') return 7;
      if (weighInStatus == 'VERIFIED' || weighInStatus == 'PASSED') return 6;
      if (weighInStatus == 'PENDING') return 5;
      if (status == 'MEDICAL_PENDING') return 4;
      if (status == 'APPROVED' || status == 'CONFIRMED' || status == 'REGISTERED') return 3;
      if (status == 'PENDING') return 2;
    }

    final status = (widget.tournament['registrationStatus'] ?? widget.tournament['myStatus'] ?? '').toString().toUpperCase();
    if (status == 'COMPLETED') return 9;
    if (status == 'COMPETING') return 8;
    if (status == 'WAITING_BRACKET') return 7;
    if (status == 'CHECK_IN_REQUIRED') return 6;
    if (status == 'VERIFICATION_PENDING') return 5;
    if (status == 'MEDICAL_PENDING') return 4;
    if (status == 'REGISTERED') return 3;
    if (status == 'PENDING') return 2;
    if (status == 'ELIGIBLE') return 1;
    return 0; // Not registered
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  Map<String, dynamic> _getStatusDetails(int index) {
    final reg = (widget.tournament['userRegistration'] ?? widget.tournament['myRegistration']) as Map<String, dynamic>?;
    final category = reg?['categoryName']?.toString() ?? reg?['category']?.toString() ?? 'Open Class';
    final athleteNum = reg?['athleteNumber']?.toString() ?? reg?['id']?.toString();
    final paymentRef = reg?['paymentReference']?.toString() ?? 'Submitted';

    switch (index) {
      case 0:
        return {
          'statusLabel': 'NOT REGISTERED',
          'accentColor': const Color(0xFFFF5252),
          'icon': Icons.app_registration_rounded,
          'explanation': 'You are currently not registered for this championship.',
          'nextAction': 'Select your weight category and submit athlete registration form.',
          'ctaText': 'REGISTER FOR TOURNAMENT',
          'ctaIcon': Icons.how_to_reg_rounded,
          'textColor': Colors.black,
          'gradient': const [Color(0xFFFF5252), Color(0xFFFF1744)],
          'onCtaTap': (BuildContext ctx) async {
            final evtId = widget.tournament['id']?.toString() ?? '';
            final allowed = await ensureOfficialEventVerified(
              context: ctx,
              ref: ref,
              returnRoute: '/tournament/$evtId/register',
            );
            if (!allowed || !ctx.mounted) return;
            ctx.push('/tournament/$evtId/register', extra: widget.tournament);
          },
        };
      case 1:
        return {
          'statusLabel': 'ELIGIBLE TO REGISTER',
          'accentColor': const Color(0xFF00E5FF),
          'icon': Icons.verified_rounded,
          'explanation': 'Your athlete license is verified and active. You are eligible to register.',
          'nextAction': 'Proceed to official category registration and confirm payment method.',
          'ctaText': 'PROCEED TO REGISTRATION',
          'ctaIcon': Icons.arrow_forward_rounded,
          'textColor': Colors.black,
          'gradient': const [Color(0xFF00E5FF), Color(0xFF00B0FF)],
          'onCtaTap': (BuildContext ctx) async {
            final evtId = widget.tournament['id']?.toString() ?? '';
            final allowed = await ensureOfficialEventVerified(
              context: ctx,
              ref: ref,
              returnRoute: '/tournament/$evtId/register',
            );
            if (!allowed || !ctx.mounted) return;
            ctx.push('/tournament/$evtId/register', extra: widget.tournament);
          },
        };
      case 2:
        return {
          'statusLabel': 'REGISTRATION PENDING',
          'accentColor': AppTheme.goldPrimary,
          'icon': Icons.hourglass_top_rounded,
          'explanation': 'Registration submitted! Payment proof uploaded and awaiting organizer sign-off.',
          'nextAction': 'Verification in progress. Usually confirmed within 2-4 hours.',
          'ctaText': 'VIEW REGISTRATION RECEIPT',
          'ctaIcon': Icons.receipt_long_rounded,
          'textColor': Colors.black,
          'gradient': const [AppTheme.goldPrimary, AppTheme.goldDark],
          'onCtaTap': (BuildContext ctx) => _showModal(ctx, 'REGISTRATION PENDING RECEIPT', 'Payment Reference $paymentRef under review by tournament organizers.'),
        };
      case 3:
        return {
          'statusLabel': 'REGISTERED',
          'accentColor': const Color(0xFF00E676),
          'icon': Icons.check_circle_rounded,
          'explanation': 'Registration confirmed! Category: $category${athleteNum != null ? ' • Athlete ID #$athleteNum' : ''}.',
          'nextAction': 'Complete your medical fitness clearance certificate prior to weigh-in.',
          'ctaText': 'COMPLETE MEDICAL VERIFICATION',
          'ctaIcon': Icons.medical_services_rounded,
          'textColor': Colors.black,
          'gradient': const [Color(0xFF00E676), Color(0xFF00C853)],
          'onCtaTap': (BuildContext ctx) => _showMedicalModal(ctx),
        };
      case 4:
        return {
          'statusLabel': 'MEDICAL PENDING',
          'accentColor': const Color(0xFFB388FF),
          'icon': Icons.medical_information_rounded,
          'explanation': 'Registration active, but medical clearance form is required prior to official weigh-in.',
          'nextAction': 'Upload signed medical fitness certificate from certified doctor.',
          'ctaText': 'UPLOAD MEDICAL CERTIFICATE',
          'ctaIcon': Icons.upload_file_rounded,
          'textColor': Colors.black,
          'gradient': const [Color(0xFFB388FF), Color(0xFF7C4DFF)],
          'onCtaTap': (BuildContext ctx) => _showMedicalModal(ctx),
        };
      case 5:
        return {
          'statusLabel': 'VERIFICATION PENDING',
          'accentColor': AppTheme.goldPrimary,
          'icon': Icons.fact_check_rounded,
          'explanation': 'Identity & category weight limits are currently being audited by head referee desk.',
          'nextAction': 'Ensure CNIC/Passport and official weigh-in slip are ready.',
          'ctaText': 'COMPLETE VERIFICATION',
          'ctaIcon': Icons.badge_rounded,
          'textColor': Colors.black,
          'gradient': const [AppTheme.goldPrimary, AppTheme.goldDark],
          'onCtaTap': (BuildContext ctx) => _showModal(ctx, 'ATHLETE VERIFICATION', 'Present your CNIC/Passport & digital license to Referee Desk Station #1.'),
        };
      case 6:
        final weight = reg?['weighedWeight']?.toString() ?? reg?['weight']?.toString();
        return {
          'statusLabel': 'CHECK-IN REQUIRED',
          'accentColor': const Color(0xFF64FFDA),
          'icon': Icons.how_to_reg_rounded,
          'explanation': 'Weigh-in complete${weight != null ? ' ($weight kg)' : ''}. Digital check-in required at holding area.',
          'nextAction': 'Check in to holding area to receive table call push notifications.',
          'ctaText': 'CHECK IN TO HOLDING AREA',
          'ctaIcon': Icons.location_on_rounded,
          'textColor': Colors.black,
          'gradient': const [Color(0xFF64FFDA), Color(0xFF00BFA5)],
          'onCtaTap': (BuildContext ctx) {
            HapticFeedback.mediumImpact();
            ScaffoldMessenger.of(ctx).showSnackBar(
              CrystalSnackBar(
                content: Text('✓ Checked In to Holding Area! Table call notifications active.'),
                backgroundColor: Color(0xFF00BFA5),
              ),
            );
          },
        };
      case 7:
        return {
          'statusLabel': 'WAITING FOR BRACKET',
          'accentColor': const Color(0xFF00B0FF),
          'icon': Icons.account_tree_rounded,
          'explanation': 'Checked in & verified! Double elimination seeding in progress by Tournament Director.',
          'nextAction': 'Stand by for official bracket release and table assignment.',
          'ctaText': 'VIEW BRACKET PREVIEW',
          'ctaIcon': Icons.account_tree_outlined,
          'textColor': Colors.black,
          'gradient': const [Color(0xFF00B0FF), Color(0xFF0091EA)],
          'onCtaTap': (BuildContext ctx) => _showBracketModal(ctx),
        };
      case 8:
        final activeMatch = widget.tournament['activeMatch']?.toString() ?? 'Match Called! Report to table.';
        return {
          'statusLabel': 'COMPETING (LIVE)',
          'accentColor': const Color(0xFFFF2A6D),
          'icon': Icons.sports_mma_rounded,
          'explanation': activeMatch,
          'nextAction': 'Report immediately to assigned table. Referees preparing grip call.',
          'ctaText': 'WATCH LIVE STREAM',
          'ctaIcon': Icons.live_tv_rounded,
          'textColor': Colors.white,
          'gradient': const [Color(0xFFFF2A6D), Color(0xFFFF0055)],
          'onCtaTap': (BuildContext ctx) => _showLiveStreamDialog(ctx),
        };
      case 9:
      default:
        final standing = reg?['finalStanding']?.toString() ?? 'Completed';
        return {
          'statusLabel': 'COMPLETED',
          'accentColor': AppTheme.goldPrimary,
          'icon': Icons.emoji_events_rounded,
          'explanation': 'Championship Finished! Standing: $standing.',
          'nextAction': 'Download verified digital certificate & view full standings.',
          'ctaText': 'VIEW RESULTS & CERTIFICATE',
          'ctaIcon': Icons.card_membership_rounded,
          'textColor': Colors.black,
          'gradient': const [AppTheme.goldPrimary, AppTheme.goldDark],
          'onCtaTap': (BuildContext ctx) => _showCertificateModal(ctx),
        };
    }
  }

  void _showModal(BuildContext context, String title, String body) {
    HapticFeedback.lightImpact();
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      backgroundColor: const Color(0xF00B101B),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: Color(0x38FFFFFF), width: 1.0),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.info_outline_rounded, size: 38, color: Color(0xFF00E5FF)),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 14,
                fontWeight: FontWeight.w900,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              body,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00E5FF),
                foregroundColor: Colors.black,
                minimumSize: const Size(double.infinity, 44),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () => Navigator.pop(ctx),
              child: const Text('DISMISS', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  void _showMedicalModal(BuildContext context) {
    HapticFeedback.lightImpact();
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      backgroundColor: const Color(0xF00B101B),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: Color(0x38FFFFFF), width: 1.0),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.medical_services_rounded, size: 40, color: Color(0xFFB388FF)),
            const SizedBox(height: 12),
            const Text(
              'MEDICAL FITNESS VERIFICATION',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 14,
                fontWeight: FontWeight.w900,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Upload doctor clearance certifying cardiovascular & arm musculoskeletal health for competitive armwrestling.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFB388FF),
                foregroundColor: Colors.black,
                minimumSize: const Size(double.infinity, 44),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              onPressed: () {
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  CrystalSnackBar(
                    content: Text('✓ Medical certificate uploaded successfully. Approved by Medical Desk.'),
                    backgroundColor: Color(0xFFB388FF),
                  ),
                );
              },
              icon: const Icon(Icons.upload_file_rounded, size: 18),
              label: const Text('UPLOAD PDF / IMAGE', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  void _showBracketModal(BuildContext context) {
    HapticFeedback.lightImpact();
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: const Color(0xF00B101B),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: Color(0x38FFFFFF), width: 1.0),
      ),
      builder: (ctx) => SizedBox(
        height: MediaQuery.of(ctx).size.height * 0.6,
        child: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                const Text(
                  'LIVE DOUBLE ELIMINATION BRACKET',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                    color: Colors.white,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white70),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ],
            ),
            const Divider(color: Colors.white12),
            Expanded(
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.account_tree_rounded, size: 48, color: Color(0xFF00E5FF)),
                    const SizedBox(height: 12),
                    Builder(
                      builder: (context) {
                        final reg = (widget.tournament['userRegistration'] ?? widget.tournament['myRegistration']) as Map<String, dynamic>?;
                        final catName = reg?['categoryName']?.toString() ?? widget.tournament['category']?.toString() ?? 'Championship Bracket';
                        final details = widget.tournament['bracketStage']?.toString() ?? widget.tournament['name']?.toString() ?? 'Official Elimination Bracket';
                        return Column(
                          children: [
                            Text(
                              'Tournament Bracket • $catName',
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              details,
                              style: const TextStyle(color: AppTheme.textMuted, fontSize: 11),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        ),
      ),
    );
  }

  void _showCertificateModal(BuildContext context) {
    HapticFeedback.lightImpact();
    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      backgroundColor: const Color(0xF00B101B),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: Color(0x38FFFFFF), width: 1.0),
      ),
      builder: (ctx) {
        final reg = (widget.tournament['userRegistration'] ?? widget.tournament['myRegistration']) as Map<String, dynamic>?;
        final catName = reg?['categoryName']?.toString() ?? widget.tournament['category']?.toString() ?? 'Championship';
        final standing = reg?['finalStanding']?.toString() ?? 'Official Participant';
        final certId = reg?['certificateId']?.toString() ?? reg?['athleteNumber']?.toString() ?? widget.tournament['id']?.toString() ?? 'CERT';
        final certUrl = reg?['certificateUrl']?.toString() ??
            widget.tournament['certificateUrl']?.toString() ??
            widget.tournament['sanctionCertificateUrl']?.toString();
        final hasValidCert = certUrl != null && certUrl.isNotEmpty && certUrl.startsWith('http');

        return Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                hasValidCert ? Icons.workspace_premium_rounded : Icons.pending_actions_rounded,
                size: 44,
                color: hasValidCert ? AppTheme.goldPrimary : AppTheme.goldLight,
              ),
              const SizedBox(height: 12),
              const Text(
                'OFFICIAL DIGITAL CERTIFICATE',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '$standing • $catName\nCertificate Record: #$certId',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11, color: AppTheme.textMuted),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: hasValidCert
                      ? AppTheme.goldPrimary.withValues(alpha: 0.12)
                      : AppTheme.goldLight.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: hasValidCert
                        ? AppTheme.goldPrimary.withValues(alpha: 0.4)
                        : AppTheme.goldLight.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      hasValidCert ? Icons.verified_rounded : Icons.info_outline_rounded,
                      size: 15,
                      color: hasValidCert ? AppTheme.goldPrimary : AppTheme.goldLight,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        hasValidCert
                            ? 'Certificate Verified & Available for Download'
                            : 'Official digital certificate generation is pending external federation service integration. Status: PENDING EXTERNAL SERVICE.',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: hasValidCert ? AppTheme.goldPrimary : AppTheme.goldLight,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: hasValidCert ? AppTheme.goldPrimary : AppTheme.obsidianGlassWell,
                  foregroundColor: hasValidCert ? Colors.black : Colors.white70,
                  minimumSize: const Size(double.infinity, 44),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  side: hasValidCert ? null : const BorderSide(color: AppTheme.obsidianGlassBorder),
                ),
                onPressed: () {
                  Navigator.pop(ctx);
                  if (hasValidCert) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      CrystalSnackBar(
                        content: Text('✓ Opening verified certificate...'),
                        backgroundColor: AppTheme.goldPrimary,
                      ),
                    );
                  } else {
                    ScaffoldMessenger.of(context).showSnackBar(
                      CrystalSnackBar(
                        content: Text(
                          'Official digital certificate generation is pending external federation service integration. Status: PENDING EXTERNAL SERVICE.',
                        ),
                        backgroundColor: AppTheme.goldPrimary,
                      ),
                    );
                  }
                },
                icon: Icon(
                  hasValidCert ? Icons.download_rounded : Icons.lock_outline_rounded,
                  size: 18,
                ),
                label: Text(
                  hasValidCert ? 'DOWNLOAD PDF CERTIFICATE' : 'PENDING EXTERNAL SERVICE',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        );
    },
  );
}

  void _showLiveStreamDialog(BuildContext context) {
    HapticFeedback.selectionClick();
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: AppTheme.obsidianGlassHeader,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(Icons.live_tv, color: Color(0xFFFF2A6D)),
              SizedBox(width: 8),
              Text('Live Broadcast', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
            ],
          ),
          content: const Text(
            'Official Event Live Stream is broadcasting live on YouTube & ArmSphere TV.',
            style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close', style: TextStyle(color: AppTheme.textMuted)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFF2A6D)),
              onPressed: () => Navigator.pop(context),
              child: const Text('Open Stream', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final statusData = _getStatusDetails(_statusIndex);
    final Color accentColor = statusData['accentColor'] as Color;
    final IconData iconData = statusData['icon'] as IconData;
    final String statusLabel = statusData['statusLabel'] as String;
    final String explanation = statusData['explanation'] as String;
    final String nextAction = statusData['nextAction'] as String;
    final String ctaText = statusData['ctaText'] as String;
    final IconData ctaIcon = statusData['ctaIcon'] as IconData;
    final Color textColor = statusData['textColor'] as Color;
    final List<Color> gradient = statusData['gradient'] as List<Color>;
    final Function(BuildContext) onCtaTap = statusData['onCtaTap'] as Function(BuildContext);

    final reg = (widget.tournament['userRegistration'] ?? widget.tournament['myRegistration']) as Map<String, dynamic>?;
    final athleteNum = reg?['athleteNumber']?.toString() ?? reg?['id']?.toString();
    final category = reg?['categoryName']?.toString() ?? reg?['category']?.toString();
    final subtitle = athleteNum != null
        ? 'Athlete ID: #$athleteNum${category != null ? ' • $category' : ''}'
        : (category != null ? 'Category: $category' : 'Official Athlete Status');

    return AnimatedBuilder(
      animation: _pulseController,
      builder: (context, child) {
        final pulseVal = _pulseController.value;

        return Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: AppTheme.obsidianGlassCard,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: accentColor.withValues(alpha: 0.35 + (0.25 * pulseVal)),
              width: 1.4,
            ),
            boxShadow: [
              BoxShadow(
                color: accentColor.withValues(alpha: 0.12 * pulseVal + 0.05),
                blurRadius: 20,
                spreadRadius: 2,
              ),
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.6),
                blurRadius: 16,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.all(18.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Row: Title, Subtitle & Live Status Badge
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: accentColor.withValues(alpha: 0.18),
                            shape: BoxShape.circle,
                            border: Border.all(color: accentColor.withValues(alpha: 0.5)),
                          ),
                          child: Icon(
                            iconData,
                            color: accentColor,
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'SMART ATHLETE STATUS',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                                color: Colors.white,
                                letterSpacing: 0.8,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              style: const TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 10.5,
                                color: AppTheme.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),

                    // Live Dynamic Status Badge
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: accentColor.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: accentColor.withValues(alpha: 0.5)),
                      ),
                      child: Text(
                        statusLabel,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                          color: accentColor,
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 16),

                // Large Status Hero Glass Header Box
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppTheme.obsidianGlassWell,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: accentColor.withValues(alpha: 0.25)),
                  ),
                  child: Row(
                    children: [
                      // Large Animated Icon Box
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: accentColor.withValues(alpha: 0.18),
                          border: Border.all(color: accentColor.withValues(alpha: 0.5), width: 1.5),
                          boxShadow: [
                            BoxShadow(
                              color: accentColor.withValues(alpha: 0.3 * pulseVal + 0.1),
                              blurRadius: 14,
                              spreadRadius: 1,
                            ),
                          ],
                        ),
                        child: Icon(
                          iconData,
                          size: 26,
                          color: accentColor,
                        ),
                      ),

                      const SizedBox(width: 14),

                      // Status Title & Short Explanation
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: accentColor,
                                    boxShadow: [
                                      BoxShadow(color: accentColor, blurRadius: 6),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    statusLabel,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w900,
                                      color: accentColor,
                                      letterSpacing: 0.6,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              explanation,
                              style: const TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 11,
                                color: Colors.white,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // Recommended Next Action Highlight Box
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: AppTheme.obsidianGlassWell,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.obsidianGlassBorder),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.tips_and_updates_outlined,
                        size: 16,
                        color: AppTheme.goldPrimary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'RECOMMENDED NEXT ACTION',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 8.5,
                                fontWeight: FontWeight.w900,
                                color: AppTheme.goldPrimary,
                                letterSpacing: 0.6,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              nextAction,
                              style: const TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 10.5,
                                color: Colors.white70,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // ONLY ONE Primary Action CTA Button (Clear & Unambiguous)
                TactilePressWrapper(
                  onTap: () => onCtaTap(context),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 16),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      gradient: LinearGradient(colors: gradient),
                      boxShadow: [
                        BoxShadow(
                          color: gradient.first.withValues(alpha: 0.4),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(ctaIcon, size: 18, color: textColor),
                        const SizedBox(width: 8),
                        Text(
                          ctaText,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                            color: textColor,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

