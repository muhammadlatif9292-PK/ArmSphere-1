import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/state_providers.dart';
import '../../../core/providers/social_provider.dart';
import '../../../core/providers/admin_provider.dart';
import '../../../core/providers/tournament_provider.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/motion/armsphere_interaction_primitives.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_slash_painter.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/count_up_text.dart';
import '../../../core/audio/sound_service.dart';
import '../../../core/widgets/celebration_overlay.dart';
import '../../auth/providers/auth_provider.dart';
import '../widgets/foul_sheet_modal.dart';
import 'referee_screens.dart';
import '../../../core/security/high_stakes_action_guard.dart';
import '../../../core/widgets/crystal_toast.dart';

// ==========================================
// SCREEN 13: OFFICIAL SCOREPAD & MATCH CERTIFICATION (CONCEPT 2)
// ==========================================

enum MatchOperationalState {
  ready,
  running,
  paused,
  restart,
  officialReview,
  completed,
  certificationRequired,
  certified,
}

class OfficialScorepadScreen extends ConsumerStatefulWidget {
  final Map<String, dynamic>? match;
  const OfficialScorepadScreen({super.key, this.match});

  @override
  ConsumerState<OfficialScorepadScreen> createState() =>
      _OfficialScorepadScreenState();
}

class _OfficialScorepadScreenState
    extends ConsumerState<OfficialScorepadScreen> {
  // Operational Match State
  MatchOperationalState _matchState = MatchOperationalState.ready;
  bool _isAthletesVerified = true;
  bool _isOffline = false;
  bool _isTimerRunning = false;
  int _matchTimerSeconds = 0;
  bool _isSubmitting = false;
  bool _isCertified = false;
  bool _hasConcurrentConflict = false;
  String _certificationTimestamp = '';
  String _signatureHash = '';

  // Best of format configuration (1, 3, 5, or 7)
  int _maxRounds = 5; // Default Best of 5
  int _targetWins = 3; // First to 3

  // Score & Round tracking
  // round index -> winner ('A', 'B', or null if undecided)
  final Map<int, String?> _roundWinners = {
    1: null,
    2: null,
    3: null,
    4: null,
    5: null,
    6: null,
    7: null,
  };

  // Fouls list
  final List<Map<String, dynamic>> _fouls = [];

  // Restarts list
  final List<Map<String, dynamic>> _restarts = [];

  // Match Timeline
  final List<Map<String, dynamic>> _timelineEvents = [];

  // Evidence attachments
  final List<Map<String, dynamic>> _evidenceFiles = [];

  // Amendment request state
  bool _hasPendingAmendment = false;
  bool _amendmentRequested = false;
  String _amendmentReason = '';

  @override
  void initState() {
    super.initState();
    _loadMatchData();
  }

  void _loadMatchData() {
    if (widget.match != null) {
      final m = widget.match!;
      final formatStr = (m['format'] ?? m['matchFormat'] ?? 'Best of 5').toString();
      if (formatStr.contains('1')) {
        _maxRounds = 1;
      } else if (formatStr.contains('3')) {
        _maxRounds = 3;
      } else if (formatStr.contains('7')) {
        _maxRounds = 7;
      } else {
        _maxRounds = 5;
      }
      _targetWins = (_maxRounds ~/ 2) + 1;

      if (m['roundWinners'] is Map) {
        final rw = m['roundWinners'] as Map;
        rw.forEach((key, val) {
          final roundNum = int.tryParse(key.toString());
          if (roundNum != null && roundNum >= 1 && roundNum <= 7) {
            _roundWinners[roundNum] = val?.toString();
          }
        });
      }
      _pruneRoundsAfterDecision();
      if (m['fouls'] is List) {
        _fouls.addAll((m['fouls'] as List).map((f) => Map<String, dynamic>.from(f as Map)));
      }
      if (m['restarts'] is List) {
        _restarts.addAll((m['restarts'] as List).map((r) => Map<String, dynamic>.from(r as Map)));
      }
    }
    if (_timelineEvents.isEmpty) {
      final nowStr = DateTime.now().toIso8601String();
      final timeStr = nowStr.length >= 19 ? nowStr.substring(11, 19) : '00:00:00';
      _timelineEvents.add({'time': timeStr, 'event': 'Bout Initialized on Table'});
    }
  }

  /// Returns the round number (1.._maxRounds) where either athlete first reached [_targetWins],
  /// or null if the match has not yet been decided.
  int? get _decidingRound {
    int winsA = 0;
    int winsB = 0;
    for (int r = 1; r <= _maxRounds; r++) {
      final w = _roundWinners[r];
      if (w == 'A') winsA++;
      if (w == 'B') winsB++;
      if (winsA >= _targetWins || winsB >= _targetWins) {
        return r;
      }
    }
    return null;
  }

  void _pruneRoundsAfterDecision() {
    final decidedAt = _decidingRound;
    for (int r = 1; r <= 7; r++) {
      if (r > _maxRounds || (decidedAt != null && r > decidedAt)) {
        _roundWinners[r] = null;
      }
    }
  }

  // Calculated Scores (strictly bounded by _maxRounds and _decidingRound)
  int get _scoreA {
    final limit = _decidingRound ?? _maxRounds;
    int count = 0;
    for (int r = 1; r <= limit; r++) {
      if (_roundWinners[r] == 'A') count++;
    }
    return count;
  }

  int get _scoreB {
    final limit = _decidingRound ?? _maxRounds;
    int count = 0;
    for (int r = 1; r <= limit; r++) {
      if (_roundWinners[r] == 'B') count++;
    }
    return count;
  }

  String? get _calculatedWinner {
    if (_scoreA >= _targetWins) return 'Athlete A';
    if (_scoreB >= _targetWins) return 'Athlete B';
    return null;
  }

  bool get _isMatchComplete {
    return _scoreA >= _targetWins || _scoreB >= _targetWins;
  }

  List<String> get _validationErrors {
    final List<String> errors = [];
    if (!_isAthletesVerified) {
      errors.add('Athletes identity verification is incomplete');
    }
    if (!_isMatchComplete) {
      errors.add('Match score incomplete (First to $_targetWins wins required)');
    }
    if (_hasConcurrentConflict) {
      errors.add('Concurrent match record modification detected');
    }
    return errors;
  }

  bool get _canCertify => _validationErrors.isEmpty;

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final user = ref.watch(authProvider).userProfile ?? {};
    final match = widget.match ?? {};

    final athleteAName = match['athleteAName'] ??
        (match['athleteA'] is Map ? match['athleteA']['name'] : match['athleteA']?.toString()) ??
        'Athlete A';
    final athleteBName = match['athleteBName'] ??
        (match['athleteB'] is Map ? match['athleteB']['name'] : match['athleteB']?.toString()) ??
        'Athlete B';

    return WillPopScope(
      onWillPop: _handleWillPop,
      child: MythicBackdropScaffold(
        visualSlot: ArmSphereVisualSlot.refereeTable,
        backdropMode: MythicBackdropMode.ambient,
        safeAreaBottom: true,
        appBar: MythicAppBar(
          title: 'OFFICIAL SCOREPAD',
          subtitle: 'ArmSphere Official Certification Surface',
          leading: CrystalBackButton(
            onPressed: () async {
              if (await _handleWillPop()) {
                if (!mounted) return;
                final router = GoRouter.maybeOf(context);
                if (router != null && router.canPop()) {
                  router.pop();
                } else {
                  Navigator.maybeOf(context)?.maybePop();
                }
              }
            },
          ),
          actions: [
            IconButton(
              icon: Icon(
                _isOffline ? Icons.wifi_off : Icons.wifi,
                color: _isOffline ? tokens.semanticAmber : tokens.semanticEmerald,
                size: 20,
              ),
              tooltip: _isOffline ? 'Offline Mode' : 'Online Sync',
              onPressed: () {
                HapticFeedback.lightImpact();
                setState(() => _isOffline = !_isOffline);
                ScaffoldMessenger.of(context).showSnackBar(
                  CrystalSnackBar(
                    content: Text(_isOffline
                        ? 'Switched to Encrypted Local Draft Mode'
                        : 'Switched to Authoritative Live Federation Sync'),
                    backgroundColor: _isOffline
                        ? tokens.semanticAmber
                        : tokens.semanticEmerald,
                    duration: const Duration(seconds: 2),
                  ),
                );
              },
            ),
            IconButton(
              icon: Icon(Icons.sync_problem,
                  color: tokens.textMuted, size: 20),
              tooltip: 'Simulate Conflict',
              onPressed: () {
                HapticFeedback.selectionClick();
                setState(
                    () => _hasConcurrentConflict = !_hasConcurrentConflict);
              },
            ),
            CrystalHomeButton(
              onPressed: () async {
                if (await _handleWillPop()) {
                  if (!mounted) return;
                  final router = GoRouter.maybeOf(context);
                  if (router != null) {
                    router.go('/home');
                  } else {
                    Navigator.maybeOf(context)?.popUntil((route) => route.isFirst);
                  }
                }
              },
            ),
          ],
        ),
        body: Column(
          children: [
            // OFFLINE & CONCURRENT CONFLICT WARNING STRIPS
            _buildOperationalStatusBanner(),

            Expanded(
              child: CrystalVaporDissolve(
                bottomMargin: 8.0,
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(
                      16.0, 12.0, 16.0, 48.0),
                    child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // PART 1 — OFFICIAL MATCH CONTEXT HEADER
                      _buildMatchContextHeader(match),

                      const SizedBox(height: 14),

                      // PART 2 — ATHLETE VERIFICATION STRIP
                      _buildAthleteVerificationStrip(
                          athleteAName, athleteBName),

                      const SizedBox(height: 14),

                      // PART 3 — MATCH STATE CONTROL
                      _buildMatchStateControl(),

                      const SizedBox(height: 16),

                      // PART 4 — ROUND SCOREPAD (MAIN INTERACTION)
                      _buildRoundScorepad(athleteAName, athleteBName),

                      const SizedBox(height: 16),

                      // PART 5 — FOUL RECORDING
                      _buildFoulRecordingSection(athleteAName, athleteBName),

                      const SizedBox(height: 16),

                      // PART 6 — RESTART RECORDING
                      _buildRestartRecordingSection(),

                      const SizedBox(height: 16),

                      // PART 8 — AUTHORITATIVE MATCH TIMER
                      _buildMatchTimerSection(),

                      const SizedBox(height: 16),

                      // PART 7 — ROUND TIMELINE
                      _buildMatchTimelineSection(),

                      const SizedBox(height: 16),

                      // PART 9 — FINAL RESULT CALCULATION
                      _buildFinalResultCard(athleteAName, athleteBName),

                      const SizedBox(height: 16),

                      // PART 12 — EVIDENCE ATTACHMENT
                      _buildEvidenceSection(),

                      const SizedBox(height: 16),

                      // PART 10 & 11 — RESULT VALIDATION & REVIEW STATE
                      _buildValidationAndReviewPanel(),

                      const SizedBox(height: 16),

                      // PART 13 — REFEREE CONFIRMATION / SIGNATURE IDENTITY
                      _buildRefereeIdentityCard(user),

                      const SizedBox(height: 16),

                      // PART 18 — AMENDMENT WORKFLOW (IF CERTIFIED)
                      if (_isCertified) _buildAmendmentSection(),

                      const SizedBox(height: 20),
                    ],
                  ),
                ),
              ),
            ),

            // PART 15 — PRIMARY CERTIFICATION ACTION BAR
            _buildCertificationBottomBar(athleteAName, athleteBName),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // OPERATIONAL STATUS BANNER (OFFLINE / CONFLICT)
  // ==========================================
  Widget _buildOperationalStatusBanner() {
    if (!_isOffline && !_hasConcurrentConflict) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: const BoxDecoration(
          color: Colors.transparent,
          border: Border(
            bottom: BorderSide(color: Color(0x38FFFFFF), width: 1),
          ),
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(Icons.circle, color: AppTheme.success, size: 8),
                SizedBox(width: 8),
                Text(
                  'ONLINE • AUTHORITATIVE FEDERATION SYNC',
                  style: TextStyle(
                    color: AppTheme.success,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.6,
                  ),
                ),
              ],
            ),
            Text(
              'ArmSphere Engine v1.0',
              style: TextStyle(color: AppTheme.textMuted, fontSize: 10),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        if (_isOffline)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: const BoxDecoration(
              color: Colors.transparent,
              border: Border(bottom: BorderSide(color: Color(0x73D4AF5A), width: 1)),
            ),
            child: const Row(
              children: [
                Icon(Icons.wifi_off, color: AppTheme.warning, size: 16),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'OFFLINE • ENCRYPTED LOCAL DRAFT • PENDING SYNC',
                    style: TextStyle(
                      color: AppTheme.warning,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (_hasConcurrentConflict)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.transparent,
              border: Border(
                bottom: BorderSide(
                  color: ArmSphereThemeTokens.of(context)
                      .combatCrimson
                      .withValues(alpha: 0.55),
                  width: 1,
                ),
              ),
            ),
            child: Row(
              children: [
                const Icon(Icons.warning_amber_rounded,
                    color: AppTheme.error, size: 16),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'CONCURRENT RECORD MODIFICATION DETECTED',
                    style: TextStyle(
                      color: AppTheme.error,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    setState(() => _hasConcurrentConflict = false);
                  },
                  child: const Text('Resolve',
                      style:
                          TextStyle(color: AppTheme.textPrimary, fontSize: 10)),
                ),
              ],
            ),
          ),
      ],
    );
  }

  // ==========================================
  // PART 1: OFFICIAL MATCH CONTEXT HEADER
  // ==========================================
  Widget _buildMatchContextHeader(Map<String, dynamic> match) {
    final table = match['table'] ?? 'TABLE 04';
    final matchId = match['id'] ?? 'M-2026-01842';
    final arm = match['arm'] ?? 'RIGHT ARM';
    final weight = match['weight'] ?? '85 KG SENIOR';
    final stage = match['stage'] ?? 'QUARTER FINAL';
    final tournament =
        match['tournamentName'] ?? 'Pakistan National Championship 2026';

    return ElevatedActionCard(
      padding: const EdgeInsets.all(14),
      borderColor: const Color(0x73D4AF5A),
      boxShadow: const [],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                          color: const Color(0x73D4AF5A)),
                    ),
                    child: Text(
                      table.toString().toUpperCase(),
                      style: const TextStyle(
                        color: AppTheme.goldLight,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '#$matchId',
                    style: const TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 11,
                      fontFamily: AppTheme.fontMono,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              _buildMatchStateChip(),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            tournament,
            style: const TextStyle(
              color: AppTheme.textMuted,
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Text(
                '$stage • $arm • $weight',
                style: const TextStyle(
                  color: AppTheme.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  fontFamily: AppTheme.fontDisplay,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: ArmSphereThemeTokens.of(context)
                        .primaryAccent
                        .withValues(alpha: 0.55),
                  ),
                ),
                child: Text(
                  'Best of $_maxRounds',
                  style: TextStyle(
                    color: ArmSphereThemeTokens.of(context).primaryAccent,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMatchStateChip() {
    Color chipColor;
    String label;
    IconData icon;

    switch (_matchState) {
      case MatchOperationalState.ready:
        chipColor = AppTheme.info;
        label = 'READY';
        icon = Icons.play_circle_outline;
        break;
      case MatchOperationalState.running:
        chipColor = AppTheme.primaryAccent;
        label = 'LIVE';
        icon = Icons.bolt;
        break;
      case MatchOperationalState.paused:
        chipColor = AppTheme.warning;
        label = 'PAUSED';
        icon = Icons.pause_circle_outline;
        break;
      case MatchOperationalState.restart:
        chipColor = AppTheme.warning;
        label = 'RESTART';
        icon = Icons.restart_alt;
        break;
      case MatchOperationalState.officialReview:
        chipColor = AppTheme.secondaryAccent;
        label = 'REVIEW';
        icon = Icons.policy;
        break;
      case MatchOperationalState.completed:
        chipColor = AppTheme.success;
        label = 'COMPLETED';
        icon = Icons.check_circle_outline;
        break;
      case MatchOperationalState.certificationRequired:
        chipColor = AppTheme.goldPrimary;
        label = 'SIGNATURE REQ.';
        icon = Icons.assignment_turned_in;
        break;
      case MatchOperationalState.certified:
        chipColor = AppTheme.success;
        label = 'OFFICIALLY CERTIFIED';
        icon = Icons.verified;
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: chipColor.withValues(alpha: 0.65), width: 1.0),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: chipColor, size: 12),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: chipColor,
              fontSize: 10,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // PART 2: ATHLETE VERIFICATION STRIP
  // ==========================================
  Widget _buildAthleteVerificationStrip(String nameA, String nameB) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: _isAthletesVerified
              ? const Color(0x38FFFFFF)
              : AppTheme.warning.withValues(alpha: 0.7),
          width: 1.0,
        ),
        boxShadow: const [],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'COMPETITOR VERIFICATION',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.0,
                  color: AppTheme.textMuted,
                  fontFamily: AppTheme.fontDisplay,
                ),
              ),
              InkWell(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _isAthletesVerified = !_isAthletesVerified);
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: (_isAthletesVerified
                              ? AppTheme.success
                              : AppTheme.warning)
                          .withValues(alpha: 0.65),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _isAthletesVerified
                            ? Icons.verified
                            : Icons.warning_amber_rounded,
                        color: _isAthletesVerified
                            ? AppTheme.success
                            : AppTheme.warning,
                        size: 12,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _isAthletesVerified
                            ? 'ATHLETES VERIFIED ✓'
                            : 'IDENTITY REQ.',
                        style: TextStyle(
                          color: _isAthletesVerified
                              ? AppTheme.success
                              : AppTheme.warning,
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              // ATHLETE A
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: Colors.transparent,
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0x73D4AF5A), width: 1.0),
                      ),
                      alignment: Alignment.center,
                      child: const Text('MA',
                          style: TextStyle(
                              color: AppTheme.goldPrimary,
                              fontSize: 11,
                              fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  nameA,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: AppTheme.textPrimary,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Icon(Icons.verified,
                                  color: AppTheme.goldPrimary, size: 12),
                            ],
                          ),
                          const Text(
                            'Lahore Titans • Punjab',
                            style: TextStyle(
                                color: AppTheme.textMuted, fontSize: 10),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6.0),
                child: Text(
                  'VS',
                  style: TextStyle(
                    color: AppTheme.goldPrimary,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                    fontFamily: AppTheme.fontDisplay,
                  ),
                ),
              ),
              // ATHLETE B
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: Colors.transparent,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: ArmSphereThemeTokens.of(context)
                              .combatCrimson
                              .withValues(alpha: 0.55),
                          width: 1.0,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Text('TK',
                          style: TextStyle(
                              color: ArmSphereThemeTokens.of(context)
                                  .combatCrimson,
                              fontSize: 11,
                              fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  nameB,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: AppTheme.textPrimary,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Icon(Icons.verified,
                                  color: AppTheme.primaryAccent, size: 12),
                            ],
                          ),
                          const Text(
                            'Karachi Warriors • Sindh',
                            style: TextStyle(
                                color: AppTheme.textMuted, fontSize: 10),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ==========================================
  // PART 3: MATCH STATE CONTROL
  // ==========================================
  Widget _buildMatchStateControl() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x38FFFFFF), width: 1.0),
        boxShadow: const [],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'MATCH OPERATIONAL STATE',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.0,
              color: AppTheme.textMuted,
              fontFamily: AppTheme.fontDisplay,
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _stateButton(MatchOperationalState.ready, 'READY', Icons.play_arrow),
                const SizedBox(width: 6),
                _stateButton(MatchOperationalState.running, 'LIVE BOUT', Icons.bolt),
                const SizedBox(width: 6),
                _stateButton(MatchOperationalState.paused, 'PAUSE', Icons.pause),
                const SizedBox(width: 6),
                _stateButton(MatchOperationalState.restart, 'RESTART', Icons.restart_alt),
                const SizedBox(width: 6),
                _stateButton(MatchOperationalState.officialReview, 'REVIEW', Icons.policy),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _stateButton(MatchOperationalState state, String label, IconData icon) {
    final isSelected = _matchState == state;
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _matchState = state);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? const Color(0x73D4AF5A) : const Color(0x2EFFFFFF),
            width: isSelected ? 1.2 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 14,
              color: isSelected ? AppTheme.goldPrimary : AppTheme.textSecondary,
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                color: isSelected ? AppTheme.goldPrimary : AppTheme.textSecondary,
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // PART 4: ROUND SCOREPAD (MAIN INTERACTION)
  // ==========================================
  Widget _buildRoundScorepad(String nameA, String nameB) {
    final decidingRound = _decidingRound;
    final winnerDisplayName = _scoreA >= _targetWins
        ? nameA
        : (_scoreB >= _targetWins ? nameB : null);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x38FFFFFF), width: 1.0),
        boxShadow: const [],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'OFFICIAL ROUND SCOREPAD',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.0,
                  color: AppTheme.goldPrimary,
                  fontFamily: AppTheme.fontDisplay,
                ),
              ),
              Row(
                children: [
                  const Text(
                    'Format: ',
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 10),
                  ),
                  DropdownButton<int>(
                    value: _maxRounds,
                    dropdownColor: ArmSphereThemeTokens.of(context).modalSurface,
                    underline: const SizedBox.shrink(),
                    isDense: true,
                    items: const [
                      DropdownMenuItem(
                        value: 1,
                        child: Text(
                          'Best of 1 (First to 1)',
                          style: TextStyle(color: AppTheme.textPrimary, fontSize: 10),
                        ),
                      ),
                      DropdownMenuItem(
                        value: 3,
                        child: Text(
                          'Best of 3 (First to 2)',
                          style: TextStyle(color: AppTheme.textPrimary, fontSize: 10),
                        ),
                      ),
                      DropdownMenuItem(
                        value: 5,
                        child: Text(
                          'Best of 5 (First to 3)',
                          style: TextStyle(color: AppTheme.textPrimary, fontSize: 10),
                        ),
                      ),
                      DropdownMenuItem(
                        value: 7,
                        child: Text(
                          'Best of 7 (First to 4)',
                          style: TextStyle(color: AppTheme.textPrimary, fontSize: 10),
                        ),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null) {
                        HapticFeedback.selectionClick();
                        setState(() {
                          _maxRounds = val;
                          _targetWins = (val ~/ 2) + 1;
                          _pruneRoundsAfterDecision();
                        });
                      }
                    },
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),

          // LIVE SCORE DISPLAY
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
            decoration: BoxDecoration(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _isMatchComplete ? const Color(0x99D4AF5A) : const Color(0x38FFFFFF),
                width: _isMatchComplete ? 1.2 : 1.0,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                Column(
                  children: [
                    Text(
                      nameA,
                      style: const TextStyle(
                        color: AppTheme.textPrimary,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 4),
                    CountUpText(
                      value: _scoreA,
                      style: const TextStyle(
                        fontSize: 36,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.goldPrimary,
                        fontFamily: AppTheme.fontMono,
                      ),
                    ),
                  ],
                ),
                Column(
                  children: [
                    const Text(
                      '—',
                      style: TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 24,
                        fontWeight: FontWeight.w300,
                      ),
                    ),
                    Text(
                      'FIRST TO $_targetWins',
                      style: const TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ],
                ),
                Column(
                  children: [
                    Text(
                      nameB,
                      style: const TextStyle(
                        color: AppTheme.textPrimary,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 4),
                    CountUpText(
                      value: _scoreB,
                      style: const TextStyle(
                        fontSize: 36,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.primaryAccent,
                        fontFamily: AppTheme.fontMono,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          if (_isMatchComplete && winnerDisplayName != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0x26D4AF5A),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.goldPrimary, width: 1.0),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.emoji_events_rounded,
                    color: AppTheme.goldPrimary,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${winnerDisplayName.toUpperCase()} WINS BOUT!',
                          style: const TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.goldPrimary,
                          ),
                        ),
                        Text(
                          'Final Score: $_scoreA — $_scoreB • Decided in Round ${decidingRound ?? _maxRounds} (Best of $_maxRounds)',
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: AppTheme.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (decidingRound != null)
                    TextButton.icon(
                      onPressed: () {
                        HapticFeedback.mediumImpact();
                        setState(() {
                          _roundWinners[decidingRound] = null;
                          _pruneRoundsAfterDecision();
                        });
                      },
                      icon: const Icon(Icons.undo_rounded, size: 14, color: AppTheme.goldPrimary),
                      label: const Text(
                        'UNDO',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.goldPrimary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 14),

          // ROUND BY ROUND CARDS
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _maxRounds,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, idx) {
              final rNum = idx + 1;
              final isLockedByDecision = decidingRound != null && rNum > decidingRound;
              final winner = isLockedByDecision ? null : _roundWinners[rNum];

              return Opacity(
                opacity: isLockedByDecision ? 0.45 : 1.0,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: winner == 'A'
                          ? ArmSphereThemeTokens.of(context)
                              .primaryAccent
                              .withValues(alpha: 0.55)
                          : winner == 'B'
                              ? ArmSphereThemeTokens.of(context)
                                  .combatCrimson
                                  .withValues(alpha: 0.55)
                              : ArmSphereThemeTokens.of(context).cardBorder,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: Colors.transparent,
                          shape: BoxShape.circle,
                          border: Border.all(color: const Color(0x38FFFFFF)),
                        ),
                        child: Center(
                          child: Text(
                            'R$rNum',
                            style: const TextStyle(
                              color: AppTheme.textMuted,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          isLockedByDecision
                              ? 'NOT CONTESTED / MATCH DECIDED'
                              : (winner == 'A'
                                  ? '$nameA WINS (Pinfall)'
                                  : winner == 'B'
                                      ? '$nameB WINS (Pinfall)'
                                      : 'Round $rNum Pending Decision'),
                          style: TextStyle(
                            color: isLockedByDecision
                                ? AppTheme.textMuted
                                : (winner != null ? AppTheme.textPrimary : AppTheme.textMuted),
                            fontWeight: winner != null ? FontWeight.bold : FontWeight.normal,
                            fontSize: 11,
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          InkWell(
                            onTap: isLockedByDecision
                                ? null
                                : () {
                                    HapticFeedback.selectionClick();
                                    setState(() {
                                      _roundWinners[rNum] =
                                          _roundWinners[rNum] == 'A' ? null : 'A';
                                      _pruneRoundsAfterDecision();
                                    });
                                  },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.transparent,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: winner == 'A'
                                      ? const Color(0x73D4AF5A)
                                      : const Color(0x2EFFFFFF),
                                  width: winner == 'A' ? 1.2 : 1.0,
                                ),
                              ),
                              child: Text(
                                'A WINS',
                                style: TextStyle(
                                  color: winner == 'A'
                                      ? AppTheme.goldPrimary
                                      : AppTheme.textMuted,
                                  fontSize: 9,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          InkWell(
                            onTap: isLockedByDecision
                                ? null
                                : () {
                                    HapticFeedback.selectionClick();
                                    setState(() {
                                      _roundWinners[rNum] =
                                          _roundWinners[rNum] == 'B' ? null : 'B';
                                      _pruneRoundsAfterDecision();
                                    });
                                  },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.transparent,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: winner == 'B'
                                      ? ArmSphereThemeTokens.of(context)
                                          .combatCrimson
                                          .withValues(alpha: 0.6)
                                      : ArmSphereThemeTokens.of(context)
                                          .cardBorder,
                                  width: winner == 'B' ? 1.2 : 1.0,
                                ),
                              ),
                              child: Text(
                                'B WINS',
                                style: TextStyle(
                                  color: winner == 'B'
                                      ? ArmSphereThemeTokens.of(context)
                                          .combatCrimson
                                      : ArmSphereThemeTokens.of(context)
                                          .textMuted,
                                  fontSize: 9,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  // ==========================================
  // PART 5: FOUL RECORDING
  // ==========================================
  Widget _buildFoulRecordingSection(String nameA, String nameB) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x38FFFFFF), width: 1.0),
        boxShadow: const [],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Row(
                children: [
                  Icon(Icons.warning_amber_rounded,
                      color: AppTheme.warning, size: 16),
                  SizedBox(width: 6),
                  Text(
                    'OFFICIAL FOUL RECORD',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.0,
                      color: AppTheme.textPrimary,
                      fontFamily: AppTheme.fontDisplay,
                    ),
                  ),
                ],
              ),
              InkWell(
                onTap: () => _showAddFoulDialog(context, nameA, nameB),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0x73D4AF5A)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.add, color: AppTheme.warning, size: 12),
                      SizedBox(width: 4),
                      Text(
                        'ADD FOUL',
                        style: TextStyle(
                          color: AppTheme.warning,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_fouls.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8.0),
              child: Text(
                'NO OFFICIAL FOULS LOGGED IN THIS MATCH',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 10),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _fouls.length,
              separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (context, idx) {
                final f = _fouls[idx];
                return Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0x2EFFFFFF)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.transparent,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: const Color(0x73D4AF5A)),
                        ),
                        child: Text(
                          'R${f['round']}',
                          style: const TextStyle(
                            color: AppTheme.warning,
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${f['athleteName']} — ${f['type']}',
                              style: const TextStyle(
                                color: AppTheme.textPrimary,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              'Logged by ${f['referee']} at ${f['time']}',
                              style: const TextStyle(
                                  color: AppTheme.textMuted, fontSize: 9),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close,
                            color: AppTheme.textMuted, size: 14),
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          setState(() => _fouls.removeAt(idx));
                        },
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  void _showAddFoulDialog(BuildContext context, String nameA, String nameB) {
    int roundNum = 1;
    for (int r = 1; r <= _maxRounds; r++) {
      if (_roundWinners[r] != null) {
        roundNum = (r < _maxRounds) ? r + 1 : _maxRounds;
      }
    }

    FoulSheetModal.show(
      context,
      athleteAName: nameA,
      athleteBName: nameB,
      currentRound: roundNum,
      onFoulConfirmed: (foulData) {
        setState(() {
          _fouls.add({
            'id': foulData['id'],
            'athleteName': foulData['athleteName'],
            'corner': foulData['corner'],
            'type': foulData['type'],
            'category': foulData['category'],
            'round': foulData['round'],
            'time': 'Just now',
            'referee': ref.read(authProvider).userProfile?['displayName'] ??
                ref.read(authProvider).userProfile?['fullName'] ??
                ref.read(authProvider).userProfile?['name'] ??
                'Assigned Official',
          });
        });
      },
    );
  }

  // ==========================================
  // PART 6: RESTART RECORDING
  // ==========================================
  Widget _buildRestartRecordingSection() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x38FFFFFF), width: 1.0),
        boxShadow: const [],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Row(
                children: [
                  Icon(Icons.restart_alt, color: AppTheme.info, size: 16),
                  SizedBox(width: 6),
                  Text(
                    'OFFICIAL RESTARTS & STRAP LOG',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.0,
                      color: AppTheme.textPrimary,
                      fontFamily: AppTheme.fontDisplay,
                    ),
                  ),
                ],
              ),
              InkWell(
                onTap: () {
                  HapticFeedback.lightImpact();
                  setState(() {
                    _restarts.add({
                      'id': 'R-${DateTime.now().millisecondsSinceEpoch}',
                      'reason': 'Ref Strap Applied',
                      'round': 2,
                      'time': 'Just now',
                      'athlete': 'Both',
                    });
                  });
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0x6638BDF8)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.add, color: AppTheme.info, size: 12),
                      SizedBox(width: 4),
                      Text(
                        'ADD RESTART',
                        style: TextStyle(
                          color: AppTheme.info,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_restarts.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8.0),
              child: Text(
                'NO RESTARTS RECORDED',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 10),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _restarts.length,
              separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (context, idx) {
                final r = _restarts[idx];
                return Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0x2EFFFFFF)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'R${r['round']} • ${r['reason']} (${r['athlete']})',
                        style: const TextStyle(
                            color: AppTheme.textPrimary, fontSize: 10),
                      ),
                      Text(
                        r['time'] as String,
                        style: const TextStyle(
                            color: AppTheme.textMuted, fontSize: 9),
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  // ==========================================
  // PART 8: AUTHORITATIVE MATCH TIMER
  // ==========================================
  Widget _buildMatchTimerSection() {
    final mins = (_matchTimerSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (_matchTimerSeconds % 60).toString().padLeft(2, '0');

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x38FFFFFF), width: 1.0),
        boxShadow: const [],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              const Icon(Icons.timer_outlined,
                  color: AppTheme.goldPrimary, size: 18),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'OFFICIAL BOUT TIMER',
                    style: TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    '$mins:$secs.00',
                    style: const TextStyle(
                      color: AppTheme.textPrimary,
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                      fontFamily: AppTheme.fontMono,
                    ),
                  ),
                ],
              ),
            ],
          ),
          Row(
            children: [
              IconButton(
                icon: Icon(
                  _isTimerRunning
                      ? Icons.pause_circle
                      : Icons.play_circle_fill,
                  color: AppTheme.goldPrimary,
                  size: 28,
                ),
                onPressed: () {
                  HapticFeedback.lightImpact();
                  setState(() => _isTimerRunning = !_isTimerRunning);
                },
              ),
              IconButton(
                icon: const Icon(Icons.refresh,
                    color: AppTheme.textMuted, size: 20),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _isTimerRunning = false;
                    _matchTimerSeconds = 0;
                  });
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ==========================================
  // PART 7: ROUND TIMELINE
  // ==========================================
  Widget _buildMatchTimelineSection() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x38FFFFFF), width: 1.0),
        boxShadow: const [],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'AUTHORITATIVE BOUT TIMELINE',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.0,
              color: AppTheme.textMuted,
              fontFamily: AppTheme.fontDisplay,
            ),
          ),
          const SizedBox(height: 10),
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _timelineEvents.length.clamp(0, 5),
            separatorBuilder: (_, __) =>
                const Divider(color: Color(0x22FFFFFF), height: 10),
            itemBuilder: (context, idx) {
              final ev = _timelineEvents[idx];
              return Row(
                children: [
                  Text(
                    ev['time'] as String,
                    style: const TextStyle(
                      color: AppTheme.goldPrimary,
                      fontSize: 10,
                      fontFamily: AppTheme.fontMono,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      ev['event'] as String,
                      style: const TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  // ==========================================
  // PART 9: FINAL RESULT CALCULATION
  // ==========================================
  Widget _buildFinalResultCard(String nameA, String nameB) {
    final winner = _calculatedWinner;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: winner != null
              ? const Color(0x73D4AF5A)
              : const Color(0x38FFFFFF),
          width: 1.0,
        ),
        boxShadow: const [],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'DERIVED FINAL RESULT',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.0,
              color: AppTheme.goldPrimary,
              fontFamily: AppTheme.fontDisplay,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    winner != null
                        ? '${winner == 'Athlete A' ? nameA : nameB} WINS BOUT'
                        : 'DECISION PENDING',
                    style: const TextStyle(
                      color: AppTheme.textPrimary,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      fontFamily: AppTheme.fontDisplay,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Final Score: $_scoreA — $_scoreB • Best of $_maxRounds',
                    style: const TextStyle(
                        color: AppTheme.textMuted, fontSize: 11),
                  ),
                ],
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: winner != null
                        ? const Color(0x73D4AF5A)
                        : const Color(0x38FFFFFF),
                  ),
                ),
                child: Text(
                  winner != null ? 'OFFICIAL WIN' : 'INCOMPLETE',
                  style: TextStyle(
                    color: winner != null
                        ? AppTheme.goldLight
                        : AppTheme.textMuted,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ==========================================
  // PART 12: EVIDENCE ATTACHMENT
  // ==========================================
  Widget _buildEvidenceSection() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x38FFFFFF), width: 1.0),
        boxShadow: const [],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Row(
                children: [
                  Icon(Icons.videocam_outlined,
                      color: AppTheme.primaryAccent, size: 16),
                  SizedBox(width: 6),
                  Text(
                    'EVIDENCE ATTACHMENTS',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.0,
                      color: AppTheme.textPrimary,
                      fontFamily: AppTheme.fontDisplay,
                    ),
                  ),
                ],
              ),
              InkWell(
                onTap: () {
                  HapticFeedback.lightImpact();
                  setState(() {
                    _evidenceFiles.add({
                      'title': 'Referee Scorepad Audit Photo',
                      'type': 'Photo Attachment',
                      'time': 'Just now',
                      'status': 'Attached',
                    });
                  });
                },
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                        color: ArmSphereThemeTokens.of(context)
                            .primaryAccent
                            .withValues(alpha: 0.55)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.camera_alt,
                          color: ArmSphereThemeTokens.of(context).primaryAccent,
                          size: 12),
                      const SizedBox(width: 4),
                      Text(
                        'ATTACH EVIDENCE',
                        style: TextStyle(
                          color: ArmSphereThemeTokens.of(context).primaryAccent,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _evidenceFiles.length,
            separatorBuilder: (_, __) => const SizedBox(height: 6),
            itemBuilder: (context, idx) {
              final ev = _evidenceFiles[idx];
              return Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0x2EFFFFFF)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.attachment,
                        color: AppTheme.primaryAccent, size: 16),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            ev['title'] as String,
                            style: const TextStyle(
                              color: AppTheme.textPrimary,
                              fontWeight: FontWeight.bold,
                              fontSize: 11,
                            ),
                          ),
                          Text(
                            '${ev['type']} • ${ev['status']}',
                            style: const TextStyle(
                                color: AppTheme.textMuted, fontSize: 9),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  // ==========================================
  // PART 10 & 11: VALIDATION & REVIEW PANEL
  // ==========================================
  Widget _buildValidationAndReviewPanel() {
    final errors = _validationErrors;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: errors.isEmpty
              ? ArmSphereThemeTokens.of(context)
                  .semanticEmerald
                  .withValues(alpha: 0.5)
              : ArmSphereThemeTokens.of(context)
                  .primaryAccent
                  .withValues(alpha: 0.5),
          width: 1.0,
        ),
        boxShadow: const [],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(
                    errors.isEmpty ? Icons.check_circle : Icons.error_outline,
                    color: errors.isEmpty
                        ? ArmSphereThemeTokens.of(context).semanticEmerald
                        : ArmSphereThemeTokens.of(context).semanticAmber,
                    size: 16,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    errors.isEmpty
                        ? 'CERTIFICATION VALIDATION PASSED'
                        : 'CERTIFICATION CHECKLIST BLOCKED',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.0,
                      color: errors.isEmpty
                          ? AppTheme.success
                          : AppTheme.warning,
                      fontFamily: AppTheme.fontDisplay,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (errors.isEmpty)
            const Text(
              '✓ Match identity, competitors, scores, and official signature meet authoritative competition rules.',
              style: TextStyle(color: AppTheme.textMuted, fontSize: 11),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: errors
                  .map(
                    (err) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2.0),
                      child: Row(
                        children: [
                          const Icon(Icons.close,
                              color: AppTheme.warning, size: 12),
                          const SizedBox(width: 6),
                          Text(err,
                              style: const TextStyle(
                                  color: AppTheme.warning, fontSize: 11)),
                        ],
                      ),
                    ),
                  )
                  .toList(),
            ),
        ],
      ),
    );
  }

  // ==========================================
  // PART 13: REFEREE CONFIRMATION IDENTITY
  // ==========================================
  Widget _buildRefereeIdentityCard(Map<String, dynamic> user) {
    final refName = user['displayName'] ?? user['fullName'] ?? user['name'] ?? 'Assigned Official';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x38FFFFFF), width: 1.0),
        boxShadow: const [],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0x73D4AF5A), width: 1.0),
            ),
            child: const Icon(Icons.gavel, color: AppTheme.goldLight, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      refName,
                      style: const TextStyle(
                        color: AppTheme.textPrimary,
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.transparent,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: const Color(0x73D4AF5A)),
                      ),
                      child: const Text(
                        'Class A Chief Referee',
                        style: TextStyle(
                            color: AppTheme.goldLight, fontSize: 9),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                const Text(
                  'Certified Official • Digital Signature Ready',
                  style: TextStyle(color: AppTheme.textMuted, fontSize: 10),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // PART 18: AMENDMENT SECTION
  // ==========================================
  Widget _buildAmendmentSection() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x38FFFFFF), width: 1.0),
        boxShadow: const [],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'RECORD CERTIFIED & LOCKED',
            style: TextStyle(
              color: AppTheme.success,
              fontSize: 11,
              fontWeight: FontWeight.bold,
              fontFamily: AppTheme.fontDisplay,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Certified at: $_certificationTimestamp\nSignature Hash: $_signatureHash',
            style: const TextStyle(
                color: AppTheme.textMuted,
                fontSize: 10,
                fontFamily: AppTheme.fontMono),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: AppTheme.warning),
              ),
              onPressed: () {
                HapticFeedback.selectionClick();
                setState(() => _amendmentRequested = true);
                ScaffoldMessenger.of(context).showSnackBar(
                  CrystalSnackBar(
                    content: Text(
                        'Official Result Amendment Request Submitted to Technical Delegate'),
                    backgroundColor: AppTheme.warning,
                  ),
                );
              },
              child: Text(
                _amendmentRequested
                    ? 'AMENDMENT PENDING AUDIT'
                    : 'REQUEST RESULT AMENDMENT',
                style: const TextStyle(
                    color: AppTheme.warning,
                    fontSize: 10,
                    fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // PART 14 & 15: CERTIFICATION BOTTOM BAR
  // ==========================================
  Widget _buildCertificationBottomBar(String nameA, String nameB) {
    if (_isCertified) {
      return Container(
        padding: const EdgeInsets.all(16),
        color: Colors.transparent,
        child: SizedBox(
          width: double.infinity,
          height: 48,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              backgroundColor: Colors.transparent,
              side: BorderSide(
                color: ArmSphereThemeTokens.of(context)
                    .semanticEmerald
                    .withValues(alpha: 0.5),
                width: 1.2,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            onPressed: () => context.pop(),
            icon: Icon(
              Icons.check,
              color: ArmSphereThemeTokens.of(context).semanticEmerald,
            ),
            label: Text(
              'RETURN TO ASSIGNED MATCHES',
              style: TextStyle(
                color: ArmSphereThemeTokens.of(context).semanticEmerald,
                fontWeight: FontWeight.bold,
                fontSize: 12,
                fontFamily: AppTheme.fontDisplay,
              ),
            ),
          ),
        ),
      );
    }

    final canCertify = _canCertify;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: const BoxDecoration(
        color: Colors.transparent,
        border: Border(top: BorderSide(color: Color(0x38FFFFFF))),
        boxShadow: [],
      ),
      child: _isSubmitting
          ? const Center(
              child: CircularProgressIndicator(color: AppTheme.goldPrimary))
          : SizedBox(
              width: double.infinity,
              height: 50,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  side: BorderSide(
                    color: canCertify
                        ? const Color(0x73D4AF5A)
                        : const Color(0x38FFFFFF),
                    width: canCertify ? 1.2 : 1.0,
                  ),
                ),
                onPressed: canCertify
                    ? () => _openCertificationSheet(context, nameA, nameB)
                    : () {
                        HapticFeedback.vibrate();
                        ScaffoldMessenger.of(context).showSnackBar(
                          CrystalSnackBar(
                            content: Text(_validationErrors.first),
                            backgroundColor: AppTheme.warning,
                          ),
                        );
                      },
                icon: Icon(
                  canCertify ? Icons.verified : Icons.lock,
                  color: canCertify
                      ? AppTheme.goldPrimary
                      : AppTheme.textMuted,
                  size: 18,
                ),
                label: Text(
                  canCertify
                      ? 'CERTIFY & SUBMIT RESULT'
                      : 'CERTIFICATION BLOCKED',
                  style: TextStyle(
                    color: canCertify
                        ? AppTheme.goldPrimary
                        : AppTheme.textMuted,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    fontFamily: AppTheme.fontDisplay,
                  ),
                ),
              ),
            ),
    );
  }

  // ==========================================
  // CERTIFICATION SHEET & SIGNING FLOW
  // ==========================================
  void _openCertificationSheet(
      BuildContext context, String nameA, String nameB) {
    bool confirmedStatement = false;
    final String matchKey =
        (widget.match?['id'] ?? '${nameA}_vs_$nameB').toString();

    showModalBottomSheet(
      context: context,
      useRootNavigator: true,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            return CrystalModalSheet(
              title: 'CERTIFY OFFICIAL BOUT RESULT',
              subtitle: 'Referee Cryptographic Bout Attestation',
              headerIcon: Icons.workspace_premium_rounded,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0x38FFFFFF)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('MATCH: $nameA vs $nameB',
                            style: const TextStyle(
                                color: AppTheme.textPrimary,
                                fontWeight: FontWeight.bold,
                                fontSize: 12)),
                        const SizedBox(height: 4),
                        Text(
                            'WINNER: ${_calculatedWinner == 'Athlete A' ? nameA : nameB}',
                            style: const TextStyle(
                                color: AppTheme.goldLight,
                                fontWeight: FontWeight.bold,
                                fontSize: 11)),
                        const SizedBox(height: 2),
                        Text('FINAL SCORE: $_scoreA — $_scoreB',
                            style: const TextStyle(
                                color: AppTheme.textMuted, fontSize: 11)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    activeColor: AppTheme.goldPrimary,
                    checkColor: AppTheme.background,
                    title: const Text(
                      'I confirm that this scorepad accurately represents the official result of this match.',
                      style: TextStyle(
                          color: AppTheme.textPrimary, fontSize: 11.5),
                    ),
                    value: confirmedStatement,
                    onChanged: (val) =>
                        setSheetState(() => confirmedStatement = val ?? false),
                  ),
                  const SizedBox(height: 12),
                  ArmHoldToConfirmButton(
                    key: ValueKey<String>('referee_certify_hold_$matchKey'),
                    label: 'HOLD TO CERTIFY RESULT',
                    disabledLabel: 'CONFIRM ATTESTATION FIRST',
                    confirmedLabel: 'AUTHORIZING...',
                    icon: Icons.draw_rounded,
                    isEnabled: confirmedStatement && !_isSubmitting,
                    isBusy: _isSubmitting,
                    resetAfterConfirm: false,
                    onConfirmed: () {
                      Navigator.pop(sheetCtx);
                      _executeCertificationProcess();
                    },
                    onAccessibleConfirm: () {
                      Navigator.pop(sheetCtx);
                      _executeCertificationProcess();
                    },
                  ),
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => Navigator.pop(sheetCtx),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _executeCertificationProcess({
    String submissionMode = 'NORMAL',
    String? overrideReason,
    String? targetMatchId,
  }) async {
    if (_isSubmitting) return;
    final isOverride = submissionMode.toUpperCase() == 'OVERRIDE';
    final confirmation = await ref.read(highStakesActionGuardProvider).confirm(
          context: context,
          action: isOverride
              ? HighStakesActionType.matchResultOverride48h
              : HighStakesActionType.refereeMatchSubmission,
          summary: isOverride
              ? 'Override official bout result (score $_scoreA-$_scoreB)'
              : 'Certify official bout result (score $_scoreA-$_scoreB)',
        );
    if (!confirmation.confirmed) {
      if (mounted && confirmation.message != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(content: Text(confirmation.message!)),
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() => _isSubmitting = true);

    try {
      final matchRepository = ref.read(matchRepositoryProvider);
      final matchMap = widget.match ?? const <String, dynamic>{};
      final refereeId = matchMap['refereeId']?.toString() ?? '';
      final winnerSide = _scoreA > _scoreB ? 'A' : 'B';
      final score = _scoreA > _scoreB ? _scoreA : _scoreB;
      final scoreLine = '$_scoreA-$_scoreB';
      final matchId = matchMap['id']?.toString() ?? '';
      final athleteAId = (matchMap['athleteAId'] ?? matchMap['challengerId'] ?? '').toString();
      final athleteBId = (matchMap['athleteBId'] ?? matchMap['opponentId'] ?? '').toString();
      final winnerId = winnerSide == 'A'
          ? (athleteAId.isNotEmpty ? athleteAId : 'A')
          : (athleteBId.isNotEmpty ? athleteBId : 'B');

      final teamChallengeBoutId = matchMap['teamChallengeBoutId']?.toString();
      final teamChallengeId = matchMap['teamChallengeId']?.toString();
      final normalizedArm =
          (matchMap['arm'] ?? 'RIGHT').toString().toUpperCase().contains('LEFT')
              ? 'LEFT'
              : 'RIGHT';

      if (submissionMode.toUpperCase() == 'OVERRIDE' &&
          athleteAId.isNotEmpty &&
          athleteBId.isNotEmpty) {
        final isTournamentBout = matchMap['bracketId'] != null ||
            matchMap['tournamentId'] != null ||
            matchMap['eventId'] != null;
        if (isTournamentBout && matchId.isNotEmpty) {
          await ref.read(tournamentRepositoryProvider).submitTournamentResult(
                matchId: matchId,
                winnerId: winnerId,
                scoreLine: scoreLine,
                submissionMode: 'OVERRIDE',
                overrideReason: overrideReason,
                targetMatchId: targetMatchId ?? matchId,
              );
        } else {
          await matchRepository.submitMatchResult(<String, dynamic>{
            'challengerId': athleteAId,
            'opponentId': athleteBId,
            'arm': normalizedArm,
            'winnerId': winnerId,
            'scoreLine': scoreLine,
            'matchContext': (teamChallengeBoutId != null && teamChallengeBoutId.isNotEmpty)
                ? 'TEAM_CHALLENGE'
                : (matchMap['matchContext']?.toString() ?? 'STANDALONE'),
            'submissionMode': 'OVERRIDE',
            if (overrideReason != null && overrideReason.trim().isNotEmpty)
              'overrideReason': overrideReason.trim(),
            if ((targetMatchId ?? matchId).isNotEmpty)
              'targetMatchId': targetMatchId ?? matchId,
            if (teamChallengeBoutId != null && teamChallengeBoutId.isNotEmpty)
              'teamChallengeBoutId': teamChallengeBoutId,
          });
        }
      } else if (teamChallengeBoutId != null &&
          teamChallengeBoutId.isNotEmpty &&
          athleteAId.isNotEmpty &&
          athleteBId.isNotEmpty) {
        await matchRepository.submitMatchResult(<String, dynamic>{
          'challengerId': athleteAId,
          'opponentId': athleteBId,
          'arm': normalizedArm,
          'winnerId': winnerId,
          'scoreLine': scoreLine,
          'matchContext': 'TEAM_CHALLENGE',
          'submissionMode': submissionMode.toUpperCase(),
          'teamChallengeBoutId': teamChallengeBoutId,
          if (overrideReason != null && overrideReason.trim().isNotEmpty)
            'overrideReason': overrideReason.trim(),
          if (targetMatchId != null && targetMatchId.isNotEmpty)
            'targetMatchId': targetMatchId,
        });
      } else {
        await matchRepository.certifyMatchResult(
          matchId,
          refereeId,
          winnerSide,
          score,
        );
      }

      await AdminCrossAppSync.syncMatchMutations(ref);
      ref.invalidate(refereeClubWarAssignmentsProvider);
      if (teamChallengeId != null && teamChallengeId.isNotEmpty) {
        ref.invalidate(teamChallengeDetailProvider(teamChallengeId));
      }
      ref.invalidate(myTeamsProvider);
      ref.invalidate(exploreTeamsProvider(''));

      final ts = DateTime.now().toIso8601String();
      final hash = 'ARM-CERT-2026-${DateTime.now().millisecondsSinceEpoch}';

      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _isCertified = true;
          _matchState = MatchOperationalState.certified;
          _certificationTimestamp = ts;
          _signatureHash = hash;
        });

        await SoundService.instance.playMatchWon();
        if (mounted) {
          CelebrationOverlay.show(
            context,
            title: submissionMode.toUpperCase() == 'OVERRIDE'
                ? 'BOUT OVERRIDE CERTIFIED!'
                : 'BOUT RESULT CERTIFIED!',
            subtitle:
                'Official record published to the ArmSphere Match Registry.',
            score: score,
            scoreSuffix: ' pts',
            decimalPlaces: 0,
          );
        }
      }
    } catch (e) {
      final apiErr = extractRefereeApiException(e);
      if (apiErr != null && apiErr.isMatchConflict && mounted) {
        setState(() => _isSubmitting = false);
        final matchMap = widget.match ?? const <String, dynamic>{};
        final resolution = await showRefereeMatchConflictDialog(
          context,
          existingMatch: apiErr.existingMatch ?? matchMap,
          fallbackAthleteAName: (matchMap['athleteAName'] ?? 'Athlete A').toString(),
          fallbackAthleteBName: (matchMap['athleteBName'] ?? 'Athlete B').toString(),
          fallbackArm: (matchMap['arm'] ?? 'RIGHT').toString(),
          conflictMessage: apiErr.detail,
          canOverride: apiErr.canOverride || apiErr.withinOverrideWindow,
          canRecordNextRound: apiErr.canRecordNextRound,
        );
        if (resolution != null &&
            resolution.submissionMode == 'OVERRIDE' &&
            mounted) {
          await _executeCertificationProcess(
            submissionMode: 'OVERRIDE',
            overrideReason: resolution.overrideReason,
            targetMatchId: resolution.targetMatchId ??
                apiErr.existingMatch?['id']?.toString(),
          );
        }
        return;
      }

      if (mounted) {
        final msg = apiErr?.detail ?? e.toString();
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text('Certification failed: $msg'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  // ==========================================
  // BACK PRESS HANDLER (UNSAVED DATA)
  // ==========================================
  Future<bool> _handleWillPop() async {
    if (_isCertified) return true;

    final outerTokens = ArmSphereThemeTokens.of(context);
    final shouldLeave = await showDialog<bool>(
      context: context,
      barrierColor: outerTokens.scrimBase.withValues(alpha: 0.78),
      builder: (ctx) {
        final tokens = ArmSphereThemeTokens.of(ctx);
        return AlertDialog(
          backgroundColor: tokens.modalSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(
              color: tokens.primaryAccent.withValues(alpha: 0.45),
            ),
          ),
          title: Text(
            'UNSAVED OFFICIAL DATA',
            style: TextStyle(
              color: tokens.textPure,
              fontFamily: AppTheme.fontDisplay,
              fontSize: 14,
            ),
          ),
          content: Text(
            'You have uncertified scorepad data recorded. Leaving now will retain the local draft status.',
            style: TextStyle(color: tokens.textSecondary, fontSize: 12),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('Continue Editing',
                  style: TextStyle(color: tokens.textMuted)),
            ),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                backgroundColor: Colors.transparent,
                side: BorderSide(
                  color: tokens.primaryAccent.withValues(alpha: 0.5),
                ),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('Save Draft & Exit',
                  style: TextStyle(color: tokens.primaryAccent)),
            ),
          ],
        );
      },
    );

    return shouldLeave ?? false;
  }
}
