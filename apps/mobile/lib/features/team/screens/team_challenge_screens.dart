import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api/dio_client.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/providers/athlete_provider.dart';
import '../../../core/providers/notification_provider.dart';
import '../../../core/providers/social_provider.dart';
import '../../../core/providers/state_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/error_formatter.dart';
import '../../../core/widgets/app_error_view.dart';
import '../../../core/widgets/armsphere_image.dart';
import '../../../core/widgets/armsphere_location_picker.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_modal_sheet.dart';
import '../../../core/widgets/crystal_stage_scaffold.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/skeleton_placeholder.dart';
import '../../auth/providers/auth_provider.dart';

// ============================================================================
// STRICT ATHLETE-ROLE VISUAL & COLOR TOKENS (PART 1 CONTRACT)
// ============================================================================
const Color _kCwCardObsidianScrim = Color(0xD60D1017); // ~84% opaque deep obsidian
const Color _kCwHeaderObsidianScrim = Color(0xDC0F1219); // ~86% opaque warm charcoal
const Color _kCwGoldOutline = Color(0x73D4AF5A);
const Color _kCwGoldFill = Color(0x22D4AF5A);
const Color _kCwSubtleBorder = Color(0x33FFFFFF);
const Color _kCwCrimsonOutline = Color(0x80E23B3B);
const Color _kCwCrimsonFill = Color(0x1FE23B3B);

const List<String> _kStandardWeightCategories = <String>[
  '70kg',
  '75kg',
  '80kg',
  '85kg',
  '90kg',
  '95kg',
  '105kg',
  'Open',
];

String? _cleanStr(dynamic value) {
  if (value == null) return null;
  final s = value.toString().trim();
  if (s.isEmpty || s.toLowerCase() == 'null') return null;
  return s;
}

int _toInt(dynamic value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim()) ?? fallback;
  return fallback;
}

String _formatBoutArmLabel(dynamic rawArm) {
  final arm = (_cleanStr(rawArm) ?? 'RIGHT').toUpperCase();
  return arm == 'LEFT' ? 'Left Arm' : 'Right Arm';
}

String _formatAthleteEloForArm(Map<String, dynamic> member, String arm) {
  final isLeft = arm.toUpperCase() == 'LEFT';
  final eloVal = isLeft
      ? (member['leftHandElo'] ?? member['leftElo'] ?? member['eloRating'] ?? member['elo'])
      : (member['rightHandElo'] ?? member['rightElo'] ?? member['eloRating'] ?? member['elo']);
  final elo = _toInt(eloVal, fallback: 1200);
  final weight = _cleanStr(member['weightClass']) ??
      (member['weight'] != null ? '${_toInt(member['weight'])}kg' : null);
  final handPrefix = isLeft ? 'L' : 'R';
  if (weight != null && weight.isNotEmpty) {
    return '$weight • $handPrefix $elo ELO';
  }
  return '$handPrefix $elo ELO';
}

String _formatChallengeStatusLabel(String rawStatus) {
  switch (rawStatus.toUpperCase()) {
    case 'PENDING_MIRROR':
    case 'PENDING_MATCHUP':
      return 'Matchup Needed';
    case 'COUNTER_PROPOSED':
      return 'Counter-Edit Sent';
    case 'LINEUP_LOCKED':
      return 'Lineup Locked';
    case 'SCHEDULE_PROPOSED':
      return 'Schedule Proposed';
    case 'SCHEDULED':
      return 'Scheduled';
    case 'IN_PROGRESS':
      return 'Live Match Day';
    case 'SCORECARD_PENDING':
      return 'Confirm Scorecard';
    case 'COMPLETED':
      return 'Completed';
    case 'DECLINED':
      return 'Declined';
    case 'CANCELLED':
      return 'Cancelled';
    default:
      return rawStatus;
  }
}

Color _challengeStatusBorderColor(String rawStatus) {
  switch (rawStatus.toUpperCase()) {
    case 'PENDING_MIRROR':
    case 'PENDING_MATCHUP':
    case 'COUNTER_PROPOSED':
    case 'SCHEDULE_PROPOSED':
    case 'SCORECARD_PENDING':
      return _kCwGoldOutline;
    case 'LINEUP_LOCKED':
    case 'SCHEDULED':
    case 'IN_PROGRESS':
    case 'COMPLETED':
      return const Color(0x99D4AF5A);
    case 'DECLINED':
    case 'CANCELLED':
      return _kCwCrimsonOutline;
    default:
      return _kCwSubtleBorder;
  }
}

String _formatScheduleLine(Map<String, dynamic> challenge) {
  final scheduledIso = _cleanStr(challenge['scheduledAt']) ??
      _cleanStr(challenge['proposedScheduledAt']);
  final venue = _cleanStr(challenge['venue']) ??
      _cleanStr(challenge['proposedVenue']);
  final city = _cleanStr(challenge['city']) ??
      _cleanStr(challenge['proposedCity']);

  String? datePart;
  if (scheduledIso != null) {
    final dt = DateTime.tryParse(scheduledIso)?.toLocal();
    if (dt != null) {
      const months = [
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
      ];
      final m = months[(dt.month - 1).clamp(0, 11)];
      final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
      final amPm = dt.hour >= 12 ? 'PM' : 'AM';
      final minStr = dt.minute.toString().padLeft(2, '0');
      datePart = '$m ${dt.day}, ${dt.year} • $hour12:$minStr $amPm';
    }
  }

  final locParts = <String>[
    if (venue != null) venue,
    if (city != null && (venue == null || !venue.toLowerCase().contains(city.toLowerCase())))
      city,
  ];
  final locStr = locParts.isEmpty ? null : locParts.join(', ');

  if (datePart != null && locStr != null) {
    return '$datePart • $locStr';
  }
  if (datePart != null) return datePart;
  if (locStr != null) return locStr;
  return 'Date & venue to be coordinated by captains';
}

// ============================================================================
// PART 3: 1-SCREEN CHALLENGE BUILDER (`CreateTeamChallengeScreen`)
// ============================================================================

class _NominatedBoutDraft {
  String athleteId;
  String athleteName;
  String athleteStatsLine;
  String arm; // 'RIGHT' | 'LEFT'
  String weightCategory;

  _NominatedBoutDraft({
    required this.athleteId,
    required this.athleteName,
    required this.athleteStatsLine,
    required this.arm,
    required this.weightCategory,
  });
}

class CreateTeamChallengeScreen extends ConsumerStatefulWidget {
  final String? challengerTeamId;
  final String? initialOpponentTeamId;
  final Map<String, dynamic>? initialOpponentTeam;

  const CreateTeamChallengeScreen({
    super.key,
    this.challengerTeamId,
    this.initialOpponentTeamId,
    this.initialOpponentTeam,
  });

  @override
  ConsumerState<CreateTeamChallengeScreen> createState() =>
      _CreateTeamChallengeScreenState();
}

class _CreateTeamChallengeScreenState
    extends ConsumerState<CreateTeamChallengeScreen> {
  String? _selectedChallengerTeamId;
  Map<String, dynamic>? _selectedOpponentTeam;
  String _mode = 'FRIENDLY'; // 'FRIENDLY' | 'OFFICIAL_RATED'
  Map<String, dynamic>? _selectedReferee;
  final List<_NominatedBoutDraft> _bouts = <_NominatedBoutDraft>[];

  DateTime? _proposedDate;
  TimeOfDay? _proposedTime;
  final TextEditingController _venueController = TextEditingController();
  final TextEditingController _cityController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _selectedChallengerTeamId = _cleanStr(widget.challengerTeamId);
    if (widget.initialOpponentTeam != null &&
        widget.initialOpponentTeam!.isNotEmpty) {
      _selectedOpponentTeam = Map<String, dynamic>.from(widget.initialOpponentTeam!);
    }
  }

  @override
  void dispose() {
    _venueController.dispose();
    _cityController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _openOpponentTeamPicker(String challengerTeamId) async {
    HapticFeedback.lightImpact();
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: AppTheme.overlayG6Barrier,
      builder: (ctx) => _OpponentTeamPickerSheet(
        excludeTeamId: challengerTeamId,
        initialSelectedId: _selectedOpponentTeam?['id']?.toString(),
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedOpponentTeam = picked;
        // Clear referee if they belong to the newly picked opponent team
        _selectedReferee = null;
      });
    }
  }

  Future<void> _openCertifiedRefereePicker(String challengerTeamId) async {
    HapticFeedback.lightImpact();
    final opponentId = _selectedOpponentTeam?['id']?.toString() ??
        _cleanStr(widget.initialOpponentTeamId);
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: AppTheme.overlayG6Barrier,
      builder: (ctx) => CertifiedRefereePickerSheet(
        challengerTeamId: challengerTeamId,
        opponentTeamId: opponentId,
        initialSelectedUserId: _selectedReferee?['userId']?.toString(),
      ),
    );
    if (picked != null && mounted) {
      setState(() => _selectedReferee = picked);
    }
  }

  Future<void> _openAddBoutSheet(List<Map<String, dynamic>> rosterMembers) async {
    HapticFeedback.lightImpact();
    if (rosterMembers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text('Add at least one athlete to your team roster first.'),
          backgroundColor: AppTheme.warning,
        ),
      );
      return;
    }

    final draft = await showModalBottomSheet<_NominatedBoutDraft>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: AppTheme.overlayG6Barrier,
      builder: (ctx) => _AddBoutModalSheet(
        rosterMembers: rosterMembers,
        nextBoutNumber: _bouts.length + 1,
      ),
    );

    if (draft != null && mounted) {
      setState(() => _bouts.add(draft));
    }
  }

  Future<void> _pickProposedDateTime() async {
    HapticFeedback.selectionClick();
    final now = DateTime.now();
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: _proposedDate ?? now.add(const Duration(days: 3)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
      barrierColor: AppTheme.overlayG6Barrier,
      builder: (context, child) => Theme(
        data: ThemeData.dark().copyWith(
          colorScheme: const ColorScheme.dark(
            primary: AppTheme.goldPrimary,
            surface: AppTheme.overlayG6Surface,
            onSurface: AppTheme.textPure,
          ),
        ),
        child: child!,
      ),
    );
    if (pickedDate == null || !mounted) return;

    final pickedTime = await showTimePicker(
      context: context,
      initialTime: _proposedTime ?? const TimeOfDay(hour: 18, minute: 0),
      barrierColor: AppTheme.overlayG6Barrier,
      builder: (context, child) => Theme(
        data: ThemeData.dark().copyWith(
          colorScheme: const ColorScheme.dark(
            primary: AppTheme.goldPrimary,
            surface: AppTheme.overlayG6Surface,
            onSurface: AppTheme.textPure,
          ),
        ),
        child: child!,
      ),
    );
    if (!mounted) return;
    setState(() {
      _proposedDate = pickedDate;
      _proposedTime = pickedTime ?? const TimeOfDay(hour: 18, minute: 0);
    });
  }

  Future<void> _pinVenueOnMap() async {
    HapticFeedback.lightImpact();
    final picked = await ArmSphereLocationPicker.show(
      context,
      title: 'Pin Club War Venue',
      initialLabel: _venueController.text.trim().isNotEmpty
          ? _venueController.text.trim()
          : _cityController.text.trim(),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (_venueController.text.trim().isEmpty &&
          picked.formattedAddress.trim().isNotEmpty) {
        _venueController.text = picked.formattedAddress.trim();
      }
      if (picked.city.trim().isNotEmpty) {
        _cityController.text = picked.city.trim();
      }
    });
  }

  Future<void> _submitChallenge(String challengerTeamId) async {
    if (_submitting) return;
    final opponentId = _selectedOpponentTeam?['id']?.toString() ??
        _cleanStr(widget.initialOpponentTeamId);
    if (opponentId == null || opponentId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text('Select a rival team to challenge.'),
          backgroundColor: AppTheme.warning,
        ),
      );
      return;
    }
    if (opponentId == challengerTeamId) {
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text('Choose a different rival team to challenge.'),
          backgroundColor: AppTheme.error,
        ),
      );
      return;
    }
    if (_bouts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text('Add at least one bout to your lineup (+ Add Bout).'),
          backgroundColor: AppTheme.warning,
        ),
      );
      return;
    }
    if (_mode == 'OFFICIAL_RATED' && _selectedReferee == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text(
            'Official Rated Club Wars require inviting an organization-certified referee.',
          ),
          backgroundColor: AppTheme.warning,
        ),
      );
      return;
    }

    String? proposedIso;
    if (_proposedDate != null) {
      final t = _proposedTime ?? const TimeOfDay(hour: 18, minute: 0);
      final combined = DateTime(
        _proposedDate!.year,
        _proposedDate!.month,
        _proposedDate!.day,
        t.hour,
        t.minute,
      );
      proposedIso = combined.toUtc().toIso8601String();
    }

    final payload = <String, dynamic>{
      'challengerTeamId': challengerTeamId,
      'opponentTeamId': opponentId,
      'mode': _mode,
      if (_selectedReferee != null &&
          _cleanStr(_selectedReferee!['userId']) != null)
        'refereeUserId': _selectedReferee!['userId'].toString(),
      if (proposedIso != null) 'proposedScheduledAt': proposedIso,
      if (_venueController.text.trim().isNotEmpty)
        'proposedVenue': _venueController.text.trim(),
      if (_cityController.text.trim().isNotEmpty)
        'proposedCity': _cityController.text.trim(),
      if (_notesController.text.trim().isNotEmpty)
        'notes': _notesController.text.trim(),
      'bouts': [
        for (int i = 0; i < _bouts.length; i++)
          {
            'boutOrder': i + 1,
            'challengerAthleteId': _bouts[i].athleteId,
            'arm': _bouts[i].arm,
            'weightCategory': _bouts[i].weightCategory,
          },
      ],
    };

    setState(() => _submitting = true);
    try {
      final created = await ref
          .read(socialRepositoryProvider)
          .createTeamChallenge(payload);
      final newId = _cleanStr(created['id']);
      ref.invalidate(teamChallengesProvider(challengerTeamId));
      ref.invalidate(teamChallengesProvider(opponentId));
      ref.invalidate(notificationProvider);

      if (mounted) {
        HapticFeedback.mediumImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: const Text('Club War challenge sent! Fight card created.'),
            backgroundColor: AppTheme.success,
          ),
        );
        if (newId != null && newId.isNotEmpty) {
          context.replace('/team-challenges/$newId');
        } else {
          context.pop();
        }
      }
    } on ApiException catch (e) {
      if (mounted) {
        HapticFeedback.heavyImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(e.detail),
            backgroundColor: AppTheme.error,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        HapticFeedback.heavyImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(AppErrorFormatter.format(e)),
            backgroundColor: AppTheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final myTeamsAsync = ref.watch(myTeamsProvider);
    final myProfileAsync = ref.watch(athleteProfileProvider);
    final myAthleteId = _cleanStr(myProfileAsync.valueOrNull?['id']);

    // Resolve effective challengerTeamId (either passed in or first team user captains)
    String? effectiveChallengerId = _selectedChallengerTeamId;
    final myTeams = myTeamsAsync.valueOrNull ?? const <Map<String, dynamic>>[];
    final captainTeams = myTeams.where((t) {
      final role = _cleanStr(t['myRole'])?.toUpperCase() ??
          _cleanStr(t['role'])?.toUpperCase();
      if (role == 'CAPTAIN') return true;
      if (myAthleteId != null &&
          _cleanStr(t['captainId']) == myAthleteId) {
        return true;
      }
      return false;
    }).toList();

    if ((effectiveChallengerId == null || effectiveChallengerId.isEmpty) &&
        captainTeams.isNotEmpty) {
      effectiveChallengerId = _cleanStr(captainTeams.first['id']);
    }

    // If initialOpponentTeamId was passed without map, load its team details
    final initialOppId = _cleanStr(widget.initialOpponentTeamId);
    final opponentPreloadedAsync = (initialOppId != null &&
            _selectedOpponentTeam == null)
        ? ref.watch(teamProvider(initialOppId))
        : null;
    final effectiveOpponent = _selectedOpponentTeam ??
        opponentPreloadedAsync?.valueOrNull;

    final challengerTeamAsync = (effectiveChallengerId != null &&
            effectiveChallengerId.isNotEmpty)
        ? ref.watch(teamProvider(effectiveChallengerId))
        : null;

    return Scaffold(
      backgroundColor: AppTheme.voidBackground,
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        flexibleSpace: const CrystalHeaderStageBar(
          domain: ArmSphereStageDomain.teams,
        ),
        leading: CrystalBackButton(
          fallbackRoute: effectiveChallengerId != null
              ? '/teams/$effectiveChallengerId'
              : '/teams',
        ),
        title: const Text(
          'Create Team Challenge',
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontWeight: FontWeight.bold,
            color: AppTheme.textPure,
          ),
        ),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          const CrystalStageBackdrop(domain: ArmSphereStageDomain.teams),
          if (effectiveChallengerId == null || effectiveChallengerId.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(AppTheme.space24),
                child: ElevatedActionCard(
                  backgroundColor: _kCwCardObsidianScrim,
                  borderColor: _kCwSubtleBorder,
                  padding: const EdgeInsets.all(AppTheme.space20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.shield_outlined,
                        color: AppTheme.goldPrimary,
                        size: 36,
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Captain Role Required',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.textPure,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'You must be a Captain of a team to issue a Club War challenge.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          color: AppTheme.textSecondary,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          backgroundColor: const Color(0xCC18150E),
                          foregroundColor: AppTheme.textPure,
                          side: const BorderSide(color: _kCwGoldOutline, width: 1.2),
                        ),
                        onPressed: () => context.push('/teams/create'),
                        icon: const Icon(
                          Icons.add_moderator_outlined,
                          size: 16,
                          color: AppTheme.goldPrimary,
                        ),
                        label: const Text('Create a Team'),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else
            challengerTeamAsync!.when(
              loading: () => ListView(
                padding: const EdgeInsets.all(AppTheme.space16),
                children: const [
                  SkeletonPlaceholder(height: 110, borderRadius: AppTheme.radiusMedium),
                  SizedBox(height: AppTheme.space12),
                  SkeletonPlaceholder(height: 120, borderRadius: AppTheme.radiusMedium),
                  SizedBox(height: AppTheme.space12),
                  SkeletonPlaceholder(height: 160, borderRadius: AppTheme.radiusMedium),
                ],
              ),
              error: (err, _) => AppErrorView(
                error: err,
                title: 'Could not load team roster',
                onRetry: () => ref.invalidate(teamProvider(effectiveChallengerId!)),
              ),
              data: (challengerTeam) {
                final challengerName =
                    _cleanStr(challengerTeam['name']) ?? 'Your Team';
                final rawMembers =
                    (challengerTeam['members'] as List?) ?? const [];
                final rosterMembers = rawMembers
                    .whereType<Map>()
                    .map((m) => Map<String, dynamic>.from(m))
                    .toList();

                // auto-seed first bout if empty and roster has at least 1 athlete?
                // No, let captain explicitly tap `+ Add Bout` or show a crisp prompt.

                return Column(
                  children: [
                    Expanded(
                      child: ListView(
                        padding: EdgeInsets.fromLTRB(
                          AppTheme.space16,
                          AppTheme.space12,
                          AppTheme.space16,
                          AppTheme.space24,
                        ),
                        children: [
                          // If user captains multiple teams & no explicit challengerTeamId was locked, allow switching
                          if (captainTeams.length > 1 &&
                              widget.challengerTeamId == null) ...[
                            _buildChallengerTeamSwitchCard(
                              captainTeams: captainTeams,
                              selectedId: effectiveChallengerId!,
                            ),
                            const SizedBox(height: AppTheme.space12),
                          ],

                          // 1. OPPONENT TEAM SELECTOR CARD
                          _buildOpponentSelectorCard(
                            challengerTeamId: effectiveChallengerId!,
                            challengerName: challengerName,
                            opponentTeam: effectiveOpponent,
                          ),
                          const SizedBox(height: AppTheme.space16),

                          // 2. CHALLENGE MODE SWITCH (WARM OBSIDIAN/GOLD TOGGLE)
                          _buildModeSelectorSection(
                            challengerTeamId: effectiveChallengerId,
                          ),
                          const SizedBox(height: AppTheme.space16),

                          // 3. UNLIMITED LINEUP NOMINATION (+ ADD BOUT)
                          _buildLineupNominationSection(
                            rosterMembers: rosterMembers,
                          ),
                          const SizedBox(height: AppTheme.space16),

                          // 4. OPTIONAL DATE, VENUE & CAPTAIN NOTES
                          _buildScheduleAndNotesSection(),
                        ],
                      ),
                    ),

                    // STICKY BOTTOM PRIMARY CTA
                    Container(
                      padding: EdgeInsets.fromLTRB(
                        AppTheme.space16,
                        AppTheme.space12,
                        AppTheme.space16,
                        MediaQuery.paddingOf(context).bottom + AppTheme.space12,
                      ),
                      decoration: const BoxDecoration(
                        color: AppTheme.overlayG6Surface,
                        border: Border(
                          top: BorderSide(color: AppTheme.overlayG6Border, width: 1.0),
                        ),
                      ),
                      child: SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: OutlinedButton.icon(
                          key: const ValueKey('club_war_send_challenge_cta'),
                          style: OutlinedButton.styleFrom(
                            backgroundColor: const Color(0xCC18150E),
                            foregroundColor: AppTheme.textPure,
                            side: const BorderSide(color: _kCwGoldOutline, width: 1.3),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: _submitting
                              ? null
                              : () => _submitChallenge(effectiveChallengerId!),
                          icon: _submitting
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: AppTheme.goldPrimary,
                                  ),
                                )
                              : const Icon(
                                  Icons.shield_rounded,
                                  color: AppTheme.goldPrimary,
                                  size: 19,
                                ),
                          label: Text(
                            _submitting
                                ? 'Sending Challenge...'
                                : 'Send Challenge (${_bouts.length} ${_bouts.length == 1 ? 'Bout' : 'Bouts'})',
                            style: const TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.w700,
                              fontSize: 14,
                              letterSpacing: 0.4,
                            ),
                          ),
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

  Widget _buildChallengerTeamSwitchCard({
    required List<Map<String, dynamic>> captainTeams,
    required String selectedId,
  }) {
    return ElevatedActionCard(
      backgroundColor: _kCwCardObsidianScrim,
      borderColor: _kCwSubtleBorder,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          const Icon(Icons.shield_outlined, size: 16, color: AppTheme.goldPrimary),
          const SizedBox(width: 8),
          const Text(
            'Your Team:',
            style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: selectedId,
                dropdownColor: AppTheme.overlayG6Surface,
                isDense: true,
                style: const TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.bold,
                  fontSize: 13.5,
                  color: AppTheme.textPure,
                ),
                items: captainTeams
                    .map(
                      (t) => DropdownMenuItem<String>(
                        value: t['id'].toString(),
                        child: Text(_cleanStr(t['name']) ?? 'Team'),
                      ),
                    )
                    .toList(),
                onChanged: (nextId) {
                  if (nextId != null && nextId != _selectedChallengerTeamId) {
                    setState(() {
                      _selectedChallengerTeamId = nextId;
                      _bouts.clear();
                      _selectedReferee = null;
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

  Widget _buildOpponentSelectorCard({
    required String challengerTeamId,
    required String challengerName,
    required Map<String, dynamic>? opponentTeam,
  }) {
    final opponentName = _cleanStr(opponentTeam?['name']);
    final opponentCity =
        _cleanStr(opponentTeam?['city']) ?? _cleanStr(opponentTeam?['region']);
    final opponentMembers = _toInt(opponentTeam?['memberCount'], fallback: 0);

    return ElevatedActionCard(
      backgroundColor: _kCwHeaderObsidianScrim,
      borderColor: opponentName != null ? _kCwGoldOutline : _kCwSubtleBorder,
      padding: const EdgeInsets.all(AppTheme.space16),
      onTap: () => _openOpponentTeamPicker(challengerTeamId),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'MATCHUP TEAMS',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 11.5,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.0,
                  color: AppTheme.goldLight,
                ),
              ),
              Text(
                opponentName != null ? 'Change Opponent' : 'Select Opponent',
                style: const TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.goldPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'CHALLENGER',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.7,
                        color: AppTheme.textMuted,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      challengerName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 15.5,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.textPure,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 10),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: _kCwGoldFill,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: _kCwGoldOutline, width: 1.0),
                ),
                child: const Text(
                  'VS',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    color: AppTheme.goldLight,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    const Text(
                      'OPPONENT',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.7,
                        color: AppTheme.textMuted,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      opponentName ?? '+ Tap to Select Team',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: opponentName != null
                            ? AppTheme.textPure
                            : AppTheme.goldPrimary,
                      ),
                    ),
                    if (opponentName != null &&
                        (opponentCity != null || opponentMembers > 0)) ...[
                      const SizedBox(height: 2),
                      Text(
                        [
                          if (opponentCity != null) opponentCity,
                          if (opponentMembers > 0) '$opponentMembers athletes',
                        ].join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildModeSelectorSection({required String challengerTeamId}) {
    final isOfficial = _mode == 'OFFICIAL_RATED';
    final refName = _cleanStr(_selectedReferee?['displayName']) ??
        _cleanStr(_selectedReferee?['fullName']);
    final refOrg = _cleanStr(_selectedReferee?['organizationName']) ??
        _cleanStr(_selectedReferee?['issuingOrganizationName']) ??
        'Certified Official';

    return ElevatedActionCard(
      backgroundColor: _kCwCardObsidianScrim,
      borderColor: _kCwSubtleBorder,
      padding: const EdgeInsets.all(AppTheme.space16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'CHALLENGE MODE',
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 11.5,
              fontWeight: FontWeight.bold,
              letterSpacing: 1.0,
              color: AppTheme.goldLight,
            ),
          ),
          const SizedBox(height: 10),
          _ModeChoiceTile(
            title: 'Friendly Club War',
            subtitle:
                'Club score & bragging rights • Referee optional • No ELO change',
            icon: Icons.handshake_outlined,
            isSelected: !isOfficial,
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _mode = 'FRIENDLY');
            },
          ),
          const SizedBox(height: 8),
          _ModeChoiceTile(
            title: 'Official Rated War',
            subtitle:
                'Individual ELO & Team Record • Certified Referee required',
            icon: Icons.verified_outlined,
            isSelected: isOfficial,
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _mode = 'OFFICIAL_RATED');
            },
          ),
          if (isOfficial || _selectedReferee != null) ...[
            const SizedBox(height: 12),
            const Divider(height: 1, color: Color(0x22FFFFFF)),
            const SizedBox(height: 12),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _openCertifiedRefereePicker(challengerTeamId),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                decoration: BoxDecoration(
                  color: _selectedReferee != null
                      ? _kCwGoldFill
                      : const Color(0x14FFFFFF),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: _selectedReferee != null
                        ? _kCwGoldOutline
                        : _kCwSubtleBorder,
                    width: 1.0,
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.gavel_rounded,
                      size: 18,
                      color: AppTheme.goldPrimary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            refName ?? 'Invite Certified Referee *',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.bold,
                              fontSize: 13.5,
                              color: refName != null
                                  ? AppTheme.textPure
                                  : AppTheme.goldPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            refName != null
                                ? refOrg
                                : 'Select an active organization-certified official',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_selectedReferee != null)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: AppTheme.textSecondary,
                        ),
                        onPressed: () => setState(() => _selectedReferee = null),
                      )
                    else
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: AppTheme.goldPrimary,
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLineupNominationSection({
    required List<Map<String, dynamic>> rosterMembers,
  }) {
    return ElevatedActionCard(
      backgroundColor: _kCwCardObsidianScrim,
      borderColor: _kCwSubtleBorder,
      padding: const EdgeInsets.all(AppTheme.space16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Text(
                    'FIGHT CARD LINEUP',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.0,
                      color: AppTheme.goldLight,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: _kCwGoldFill,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: _kCwGoldOutline, width: 1.0),
                    ),
                    child: Text(
                      '${_bouts.length}',
                      style: const TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.goldLight,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
              InkWell(
                key: const ValueKey('club_war_add_bout_button'),
                borderRadius: BorderRadius.circular(999),
                onTap: () => _openAddBoutSheet(rosterMembers),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xCC18150E),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: _kCwGoldOutline, width: 1.0),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.add_rounded, size: 15, color: AppTheme.goldPrimary),
                      SizedBox(width: 4),
                      Text(
                        '+ Add Bout',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPure,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Nominate your pullers, arm, and weight category. The opposing captain will mirror-match each slot.',
            style: TextStyle(fontSize: 12, color: AppTheme.textSecondary, height: 1.35),
          ),
          const SizedBox(height: 12),
          if (_bouts.isEmpty)
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _openAddBoutSheet(rosterMembers),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
                decoration: BoxDecoration(
                  color: const Color(0x12FFFFFF),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _kCwGoldOutline, width: 1.0),
                ),
                child: const Column(
                  children: [
                    Icon(
                      Icons.person_add_alt_1_rounded,
                      color: AppTheme.goldPrimary,
                      size: 24,
                    ),
                    SizedBox(height: 6),
                    Text(
                      'Tap + Add Bout to nominate your first puller',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPure,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Add as many bouts as your club wants (1, 3, 5, 8, 12+)',
                      style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                    ),
                  ],
                ),
              ),
            )
          else
            Column(
              children: [
                for (int i = 0; i < _bouts.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0x14FFFFFF),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: _kCwSubtleBorder, width: 1.0),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: _kCwGoldFill,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: _kCwGoldOutline, width: 1.0),
                            ),
                            child: Text(
                              '#${i + 1}',
                              style: const TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.goldLight,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${_bouts[i].weightCategory} • ${_formatBoutArmLabel(_bouts[i].arm)}',
                                  style: const TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.goldLight,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _bouts[i].athleteName,
                                  style: const TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                    color: AppTheme.textPure,
                                  ),
                                ),
                                Text(
                                  _bouts[i].athleteStatsLine,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (i > 0)
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Move Up',
                              icon: const Icon(
                                Icons.keyboard_arrow_up_rounded,
                                size: 19,
                                color: AppTheme.textSecondary,
                              ),
                              onPressed: () {
                                setState(() {
                                  final item = _bouts.removeAt(i);
                                  _bouts.insert(i - 1, item);
                                });
                              },
                            ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            tooltip: 'Remove Bout',
                            icon: const Icon(
                              Icons.close_rounded,
                              size: 18,
                              color: AppTheme.crimson,
                            ),
                            onPressed: () {
                              HapticFeedback.lightImpact();
                              setState(() => _bouts.removeAt(i));
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildScheduleAndNotesSection() {
    String scheduleLabel = 'Optional — propose date & time now or coordinate later';
    if (_proposedDate != null) {
      final t = _proposedTime ?? const TimeOfDay(hour: 18, minute: 0);
      final dt = DateTime(
        _proposedDate!.year,
        _proposedDate!.month,
        _proposedDate!.day,
        t.hour,
        t.minute,
      );
      scheduleLabel =
          '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} at ${t.format(context)}';
    }

    return ElevatedActionCard(
      backgroundColor: _kCwCardObsidianScrim,
      borderColor: _kCwSubtleBorder,
      padding: const EdgeInsets.all(AppTheme.space16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'PROPOSED SCHEDULE & VENUE (OPTIONAL)',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 11.5,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.0,
                  color: AppTheme.goldLight,
                ),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                ),
                onPressed: _pinVenueOnMap,
                icon: const Icon(
                  Icons.place_outlined,
                  size: 15,
                  color: AppTheme.goldPrimary,
                ),
                label: const Text(
                  'Pin on Map',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.goldPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: _pickProposedDateTime,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0x12FFFFFF),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _kCwSubtleBorder, width: 1.0),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.event_outlined,
                    size: 18,
                    color: AppTheme.goldPrimary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      scheduleLabel,
                      style: TextStyle(
                        fontSize: 13,
                        color: _proposedDate != null
                            ? AppTheme.textPure
                            : AppTheme.textSecondary,
                      ),
                    ),
                  ),
                  if (_proposedDate != null)
                    GestureDetector(
                      onTap: () => setState(() {
                        _proposedDate = null;
                        _proposedTime = null;
                      }),
                      child: const Icon(
                        Icons.clear_rounded,
                        size: 17,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _venueController,
            onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
            style: const TextStyle(color: AppTheme.textPrimary, fontSize: 13.5),
            decoration: CrystalModalSheet.inputDecoration(
              labelText: 'Proposed Table / Club Venue',
              hintText: 'e.g. Lahore Iron Table Club',
              prefixIcon: Icons.location_on_outlined,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _notesController,
            onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
            maxLines: 2,
            style: const TextStyle(color: AppTheme.textPrimary, fontSize: 13.5),
            decoration: CrystalModalSheet.inputDecoration(
              labelText: 'Captain Note (optional)',
              hintText: 'Best of 5 per bout, straps ready...',
              prefixIcon: Icons.notes_rounded,
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeChoiceTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  const _ModeChoiceTile({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isSelected ? _kCwGoldFill : const Color(0x12FFFFFF),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? _kCwGoldOutline : _kCwSubtleBorder,
            width: isSelected ? 1.3 : 1.0,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 20,
              color: isSelected ? AppTheme.goldPrimary : AppTheme.textSecondary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: isSelected ? AppTheme.textPure : AppTheme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppTheme.textSecondary,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
            Icon(
              isSelected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              size: 19,
              color: isSelected ? AppTheme.goldPrimary : AppTheme.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// OPAQUE G6 MODAL: OPPONENT TEAM PICKER SHEET
// ============================================================================
class _OpponentTeamPickerSheet extends ConsumerStatefulWidget {
  final String excludeTeamId;
  final String? initialSelectedId;

  const _OpponentTeamPickerSheet({
    required this.excludeTeamId,
    this.initialSelectedId,
  });

  @override
  ConsumerState<_OpponentTeamPickerSheet> createState() =>
      _OpponentTeamPickerSheetState();
}

class _OpponentTeamPickerSheetState
    extends ConsumerState<_OpponentTeamPickerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _debounce;
  String _query = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onChanged(String val) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 220), () {
      if (mounted) setState(() => _query = val.trim());
    });
  }

  @override
  Widget build(BuildContext context) {
    final teamsAsync = ref.watch(exploreTeamsProvider(_query));

    return CrystalModalSheet(
      title: 'Select Rival Team',
      subtitle: 'Search active ArmSphere teams & clubs',
      headerIcon: Icons.groups_outlined,
      useObsidianGoldPrimary: true,
      secondaryActionLabel: 'Close',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _searchCtrl,
            autofocus: true,
            onTapOutside: (_) => CrystalModalSheet.unfocusActiveInput(context),
            style: const TextStyle(color: AppTheme.textPrimary),
            decoration: CrystalModalSheet.inputDecoration(
              labelText: 'Search Teams',
              hintText: 'Search by team name, city, or club...',
              prefixIcon: Icons.search_rounded,
            ),
            onChanged: _onChanged,
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 290,
            child: teamsAsync.when(
              loading: () => const Center(
                child: CircularProgressIndicator(color: AppTheme.goldPrimary),
              ),
              error: (err, _) => Center(
                child: Text(
                  AppErrorFormatter.format(err),
                  style: const TextStyle(color: AppTheme.error, fontSize: 12.5),
                ),
              ),
              data: (teams) {
                final filtered = teams
                    .where((t) => t['id']?.toString() != widget.excludeTeamId)
                    .toList();
                if (filtered.isEmpty) {
                  return const Center(
                    child: Text(
                      'No rival teams found matching your search.',
                      style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                    ),
                  );
                }
                return ListView.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (ctx, idx) {
                    final team = filtered[idx];
                    final id = team['id']?.toString() ?? '';
                    final name = _cleanStr(team['name']) ?? 'Team';
                    final city =
                        _cleanStr(team['city']) ?? _cleanStr(team['region']);
                    final memberCount = _toInt(team['memberCount'], fallback: 0);
                    final wins = _toInt(team['wins'], fallback: 0);
                    final losses = _toInt(team['losses'], fallback: 0);
                    final isSelected = id == widget.initialSelectedId;

                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        Navigator.of(context).pop(team);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? _kCwGoldFill
                              : const Color(0x14FFFFFF),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isSelected
                                ? _kCwGoldOutline
                                : _kCwSubtleBorder,
                            width: 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: const Color(0xFF090C12),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: _kCwSubtleBorder,
                                  width: 1.0,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: ArmSphereImage(
                                imageUrl: _cleanStr(team['avatarUrl']),
                                assetPath: ArmSphereAssets.teamCrestDefault,
                                width: 40,
                                height: 40,
                                fit: BoxFit.cover,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    name,
                                    style: const TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                      color: AppTheme.textPure,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    [
                                      if (city != null) city,
                                      '$memberCount ${memberCount == 1 ? 'Athlete' : 'Athletes'}',
                                      '${wins}W - ${losses}L',
                                    ].join(' • '),
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: AppTheme.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.chevron_right_rounded,
                              color: AppTheme.goldPrimary,
                              size: 18,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// OPAQUE G6 MODAL: REAL ORGANIZATION-CERTIFIED REFEREE PICKER SHEET
// ============================================================================
class CertifiedRefereePickerSheet extends ConsumerStatefulWidget {
  final String? challengeId;
  final String? challengerTeamId;
  final String? opponentTeamId;
  final String? initialSelectedUserId;

  const CertifiedRefereePickerSheet({
    super.key,
    this.challengeId,
    this.challengerTeamId,
    this.opponentTeamId,
    this.initialSelectedUserId,
  });

  @override
  ConsumerState<CertifiedRefereePickerSheet> createState() =>
      _CertifiedRefereePickerSheetState();
}

class _CertifiedRefereePickerSheetState
    extends ConsumerState<CertifiedRefereePickerSheet> {
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _debounce;
  String _query = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onChanged(String val) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 220), () {
      if (mounted) setState(() => _query = val.trim());
    });
  }

  @override
  Widget build(BuildContext context) {
    final refsAsync = ref.watch(
      certifiedRefereesProvider((
        query: _query,
        challengeId: widget.challengeId,
        challengerTeamId: widget.challengerTeamId,
        opponentTeamId: widget.opponentTeamId,
      )),
    );

    return CrystalModalSheet(
      title: 'Invite Certified Referee',
      subtitle: 'Active organization-certified officials (neutral to both teams)',
      headerIcon: Icons.gavel_rounded,
      useObsidianGoldPrimary: true,
      secondaryActionLabel: 'Close',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _searchCtrl,
            autofocus: true,
            onTapOutside: (_) => CrystalModalSheet.unfocusActiveInput(context),
            style: const TextStyle(color: AppTheme.textPrimary),
            decoration: CrystalModalSheet.inputDecoration(
              labelText: 'Search Certified Referees',
              hintText: 'Search by official name or organization...',
              prefixIcon: Icons.search_rounded,
            ),
            onChanged: _onChanged,
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 280,
            child: refsAsync.when(
              loading: () => const Center(
                child: CircularProgressIndicator(color: AppTheme.goldPrimary),
              ),
              error: (err, _) => Center(
                child: Text(
                  AppErrorFormatter.format(err),
                  style: const TextStyle(color: AppTheme.error, fontSize: 12.5),
                ),
              ),
              data: (referees) {
                if (referees.isEmpty) {
                  return const Center(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'No eligible organization-certified referees found matching your search.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppTheme.textSecondary,
                          fontSize: 12.5,
                          height: 1.4,
                        ),
                      ),
                    ),
                  );
                }
                return ListView.separated(
                  itemCount: referees.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (ctx, idx) {
                    final r = referees[idx];
                    final userId = _cleanStr(r['userId']) ?? '';
                    final name = _cleanStr(r['displayName']) ??
                        _cleanStr(r['fullName']) ??
                        'Certified Official';
                    final orgName = _cleanStr(r['organizationName']) ??
                        _cleanStr(r['issuingOrganizationName']) ??
                        'Sanctioning Organization';
                    final level = _cleanStr(r['certificationLevel']);
                    final city = _cleanStr(r['city']);
                    final isSelected = userId == widget.initialSelectedUserId;

                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        Navigator.of(context).pop(r);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? _kCwGoldFill
                              : const Color(0x14FFFFFF),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isSelected
                                ? _kCwGoldOutline
                                : _kCwSubtleBorder,
                            width: 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: _kCwGoldFill,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: _kCwGoldOutline,
                                  width: 1.0,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: const Icon(
                                Icons.verified_rounded,
                                size: 18,
                                color: AppTheme.goldPrimary,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    name,
                                    style: const TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13.5,
                                      color: AppTheme.textPure,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    [
                                      orgName,
                                      if (level != null) level,
                                      if (city != null) city,
                                    ].join(' • '),
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: AppTheme.goldLight,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.add_circle_outline_rounded,
                              color: AppTheme.goldPrimary,
                              size: 19,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// OPAQUE G6 MODAL: ADD BOUT NOMINATION SHEET
// ============================================================================
class _AddBoutModalSheet extends StatefulWidget {
  final List<Map<String, dynamic>> rosterMembers;
  final int nextBoutNumber;

  const _AddBoutModalSheet({
    required this.rosterMembers,
    required this.nextBoutNumber,
  });

  @override
  State<_AddBoutModalSheet> createState() => _AddBoutModalSheetState();
}

class _AddBoutModalSheetState extends State<_AddBoutModalSheet> {
  Map<String, dynamic>? _selectedAthlete;
  String _arm = 'RIGHT';
  String _weightCategory = '80kg';
  final TextEditingController _customWeightCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.rosterMembers.isNotEmpty) {
      _selectedAthlete = widget.rosterMembers.first;
      final athleteWc = _cleanStr(_selectedAthlete?['weightClass']);
      if (athleteWc != null && _kStandardWeightCategories.contains(athleteWc)) {
        _weightCategory = athleteWc;
      }
    }
  }

  @override
  void dispose() {
    _customWeightCtrl.dispose();
    super.dispose();
  }

  void _confirm() {
    final ath = _selectedAthlete;
    if (ath == null) return;
    final athleteId =
        _cleanStr(ath['athleteId']) ?? _cleanStr(ath['id']) ?? '';
    if (athleteId.isEmpty) return;
    final athleteName = _cleanStr(ath['displayName']) ??
        _cleanStr(ath['fullName']) ??
        'Athlete';
    final effectiveWeight = _customWeightCtrl.text.trim().isNotEmpty
        ? _customWeightCtrl.text.trim()
        : _weightCategory;

    Navigator.of(context).pop(
      _NominatedBoutDraft(
        athleteId: athleteId,
        athleteName: athleteName,
        athleteStatsLine: _formatAthleteEloForArm(ath, _arm),
        arm: _arm,
        weightCategory: effectiveWeight,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return CrystalModalSheet(
      title: 'Add Bout #${widget.nextBoutNumber}',
      subtitle: 'Pick your puller, arm, and weight class',
      headerIcon: Icons.sports_mma_outlined,
      useObsidianGoldPrimary: true,
      secondaryActionLabel: 'Cancel',
      primaryActionLabel: 'Add to Fight Card',
      primaryActionIcon: Icons.add_rounded,
      onPrimaryAction: _selectedAthlete != null ? _confirm : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            '1. SELECT YOUR ROSTER ATHLETE',
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 10.5,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.8,
              color: AppTheme.goldLight,
            ),
          ),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 170),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: widget.rosterMembers.length,
              separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (ctx, idx) {
                final m = widget.rosterMembers[idx];
                final mId = _cleanStr(m['athleteId']) ?? _cleanStr(m['id']) ?? '';
                final selId = _cleanStr(_selectedAthlete?['athleteId']) ??
                    _cleanStr(_selectedAthlete?['id']) ??
                    '';
                final isSelected = mId.isNotEmpty && mId == selId;
                final name = _cleanStr(m['displayName']) ??
                    _cleanStr(m['fullName']) ??
                    'Athlete';
                final stats = _formatAthleteEloForArm(m, _arm);

                return InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _selectedAthlete = m;
                      final wc = _cleanStr(m['weightClass']);
                      if (wc != null &&
                          _kStandardWeightCategories.contains(wc) &&
                          _customWeightCtrl.text.trim().isEmpty) {
                        _weightCategory = wc;
                      }
                    });
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? _kCwGoldFill
                          : const Color(0x14FFFFFF),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isSelected
                            ? _kCwGoldOutline
                            : _kCwSubtleBorder,
                        width: 1.0,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                style: const TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13.5,
                                  color: AppTheme.textPure,
                                ),
                              ),
                              Text(
                                stats,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          isSelected
                              ? Icons.check_circle_rounded
                              : Icons.radio_button_off_rounded,
                          size: 18,
                          color: isSelected
                              ? AppTheme.goldPrimary
                              : AppTheme.textMuted,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            '2. SELECT ARM',
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 10.5,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.8,
              color: AppTheme.goldLight,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _ArmChoiceButton(
                  label: 'Right Arm',
                  isSelected: _arm == 'RIGHT',
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _arm = 'RIGHT');
                  },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ArmChoiceButton(
                  label: 'Left Arm',
                  isSelected: _arm == 'LEFT',
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _arm = 'LEFT');
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            '3. WEIGHT CATEGORY',
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 10.5,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.8,
              color: AppTheme.goldLight,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final wc in _kStandardWeightCategories)
                GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _weightCategory = wc;
                      _customWeightCtrl.clear();
                    });
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: (_weightCategory == wc &&
                              _customWeightCtrl.text.trim().isEmpty)
                          ? _kCwGoldFill
                          : const Color(0x14FFFFFF),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: (_weightCategory == wc &&
                                _customWeightCtrl.text.trim().isEmpty)
                            ? _kCwGoldOutline
                            : _kCwSubtleBorder,
                        width: 1.0,
                      ),
                    ),
                    child: Text(
                      wc,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: (_weightCategory == wc &&
                                _customWeightCtrl.text.trim().isEmpty)
                            ? AppTheme.textPure
                            : AppTheme.textSecondary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _customWeightCtrl,
            onTapOutside: (_) => CrystalModalSheet.unfocusActiveInput(context),
            style: const TextStyle(color: AppTheme.textPrimary, fontSize: 13),
            decoration: CrystalModalSheet.inputDecoration(
              labelText: 'Or Custom Weight Class (optional)',
              hintText: 'e.g. 65kg, 115kg+, Masters 90kg',
              prefixIcon: Icons.monitor_weight_outlined,
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
    );
  }
}

class _ArmChoiceButton extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _ArmChoiceButton({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? _kCwGoldFill : const Color(0x14FFFFFF),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? _kCwGoldOutline : _kCwSubtleBorder,
            width: isSelected ? 1.2 : 1.0,
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 12.5,
            fontWeight: FontWeight.bold,
            color: isSelected ? AppTheme.textPure : AppTheme.textSecondary,
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// PART 4: THE FIGHT CARD SCREEN (`TeamChallengeDetailScreen`)
// ============================================================================

class TeamChallengeDetailScreen extends ConsumerStatefulWidget {
  final String challengeId;

  const TeamChallengeDetailScreen({
    super.key,
    required this.challengeId,
  });

  @override
  ConsumerState<TeamChallengeDetailScreen> createState() =>
      _TeamChallengeDetailScreenState();
}

class _TeamChallengeDetailScreenState
    extends ConsumerState<TeamChallengeDetailScreen> {
  bool _busy = false;
  // boutId -> selected opponentAthleteId during mirror-matching
  final Map<String, Map<String, dynamic>> _pendingMirrorAssignments =
      <String, Map<String, dynamic>>{};

  // Counter-edit mode state
  bool _isCounterEditMode = false;
  final Set<String> _droppedBoutIds = <String>{};
  final Map<String, String> _counterEditedArms = <String, String>{};
  final Map<String, String> _counterEditedWeights = <String, String>{};

  Future<void> _runMutation(
    Future<void> Function() action, {
    String? successMessage,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      ref.invalidate(teamChallengeDetailProvider(widget.challengeId));
      ref.invalidate(refereeClubWarAssignmentsProvider);
      ref.invalidate(myTeamsProvider);
      ref.invalidate(exploreTeamsProvider);
      ref.invalidate(notificationProvider);
      if (mounted && successMessage != null) {
        HapticFeedback.mediumImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(successMessage),
            backgroundColor: AppTheme.success,
          ),
        );
      }
    } on ApiException catch (e) {
      if (mounted) {
        HapticFeedback.heavyImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(e.detail),
            backgroundColor: AppTheme.error,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        HapticFeedback.heavyImpact();
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(AppErrorFormatter.format(e)),
            backgroundColor: AppTheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openAssignOpponentPullerSheet({
    required Map<String, dynamic> challenge,
    required Map<String, dynamic> bout,
    required bool assignForChallengerSide,
  }) async {
    HapticFeedback.lightImpact();
    final targetTeamId = assignForChallengerSide
        ? _cleanStr(challenge['challengerTeamId'])
        : _cleanStr(challenge['opponentTeamId']);
    if (targetTeamId == null || targetTeamId.isEmpty) return;

    final boutId = _cleanStr(bout['id']) ?? '';
    final arm = (_cleanStr(bout['arm']) ?? 'RIGHT').toUpperCase();
    final weightCat = _cleanStr(bout['weightCategory']) ?? 'Open';

    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: AppTheme.overlayG6Barrier,
      builder: (ctx) => _RosterPullerPickerSheet(
        teamId: targetTeamId,
        boutOrder: _toInt(bout['boutOrder'], fallback: 1),
        weightCategory: weightCat,
        arm: arm,
      ),
    );

    if (picked == null || !mounted) return;
    final pickedAthleteId =
        _cleanStr(picked['athleteId']) ?? _cleanStr(picked['id']) ?? '';
    if (pickedAthleteId.isEmpty) return;

    if (assignForChallengerSide) {
      // Counter-edit or challenger puller swap
      await _runMutation(
        () => ref.read(socialRepositoryProvider).counterEditLineup(
          widget.challengeId,
          updates: [
            {
              'boutId': boutId,
              'challengerAthleteId': pickedAthleteId,
            },
          ],
        ),
        successMessage: 'Puller updated on bout',
      );
    } else {
      setState(() {
        _pendingMirrorAssignments[boutId] = picked;
      });
    }
  }

  Future<void> _submitMirrorMatch(
    Map<String, dynamic> challenge,
    List<Map<String, dynamic>> activeBouts,
  ) async {
    final assignments = <Map<String, dynamic>>[];
    for (final bout in activeBouts) {
      final boutId = _cleanStr(bout['id']) ?? '';
      final localPick = _pendingMirrorAssignments[boutId];
      final existingOppId = _cleanStr(bout['opponentAthleteId']);
      final effectiveOppId = _cleanStr(localPick?['athleteId']) ??
          _cleanStr(localPick?['id']) ??
          existingOppId;
      if (effectiveOppId == null || effectiveOppId.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(
              'Assign a puller for Bout #${bout['boutOrder'] ?? 1} before locking the lineup.',
            ),
            backgroundColor: AppTheme.warning,
          ),
        );
        return;
      }
      assignments.add({
        'boutId': boutId,
        'opponentAthleteId': effectiveOppId,
      });
    }

    final hasProposedSchedule =
        _cleanStr(challenge['proposedScheduledAt']) != null ||
            _cleanStr(challenge['proposedVenue']) != null;

    await _runMutation(
      () async {
        await ref.read(socialRepositoryProvider).mirrorMatchLineup(
              widget.challengeId,
              assignments: assignments,
              acceptProposedSchedule: hasProposedSchedule,
            );
        _pendingMirrorAssignments.clear();
      },
      successMessage: hasProposedSchedule
          ? 'Lineup locked & schedule confirmed!'
          : 'Lineup mirror-matched & locked!',
    );
  }

  Future<void> _submitCounterEdit(List<Map<String, dynamic>> allBouts) async {
    final updates = <Map<String, dynamic>>[];
    for (final bout in allBouts) {
      final boutId = _cleanStr(bout['id']) ?? '';
      if (_droppedBoutIds.contains(boutId)) continue;
      final editedArm = _counterEditedArms[boutId];
      final editedWeight = _counterEditedWeights[boutId];
      final localOpp = _pendingMirrorAssignments[boutId];
      final localOppId =
          _cleanStr(localOpp?['athleteId']) ?? _cleanStr(localOpp?['id']);
      if (editedArm != null || editedWeight != null || localOppId != null) {
        updates.add({
          'boutId': boutId,
          if (editedArm != null) 'arm': editedArm,
          if (editedWeight != null) 'weightCategory': editedWeight,
          if (localOppId != null) 'opponentAthleteId': localOppId,
        });
      }
    }

    await _runMutation(
      () async {
        await ref.read(socialRepositoryProvider).counterEditLineup(
              widget.challengeId,
              dropBoutIds: _droppedBoutIds.toList(),
              updates: updates,
            );
        setState(() {
          _isCounterEditMode = false;
          _droppedBoutIds.clear();
          _counterEditedArms.clear();
          _counterEditedWeights.clear();
        });
      },
      successMessage: 'Counter-edit sent to opposing captain',
    );
  }

  Future<void> _approveCounterProposal(
    List<Map<String, dynamic>> activeBouts,
  ) async {
    final assignments = <Map<String, dynamic>>[];
    for (final bout in activeBouts) {
      final boutId = _cleanStr(bout['id']) ?? '';
      final localPick = _pendingMirrorAssignments[boutId];
      final existingOppId = _cleanStr(bout['opponentAthleteId']);
      final effectiveOppId = _cleanStr(localPick?['athleteId']) ??
          _cleanStr(localPick?['id']) ??
          existingOppId;
      if (effectiveOppId != null && effectiveOppId.isNotEmpty) {
        assignments.add({
          'boutId': boutId,
          'opponentAthleteId': effectiveOppId,
        });
      }
    }

    await _runMutation(
      () async {
        await ref.read(socialRepositoryProvider).approveCounterLineup(
              widget.challengeId,
              assignments: assignments,
            );
        _pendingMirrorAssignments.clear();
      },
      successMessage: 'Counter-edit approved & lineup locked!',
    );
  }

  Future<void> _openCaptainChat() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final res = await ref
          .read(socialRepositoryProvider)
          .openTeamChallengeCaptainChat(widget.challengeId);
      final convId = _cleanStr(res['conversationId']);
      final oppTeamName = _cleanStr(res['opposingTeamName']) ?? 'Opposing Captain';
      if (mounted && convId != null && convId.isNotEmpty) {
        context.push(
          '/messages/$convId',
          extra: {'recipientName': '$oppTeamName Captain'},
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(AppErrorFormatter.format(e)),
            backgroundColor: AppTheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openProposeScheduleSheet(Map<String, dynamic> challenge) async {
    HapticFeedback.lightImpact();
    final result = await showModalBottomSheet<Map<String, String>>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: AppTheme.overlayG6Barrier,
      builder: (ctx) => _ProposeScheduleSheet(challenge: challenge),
    );
    if (result == null || !mounted) return;
    await _runMutation(
      () => ref.read(socialRepositoryProvider).proposeTeamChallengeSchedule(
            widget.challengeId,
            scheduledAt: result['scheduledAt']!,
            venue: result['venue']!,
            city: result['city'],
          ),
      successMessage: 'Date & venue proposed to opposing captain',
    );
  }

  Future<void> _openInviteRefereeSheet(Map<String, dynamic> challenge) async {
    HapticFeedback.lightImpact();
    final picked = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: AppTheme.overlayG6Barrier,
      builder: (ctx) => CertifiedRefereePickerSheet(
        challengeId: widget.challengeId,
        challengerTeamId: _cleanStr(challenge['challengerTeamId']),
        opponentTeamId: _cleanStr(challenge['opponentTeamId']),
        initialSelectedUserId: _cleanStr(challenge['refereeUserId']),
      ),
    );
    final refUserId = _cleanStr(picked?['userId']);
    if (refUserId == null || !mounted) return;
    await _runMutation(
      () => ref
          .read(socialRepositoryProvider)
          .inviteCertifiedReferee(widget.challengeId, refUserId),
      successMessage: 'Referee invitation dispatched',
    );
  }

  Future<void> _openFriendlyScorecardSheet(
    Map<String, dynamic> challenge,
    List<Map<String, dynamic>> activeBouts,
  ) async {
    HapticFeedback.lightImpact();
    final results = await showModalBottomSheet<List<Map<String, dynamic>>>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: AppTheme.overlayG6Barrier,
      builder: (ctx) => _FriendlyScorecardSheet(
        challenge: challenge,
        bouts: activeBouts,
      ),
    );
    if (results == null || !mounted) return;
    await _runMutation(
      () => ref
          .read(socialRepositoryProvider)
          .submitFriendlyScorecard(widget.challengeId, results),
      successMessage: 'Scorecard submitted — awaiting opposing captain confirmation',
    );
  }

  @override
  Widget build(BuildContext context) {
    final challengeAsync =
        ref.watch(teamChallengeDetailProvider(widget.challengeId));
    final authUser = ref.watch(authProvider).userProfile;
    final currentUserId =
        _cleanStr(authUser?['id']) ?? _cleanStr(authUser?['userId']);

    return Scaffold(
      backgroundColor: AppTheme.voidBackground,
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        flexibleSpace: const CrystalHeaderStageBar(
          domain: ArmSphereStageDomain.teams,
        ),
        leading: const CrystalBackButton(fallbackRoute: '/teams'),
        title: const Text(
          'Club War Fight Card',
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontWeight: FontWeight.bold,
            color: AppTheme.textPure,
          ),
        ),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          const CrystalStageBackdrop(domain: ArmSphereStageDomain.teams),
          challengeAsync.when(
            loading: () => ListView(
              padding: const EdgeInsets.all(AppTheme.space16),
              children: const [
                SkeletonPlaceholder(height: 156, borderRadius: AppTheme.radiusMedium),
                SizedBox(height: AppTheme.space16),
                SkeletonPlaceholder(height: 82, borderRadius: AppTheme.radiusMedium),
                SizedBox(height: AppTheme.space12),
                SkeletonPlaceholder(height: 82, borderRadius: AppTheme.radiusMedium),
              ],
            ),
            error: (err, _) => AppErrorView(
              error: err,
              title: 'Could not load fight card',
              onRetry: () => ref
                  .invalidate(teamChallengeDetailProvider(widget.challengeId)),
              onSecondaryAction: () => context.pop(),
              secondaryActionLabel: 'Back',
            ),
            data: (challenge) {
              final status =
                  (_cleanStr(challenge['status']) ?? 'PENDING_MIRROR')
                      .toUpperCase();
              final mode =
                  (_cleanStr(challenge['mode']) ?? 'FRIENDLY').toUpperCase();
              final isOfficial = mode == 'OFFICIAL_RATED';
              final viewerPermissions = (challenge['viewerPermissions'] is Map)
                  ? Map<String, dynamic>.from(
                      challenge['viewerPermissions'] as Map)
                  : const <String, dynamic>{};
              final isChallengerCaptain =
                  viewerPermissions['isChallengerCaptain'] == true;
              final isOpponentCaptain =
                  viewerPermissions['isOpponentCaptain'] == true;
              final isAnyCaptain =
                  isChallengerCaptain || isOpponentCaptain;
              final isAssignedReferee =
                  viewerPermissions['isAssignedReferee'] == true ||
                      (currentUserId != null &&
                          _cleanStr(challenge['refereeUserId']) ==
                              currentUserId);
              final myAthleteId =
                  _cleanStr(viewerPermissions['myAthleteId']);

              final rawBouts = (challenge['bouts'] as List?) ?? const [];
              final allBouts = rawBouts
                  .whereType<Map>()
                  .map((b) => Map<String, dynamic>.from(b))
                  .toList();
              final activeBouts = allBouts
                  .where((b) =>
                      (_cleanStr(b['status']) ?? '').toUpperCase() != 'DROPPED')
                  .toList();

              // Identify bouts where the logged-in user is nominated
              final myNominatedBouts = activeBouts.where((b) {
                if (myAthleteId == null || myAthleteId.isEmpty) return false;
                return _cleanStr(b['challengerAthleteId']) == myAthleteId ||
                    _cleanStr(b['opponentAthleteId']) == myAthleteId;
              }).toList();

              return RefreshIndicator(
                color: AppTheme.goldPrimary,
                backgroundColor: AppTheme.overlayG6Surface,
                onRefresh: () async {
                  ref.invalidate(
                      teamChallengeDetailProvider(widget.challengeId));
                },
                child: ListView(
                  padding: EdgeInsets.fromLTRB(
                    AppTheme.space16,
                    AppTheme.space12,
                    AppTheme.space16,
                    MainShellScope.bottomClearance(context, additionalPadding: 48),
                  ),
                  children: [
                    // 1. BOUNDED TEAM A VS TEAM B FIGHT CARD HEADER
                    _buildFightCardHeader(
                      challenge: challenge,
                      status: status,
                      isOfficial: isOfficial,
                      activeBoutCount: activeBouts.length,
                    ),
                    const SizedBox(height: AppTheme.space16),

                    // 2. INVITED REFEREE RESPONSE BANNER (if viewer is the invited referee)
                    if (isAssignedReferee &&
                        (_cleanStr(challenge['refereeStatus']) ?? '')
                                .toUpperCase() ==
                            'INVITED') ...[
                      _buildInvitedRefereeBanner(challenge),
                      const SizedBox(height: AppTheme.space16),
                    ],

                    // 3. TEAMMATE NOMINATION READINESS BAR (if logged-in athlete is on the card)
                    if (myNominatedBouts.isNotEmpty &&
                        status != 'COMPLETED' &&
                        status != 'CANCELLED' &&
                        status != 'DECLINED') ...[
                      _buildTeammateReadinessSection(
                        myNominatedBouts: myNominatedBouts,
                        myAthleteId: myAthleteId!,
                      ),
                      const SizedBox(height: AppTheme.space16),
                    ],

                    // 4. CAPTAIN COORDINATION STRIP (Message Captain, Set Date & Venue, Referee Management)
                    if (isAnyCaptain &&
                        status != 'DECLINED' &&
                        status != 'CANCELLED') ...[
                      _buildCaptainCoordinationStrip(
                        challenge: challenge,
                        status: status,
                        isOfficial: isOfficial,
                        isChallengerCaptain: isChallengerCaptain,
                        isOpponentCaptain: isOpponentCaptain,
                      ),
                      const SizedBox(height: AppTheme.space16),
                    ],

                    // 5. FIGHT CARD BOUTS SECTION HEADER + COUNTER-EDIT TOGGLE
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const Text(
                              'MIRROR MATCHUP CARD',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.0,
                                color: AppTheme.goldLight,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: _kCwGoldFill,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: _kCwGoldOutline,
                                  width: 1.0,
                                ),
                              ),
                              child: Text(
                                '${activeBouts.length} ${activeBouts.length == 1 ? 'BOUT' : 'BOUTS'}',
                                style: const TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.goldLight,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (isAnyCaptain &&
                            (status == 'PENDING_MIRROR' ||
                                status == 'PENDING_MATCHUP' ||
                                status == 'COUNTER_PROPOSED'))
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                            ),
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              setState(() {
                                _isCounterEditMode = !_isCounterEditMode;
                                _droppedBoutIds.clear();
                                _counterEditedArms.clear();
                                _counterEditedWeights.clear();
                              });
                            },
                            icon: Icon(
                              _isCounterEditMode
                                  ? Icons.close_rounded
                                  : Icons.tune_rounded,
                              size: 15,
                              color: AppTheme.goldPrimary,
                            ),
                            label: Text(
                              _isCounterEditMode
                                  ? 'Cancel Edit'
                                  : 'Counter-Edit',
                              style: const TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.goldPrimary,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: AppTheme.space12),

                    // 6. TWO-COLUMN MIRROR MATCHUP ROWS
                    ...activeBouts.map((bout) {
                      final boutId = _cleanStr(bout['id']) ?? '';
                      final isDroppedInDraft = _droppedBoutIds.contains(boutId);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _buildMirrorBoutRow(
                          challenge: challenge,
                          bout: bout,
                          status: status,
                          isOfficial: isOfficial,
                          isChallengerCaptain: isChallengerCaptain,
                          isOpponentCaptain: isOpponentCaptain,
                          isAssignedReferee: isAssignedReferee,
                          isDroppedInDraft: isDroppedInDraft,
                        ),
                      );
                    }),

                    // 7. CAPTAIN ACTION FOOTER (Mirror Match Lock, Counter-Edit Send/Approve, Friendly Scorecard, Decline/Cancel)
                    const SizedBox(height: AppTheme.space12),
                    _buildPrimaryActionFooter(
                      challenge: challenge,
                      status: status,
                      isOfficial: isOfficial,
                      isChallengerCaptain: isChallengerCaptain,
                      isOpponentCaptain: isOpponentCaptain,
                      activeBouts: activeBouts,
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

  Widget _buildFightCardHeader({
    required Map<String, dynamic> challenge,
    required String status,
    required bool isOfficial,
    required int activeBoutCount,
  }) {
    final challengerTeam = (challenge['challengerTeam'] is Map)
        ? Map<String, dynamic>.from(challenge['challengerTeam'] as Map)
        : const <String, dynamic>{};
    final opponentTeam = (challenge['opponentTeam'] is Map)
        ? Map<String, dynamic>.from(challenge['opponentTeam'] as Map)
        : const <String, dynamic>{};

    final cName = _cleanStr(challengerTeam['name']) ??
        _cleanStr(challenge['challengerTeamName']) ??
        'Challenger Team';
    final oName = _cleanStr(opponentTeam['name']) ??
        _cleanStr(challenge['opponentTeamName']) ??
        'Opponent Team';
    final cScore = _toInt(challenge['challengerScore'], fallback: 0);
    final oScore = _toInt(challenge['opponentScore'], fallback: 0);
    final showScore = status == 'IN_PROGRESS' ||
        status == 'SCORECARD_PENDING' ||
        status == 'COMPLETED' ||
        (cScore > 0 || oScore > 0);

    final referee = (challenge['referee'] is Map)
        ? Map<String, dynamic>.from(challenge['referee'] as Map)
        : null;
    final refName = _cleanStr(referee?['displayName']) ??
        _cleanStr(referee?['fullName']);
    final refStatus =
        (_cleanStr(challenge['refereeStatus']) ?? 'NONE').toUpperCase();

    final modeLabel = isOfficial
        ? (refName != null
            ? 'Official Rated • Ref: $refName ($refStatus)'
            : 'Official Rated • Certified Referee Required')
        : (refName != null
            ? 'Friendly War • Ref: $refName'
            : 'Friendly Club War');

    return ElevatedActionCard(
      backgroundColor: _kCwHeaderObsidianScrim,
      borderColor: _challengeStatusBorderColor(status),
      padding: const EdgeInsets.all(AppTheme.space16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top Status & Mode Row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 3.5,
                  ),
                  decoration: BoxDecoration(
                    color: isOfficial ? _kCwGoldFill : const Color(0x17FFFFFF),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: isOfficial ? _kCwGoldOutline : _kCwSubtleBorder,
                      width: 1.0,
                    ),
                  ),
                  child: Text(
                    modeLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                      color: isOfficial
                          ? AppTheme.goldLight
                          : AppTheme.textSecondary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                decoration: BoxDecoration(
                  color: (status == 'DECLINED' || status == 'CANCELLED')
                      ? _kCwCrimsonFill
                      : _kCwGoldFill,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: _challengeStatusBorderColor(status),
                    width: 1.0,
                  ),
                ),
                child: Text(
                  _formatChallengeStatusLabel(status).toUpperCase(),
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.5,
                    color: (status == 'DECLINED' || status == 'CANCELLED')
                        ? AppTheme.crimson
                        : AppTheme.goldLight,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Bounded Team A vs Team B Banner
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Challenger Team Column
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: _cleanStr(challengerTeam['id']) != null
                      ? () => context.push('/teams/${challengerTeam['id']}')
                      : null,
                  child: Column(
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: const Color(0xFF090C12),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: _kCwGoldOutline, width: 1.2),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: ArmSphereImage(
                          imageUrl: _cleanStr(challengerTeam['avatarUrl']),
                          assetPath: ArmSphereAssets.teamCrestDefault,
                          width: 52,
                          height: 52,
                          fit: BoxFit.cover,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        cName,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.textPure,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _cleanStr(challengerTeam['city']) ?? 'Challenger',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Center VS or Live/Final Score Badge
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF090C12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: showScore ? _kCwGoldOutline : _kCwSubtleBorder,
                          width: 1.2,
                        ),
                      ),
                      child: Text(
                        showScore ? '$cScore – $oScore' : 'VS',
                        style: const TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: AppTheme.goldLight,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$activeBoutCount ${activeBoutCount == 1 ? 'Bout' : 'Bouts'}',
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: AppTheme.textMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),

              // Opponent Team Column
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: _cleanStr(opponentTeam['id']) != null
                      ? () => context.push('/teams/${opponentTeam['id']}')
                      : null,
                  child: Column(
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: const Color(0xFF090C12),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: _kCwCrimsonOutline,
                            width: 1.2,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: ArmSphereImage(
                          imageUrl: _cleanStr(opponentTeam['avatarUrl']),
                          assetPath: ArmSphereAssets.teamCrestDefault,
                          width: 52,
                          height: 52,
                          fit: BoxFit.cover,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        oName,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.textPure,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _cleanStr(opponentTeam['city']) ?? 'Opponent',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 14),
          const Divider(height: 1, color: Color(0x22FFFFFF)),
          const SizedBox(height: 10),

          // Date & Venue Row
          Row(
            children: [
              const Icon(
                Icons.event_outlined,
                size: 15,
                color: AppTheme.goldPrimary,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  _formatScheduleLine(challenge),
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          if (_cleanStr(challenge['notes']) != null) ...[
            const SizedBox(height: 6),
            Text(
              '"${_cleanStr(challenge['notes'])}"',
              style: const TextStyle(
                fontSize: 12,
                fontStyle: FontStyle.italic,
                color: AppTheme.textMuted,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInvitedRefereeBanner(Map<String, dynamic> challenge) {
    return ElevatedActionCard(
      backgroundColor: _kCwHeaderObsidianScrim,
      borderColor: _kCwGoldOutline,
      padding: const EdgeInsets.all(AppTheme.space16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(Icons.gavel_rounded, color: AppTheme.goldPrimary, size: 18),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'REFEREE OFFICIATION INVITE',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.8,
                    color: AppTheme.goldLight,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'You have been invited as the neutral organization-certified referee for this Club War.',
            style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.crimson,
                    side: const BorderSide(color: _kCwCrimsonOutline),
                  ),
                  onPressed: _busy
                      ? null
                      : () => _runMutation(
                            () => ref
                                .read(socialRepositoryProvider)
                                .respondToRefereeInvite(
                                  widget.challengeId,
                                  'DECLINE',
                                ),
                            successMessage: 'Referee invitation declined',
                          ),
                  child: const Text('Decline'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: const Color(0xCC18150E),
                    foregroundColor: AppTheme.textPure,
                    side: const BorderSide(color: _kCwGoldOutline, width: 1.2),
                  ),
                  onPressed: _busy
                      ? null
                      : () => _runMutation(
                            () => ref
                                .read(socialRepositoryProvider)
                                .respondToRefereeInvite(
                                  widget.challengeId,
                                  'ACCEPT',
                                ),
                            successMessage:
                                'Referee assignment accepted! Added to your Table Assignments.',
                          ),
                  icon: const Icon(
                    Icons.check_rounded,
                    size: 16,
                    color: AppTheme.goldPrimary,
                  ),
                  label: const Text('Accept Assignment'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTeammateReadinessSection({
    required List<Map<String, dynamic>> myNominatedBouts,
    required String myAthleteId,
  }) {
    return ElevatedActionCard(
      backgroundColor: _kCwCardObsidianScrim,
      borderColor: _kCwGoldOutline,
      padding: const EdgeInsets.all(AppTheme.space12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (int i = 0; i < myNominatedBouts.length; i++) ...[
            if (i > 0)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Divider(height: 1, color: Color(0x22FFFFFF)),
              ),
            Builder(
              builder: (context) {
                final b = myNominatedBouts[i];
                final boutId = _cleanStr(b['id']) ?? '';
                final boutOrder = _toInt(b['boutOrder'], fallback: i + 1);
                final wc = _cleanStr(b['weightCategory']) ?? 'Open';
                final armLabel = _formatBoutArmLabel(b['arm']);
                final isChallengerSide =
                    _cleanStr(b['challengerAthleteId']) == myAthleteId;
                final currentReadiness = (isChallengerSide
                        ? (_cleanStr(b['challengerReadiness']) ?? 'PENDING')
                        : (_cleanStr(b['opponentReadiness']) ?? 'PENDING'))
                    .toUpperCase();

                return Row(
                  children: [
                    const Icon(
                      Icons.notifications_active_outlined,
                      size: 17,
                      color: AppTheme.goldPrimary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "You're nominated for Bout #$boutOrder ($wc $armLabel)",
                            style: const TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.textPure,
                            ),
                          ),
                          Text(
                            currentReadiness == 'READY'
                                ? 'Status: Confirmed Ready'
                                : (currentReadiness == 'UNAVAILABLE'
                                    ? "Status: Marked Can't Make It"
                                    : 'Confirm your table availability'),
                            style: TextStyle(
                              fontSize: 11,
                              color: currentReadiness == 'UNAVAILABLE'
                                  ? AppTheme.crimson
                                  : AppTheme.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    GestureDetector(
                      onTap: _busy
                          ? null
                          : () => _runMutation(
                                () => ref
                                    .read(socialRepositoryProvider)
                                    .updateBoutReadiness(
                                      widget.challengeId,
                                      boutId,
                                      'READY',
                                    ),
                                successMessage: 'Marked Ready for Bout #$boutOrder',
                              ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: currentReadiness == 'READY'
                              ? _kCwGoldFill
                              : const Color(0x14FFFFFF),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: currentReadiness == 'READY'
                                ? _kCwGoldOutline
                                : _kCwSubtleBorder,
                          ),
                        ),
                        child: const Text(
                          'Ready',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.textPure,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    GestureDetector(
                      onTap: _busy
                          ? null
                          : () => _runMutation(
                                () => ref
                                    .read(socialRepositoryProvider)
                                    .updateBoutReadiness(
                                      widget.challengeId,
                                      boutId,
                                      'UNAVAILABLE',
                                    ),
                                successMessage:
                                    'Captain notified that you cannot make Bout #$boutOrder',
                              ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: currentReadiness == 'UNAVAILABLE'
                              ? _kCwCrimsonFill
                              : const Color(0x14FFFFFF),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: currentReadiness == 'UNAVAILABLE'
                                ? _kCwCrimsonOutline
                                : _kCwSubtleBorder,
                          ),
                        ),
                        child: const Text(
                          "Can't Make It",
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.crimson,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCaptainCoordinationStrip({
    required Map<String, dynamic> challenge,
    required String status,
    required bool isOfficial,
    required bool isChallengerCaptain,
    required bool isOpponentCaptain,
  }) {
    final scheduleProposedById =
        _cleanStr(challenge['scheduleProposedByTeamId']);
    final myCaptainTeamId = isChallengerCaptain
        ? _cleanStr(challenge['challengerTeamId'])
        : _cleanStr(challenge['opponentTeamId']);
    final canConfirmSchedule = status == 'SCHEDULE_PROPOSED' &&
        scheduleProposedById != null &&
        myCaptainTeamId != null &&
        scheduleProposedById != myCaptainTeamId;

    final refStatus =
        (_cleanStr(challenge['refereeStatus']) ?? 'NONE').toUpperCase();
    final needsReferee =
        isOfficial && (refStatus == 'NONE' || refStatus == 'DECLINED');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('club_war_message_captain_btn'),
                style: OutlinedButton.styleFrom(
                  backgroundColor: _kCwCardObsidianScrim,
                  foregroundColor: AppTheme.textPure,
                  side: const BorderSide(color: _kCwSubtleBorder, width: 1.0),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: _busy ? null : _openCaptainChat,
                icon: const Icon(
                  Icons.forum_outlined,
                  size: 16,
                  color: AppTheme.goldPrimary,
                ),
                label: const Text(
                  'Message Captain',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                key: const ValueKey('club_war_set_schedule_btn'),
                style: OutlinedButton.styleFrom(
                  backgroundColor: _kCwCardObsidianScrim,
                  foregroundColor: AppTheme.textPure,
                  side: const BorderSide(color: _kCwGoldOutline, width: 1.0),
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: _busy
                    ? null
                    : () => _openProposeScheduleSheet(challenge),
                icon: const Icon(
                  Icons.event_available_outlined,
                  size: 16,
                  color: AppTheme.goldPrimary,
                ),
                label: Text(
                  status == 'SCHEDULED' ? 'Update Schedule' : 'Set Date & Venue',
                  style: const TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ],
        ),
        if (canConfirmSchedule) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              backgroundColor: const Color(0xCC18150E),
              foregroundColor: AppTheme.textPure,
              side: const BorderSide(color: _kCwGoldOutline, width: 1.2),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: _busy
                ? null
                : () => _runMutation(
                      () => ref
                          .read(socialRepositoryProvider)
                          .confirmTeamChallengeSchedule(widget.challengeId),
                      successMessage: 'Match date & venue confirmed!',
                    ),
            icon: const Icon(
              Icons.check_circle_outline_rounded,
              size: 17,
              color: AppTheme.goldPrimary,
            ),
            label: const Text(
              'Confirm Proposed Date & Venue',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 12.5,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
        if (needsReferee) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              backgroundColor: const Color(0xCC18150E),
              foregroundColor: AppTheme.textPure,
              side: const BorderSide(color: _kCwGoldOutline, width: 1.2),
              padding: const EdgeInsets.symmetric(vertical: 11),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: _busy ? null : () => _openInviteRefereeSheet(challenge),
            icon: const Icon(
              Icons.gavel_rounded,
              size: 16,
              color: AppTheme.goldPrimary,
            ),
            label: Text(
              refStatus == 'DECLINED'
                  ? 'Referee Declined — Invite Certified Referee'
                  : 'Invite Certified Referee',
              style: const TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildMirrorBoutRow({
    required Map<String, dynamic> challenge,
    required Map<String, dynamic> bout,
    required String status,
    required bool isOfficial,
    required bool isChallengerCaptain,
    required bool isOpponentCaptain,
    required bool isAssignedReferee,
    required bool isDroppedInDraft,
  }) {
    final boutId = _cleanStr(bout['id']) ?? '';
    final boutOrder = _toInt(bout['boutOrder'], fallback: 1);
    final rawArm = _counterEditedArms[boutId] ??
        (_cleanStr(bout['arm']) ?? 'RIGHT').toUpperCase();
    final weightCat = _counterEditedWeights[boutId] ??
        (_cleanStr(bout['weightCategory']) ?? 'Open');
    final boutStatus = (_cleanStr(bout['status']) ?? 'PENDING').toUpperCase();

    final challengerAth = (bout['challengerAthlete'] is Map)
        ? Map<String, dynamic>.from(bout['challengerAthlete'] as Map)
        : null;
    final cName = _cleanStr(challengerAth?['displayName']) ??
        _cleanStr(bout['challengerAthleteName']) ??
        'Challenger Puller';
    final cElo = challengerAth != null
        ? _formatAthleteEloForArm(challengerAth, rawArm)
        : '${rawArm == 'LEFT' ? 'L' : 'R'} 1200 ELO';
    final cReadiness =
        (_cleanStr(bout['challengerReadiness']) ?? 'READY').toUpperCase();

    final localOppPick = _pendingMirrorAssignments[boutId];
    final opponentAth = localOppPick ??
        ((bout['opponentAthlete'] is Map)
            ? Map<String, dynamic>.from(bout['opponentAthlete'] as Map)
            : null);
    final oAthleteId = _cleanStr(localOppPick?['athleteId']) ??
        _cleanStr(localOppPick?['id']) ??
        _cleanStr(bout['opponentAthleteId']);
    final oName = _cleanStr(opponentAth?['displayName']) ??
        _cleanStr(opponentAth?['fullName']) ??
        _cleanStr(bout['opponentAthleteName']);
    final oElo = opponentAth != null
        ? _formatAthleteEloForArm(opponentAth, rawArm)
        : null;
    final oReadiness =
        (_cleanStr(bout['opponentReadiness']) ?? 'PENDING').toUpperCase();

    final winnerSide = _cleanStr(bout['winnerSide'])?.toUpperCase();
    final winnerAthleteId = _cleanStr(bout['winnerAthleteId']);
    final cWon = winnerSide == 'CHALLENGER' ||
        (winnerAthleteId != null &&
            winnerAthleteId == _cleanStr(bout['challengerAthleteId']));
    final oWon = winnerSide == 'OPPONENT' ||
        (winnerAthleteId != null &&
            oAthleteId != null &&
            winnerAthleteId == oAthleteId);

    final scoreC = bout['scoreChallenger'];
    final scoreO = bout['scoreOpponent'];
    final hasScore = scoreC != null && scoreO != null;

    final canAssignOpponent = isOpponentCaptain &&
        (status == 'PENDING_MIRROR' ||
            status == 'PENDING_MATCHUP' ||
            status == 'COUNTER_PROPOSED' ||
            _isCounterEditMode);

    final canSwapChallenger = isChallengerCaptain &&
        (status == 'PENDING_MIRROR' ||
            status == 'PENDING_MATCHUP' ||
            status == 'COUNTER_PROPOSED' ||
            cReadiness == 'UNAVAILABLE');

    final canRefereeScoreBout = isOfficial &&
        isAssignedReferee &&
        (_cleanStr(challenge['refereeStatus']) ?? '').toUpperCase() ==
            'ACCEPTED' &&
        oAthleteId != null &&
        (status == 'LINEUP_LOCKED' ||
            status == 'SCHEDULE_PROPOSED' ||
            status == 'SCHEDULED' ||
            status == 'IN_PROGRESS' ||
            status == 'COMPLETED');

    return Opacity(
      opacity: isDroppedInDraft ? 0.45 : 1.0,
      child: ElevatedActionCard(
        backgroundColor: _kCwCardObsidianScrim,
        borderColor: boutStatus == 'COMPLETED'
            ? _kCwGoldOutline
            : (oAthleteId == null && canAssignOpponent
                ? _kCwGoldOutline
                : _kCwSubtleBorder),
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Top Bout Metadata Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Text(
                      'BOUT #$boutOrder • ${weightCat.toUpperCase()} • ${_formatBoutArmLabel(rawArm).toUpperCase()}',
                      style: const TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.6,
                        color: AppTheme.goldLight,
                      ),
                    ),
                  ],
                ),
                if (_isCounterEditMode)
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() {
                        if (isDroppedInDraft) {
                          _droppedBoutIds.remove(boutId);
                        } else {
                          _droppedBoutIds.add(boutId);
                        }
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: isDroppedInDraft
                            ? _kCwCrimsonFill
                            : const Color(0x14FFFFFF),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: isDroppedInDraft
                              ? _kCwCrimsonOutline
                              : _kCwSubtleBorder,
                        ),
                      ),
                      child: Text(
                        isDroppedInDraft ? 'DROPPED (UNDO)' : 'DROP BOUT',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 9.5,
                          fontWeight: FontWeight.bold,
                          color: isDroppedInDraft
                              ? AppTheme.crimson
                              : AppTheme.textSecondary,
                        ),
                      ),
                    ),
                  )
                else if (boutStatus == 'COMPLETED' || hasScore)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: _kCwGoldFill,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: _kCwGoldOutline, width: 1.0),
                    ),
                    child: Text(
                      hasScore ? '$scoreC – $scoreO' : 'COMPLETED',
                      style: const TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 10.5,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.goldLight,
                      ),
                    ),
                  ),
              ],
            ),

            // Counter-edit inline Arm / Weight quick switches
            if (_isCounterEditMode && !isDroppedInDraft) ...[
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () {
                        setState(() {
                          _counterEditedArms[boutId] =
                              rawArm == 'RIGHT' ? 'LEFT' : 'RIGHT';
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: _kCwGoldFill,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: _kCwGoldOutline),
                        ),
                        child: Text(
                          'Switch Arm (${_formatBoutArmLabel(rawArm)})',
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.textPure,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    for (final wc in _kStandardWeightCategories)
                      Padding(
                        padding: const EdgeInsets.only(right: 5),
                        child: GestureDetector(
                          onTap: () => setState(
                              () => _counterEditedWeights[boutId] = wc),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: weightCat == wc
                                  ? _kCwGoldFill
                                  : const Color(0x14FFFFFF),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: weightCat == wc
                                    ? _kCwGoldOutline
                                    : _kCwSubtleBorder,
                              ),
                            ),
                            child: Text(
                              wc,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                color: weightCat == wc
                                    ? AppTheme.textPure
                                    : AppTheme.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 10),

            // Two-Column Mirror Matchup Row
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // LEFT: Challenger Puller
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: canSwapChallenger
                        ? () => _openAssignOpponentPullerSheet(
                              challenge: challenge,
                              bout: bout,
                              assignForChallengerSide: true,
                            )
                        : null,
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: cWon
                            ? _kCwGoldFill
                            : const Color(0x12FFFFFF),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: cWon
                              ? _kCwGoldOutline
                              : (cReadiness == 'UNAVAILABLE'
                                  ? _kCwCrimsonOutline
                                  : _kCwSubtleBorder),
                          width: 1.0,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  cName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.bold,
                                    color: AppTheme.textPure,
                                  ),
                                ),
                              ),
                              if (cWon)
                                const Icon(
                                  Icons.emoji_events_rounded,
                                  size: 14,
                                  color: AppTheme.goldPrimary,
                                ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            cElo,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          _ReadinessMiniBadge(readiness: cReadiness),
                        ],
                      ),
                    ),
                  ),
                ),

                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    'VS',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.textMuted,
                    ),
                  ),
                ),

                // RIGHT: Opponent Puller (or + Assign Puller target)
                Expanded(
                  child: InkWell(
                    key: ValueKey('club_war_bout_${boutOrder}_opponent_slot'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: canAssignOpponent
                        ? () => _openAssignOpponentPullerSheet(
                              challenge: challenge,
                              bout: bout,
                              assignForChallengerSide: false,
                            )
                        : null,
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: oWon
                            ? _kCwGoldFill
                            : (oName == null
                                ? const Color(0xCC18150E)
                                : const Color(0x12FFFFFF)),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: oWon
                              ? _kCwGoldOutline
                              : (oName == null
                                  ? _kCwGoldOutline
                                  : (oReadiness == 'UNAVAILABLE'
                                      ? _kCwCrimsonOutline
                                      : _kCwSubtleBorder)),
                          width: oName == null ? 1.2 : 1.0,
                        ),
                      ),
                      child: oName == null
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    Icon(
                                      canAssignOpponent
                                          ? Icons.person_add_alt_1_rounded
                                          : Icons.hourglass_empty_rounded,
                                      size: 14,
                                      color: AppTheme.goldPrimary,
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        canAssignOpponent
                                            ? '+ Assign Puller'
                                            : 'Awaiting Opponent',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontFamily: AppTheme.fontDisplay,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.bold,
                                          color: AppTheme.goldLight,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  canAssignOpponent
                                      ? 'Tap to mirror-match'
                                      : 'Opponent captain picks',
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    if (oWon) ...[
                                      const Icon(
                                        Icons.emoji_events_rounded,
                                        size: 14,
                                        color: AppTheme.goldPrimary,
                                      ),
                                      const SizedBox(width: 4),
                                    ],
                                    Expanded(
                                      child: Text(
                                        oName,
                                        textAlign: TextAlign.right,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontFamily: AppTheme.fontDisplay,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.bold,
                                          color: AppTheme.textPure,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  oElo ?? '${rawArm == 'LEFT' ? 'L' : 'R'} 1200 ELO',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                _ReadinessMiniBadge(
                                  readiness: localOppPick != null
                                      ? 'READY'
                                      : oReadiness,
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
              ],
            ),

            // Assigned Referee 1-tap Scorepad launch button on bout card
            if (canRefereeScoreBout) ...[
              const SizedBox(height: 10),
              SizedBox(
                height: 38,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    backgroundColor: const Color(0xCC18150E),
                    foregroundColor: AppTheme.textPure,
                    side: const BorderSide(color: _kCwGoldOutline, width: 1.0),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () {
                    context.push(
                      '/referee/submit-scorepad',
                      extra: {
                        'id': _cleanStr(bout['officialMatchId']),
                        'teamChallengeId': widget.challengeId,
                        'teamChallengeBoutId': boutId,
                        'matchContext': 'TEAM_CHALLENGE',
                        'athleteAId': _cleanStr(bout['challengerAthleteId']),
                        'athleteAName': cName,
                        'athleteBId': oAthleteId,
                        'athleteBName': oName ?? 'Opponent',
                        'arm': rawArm,
                        'weight': weightCat,
                        'stage': 'Club War Bout #$boutOrder',
                        'tournamentName':
                            '${_cleanStr((challenge['challengerTeam'] as Map?)?['name']) ?? 'Team A'} vs ${_cleanStr((challenge['opponentTeam'] as Map?)?['name']) ?? 'Team B'}',
                      },
                    );
                  },
                  icon: const Icon(
                    Icons.sports_score_rounded,
                    size: 16,
                    color: AppTheme.goldPrimary,
                  ),
                  label: Text(
                    boutStatus == 'COMPLETED'
                        ? 'Override Result (48h Referee Window)'
                        : 'Open Live Referee Scorepad',
                    style: const TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPrimaryActionFooter({
    required Map<String, dynamic> challenge,
    required String status,
    required bool isOfficial,
    required bool isChallengerCaptain,
    required bool isOpponentCaptain,
    required List<Map<String, dynamic>> activeBouts,
  }) {
    final isAnyCaptain = isChallengerCaptain || isOpponentCaptain;
    if (!isAnyCaptain) return const SizedBox.shrink();

    // Check if all active bouts have an opponent puller assigned (either saved or in _pendingMirrorAssignments)
    final allMirrorSlotsFilled = activeBouts.isNotEmpty &&
        activeBouts.every((b) {
          final bId = _cleanStr(b['id']) ?? '';
          return _pendingMirrorAssignments.containsKey(bId) ||
              _cleanStr(b['opponentAthleteId']) != null;
        });

    final counterProposedById =
        _cleanStr(challenge['counterProposedByTeamId']);
    final myTeamId = isChallengerCaptain
        ? _cleanStr(challenge['challengerTeamId'])
        : _cleanStr(challenge['opponentTeamId']);
    final canApproveCounter = status == 'COUNTER_PROPOSED' &&
        counterProposedById != null &&
        myTeamId != null &&
        counterProposedById != myTeamId;

    final scorecardSubmittedById =
        _cleanStr(challenge['friendlyScorecardSubmittedByTeamId']);
    final canConfirmScorecard = !isOfficial &&
        status == 'SCORECARD_PENDING' &&
        scorecardSubmittedById != null &&
        myTeamId != null &&
        scorecardSubmittedById != myTeamId;

    final canSubmitFriendlyScorecard = !isOfficial &&
        (status == 'LINEUP_LOCKED' ||
            status == 'SCHEDULE_PROPOSED' ||
            status == 'SCHEDULED' ||
            status == 'IN_PROGRESS' ||
            status == 'SCORECARD_PENDING');

    final referee = (challenge['referee'] is Map)
        ? Map<String, dynamic>.from(challenge['referee'] as Map)
        : null;
    final refName = _cleanStr(referee?['displayName']) ??
        _cleanStr(referee?['fullName']) ??
        'Assigned Certified Referee';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_isCounterEditMode)
          SizedBox(
            height: 48,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                backgroundColor: const Color(0xCC18150E),
                foregroundColor: AppTheme.textPure,
                side: const BorderSide(color: _kCwGoldOutline, width: 1.3),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: _busy ? null : () => _submitCounterEdit(activeBouts),
              icon: const Icon(
                Icons.send_rounded,
                size: 17,
                color: AppTheme.goldPrimary,
              ),
              label: const Text(
                'Send Counter-Edit',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.bold,
                  fontSize: 13.5,
                ),
              ),
            ),
          )
        else if (isOpponentCaptain &&
            (status == 'PENDING_MIRROR' || status == 'PENDING_MATCHUP'))
          SizedBox(
            height: 50,
            child: OutlinedButton.icon(
              key: const ValueKey('club_war_accept_lock_lineup_cta'),
              style: OutlinedButton.styleFrom(
                backgroundColor: allMirrorSlotsFilled
                    ? const Color(0xCC18150E)
                    : const Color(0x660D1017),
                foregroundColor: allMirrorSlotsFilled
                    ? AppTheme.textPure
                    : AppTheme.textMuted,
                side: BorderSide(
                  color: allMirrorSlotsFilled
                      ? _kCwGoldOutline
                      : _kCwSubtleBorder,
                  width: 1.3,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: _busy
                  ? null
                  : () => _submitMirrorMatch(challenge, activeBouts),
              icon: Icon(
                Icons.lock_outline_rounded,
                size: 18,
                color: allMirrorSlotsFilled
                    ? AppTheme.goldPrimary
                    : AppTheme.textMuted,
              ),
              label: Text(
                allMirrorSlotsFilled
                    ? 'Accept & Lock Lineup'
                    : 'Assign All Pullers to Lock Lineup',
                style: const TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.bold,
                  fontSize: 13.5,
                ),
              ),
            ),
          )
        else if (canApproveCounter)
          SizedBox(
            height: 50,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                backgroundColor: const Color(0xCC18150E),
                foregroundColor: AppTheme.textPure,
                side: const BorderSide(color: _kCwGoldOutline, width: 1.3),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed:
                  _busy ? null : () => _approveCounterProposal(activeBouts),
              icon: const Icon(
                Icons.check_circle_outline_rounded,
                size: 18,
                color: AppTheme.goldPrimary,
              ),
              label: const Text(
                'Approve Counter-Edit & Lock Lineup',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.bold,
                  fontSize: 13.5,
                ),
              ),
            ),
          ),

        // Confirm Friendly Scorecard (when opposing captain submitted results)
        if (canConfirmScorecard) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 50,
            child: OutlinedButton.icon(
              key: const ValueKey('club_war_confirm_friendly_scorecard_cta'),
              style: OutlinedButton.styleFrom(
                backgroundColor: const Color(0xCC18150E),
                foregroundColor: AppTheme.textPure,
                side: const BorderSide(color: _kCwGoldOutline, width: 1.3),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: _busy
                  ? null
                  : () => _runMutation(
                        () => ref
                            .read(socialRepositoryProvider)
                            .confirmFriendlyScorecard(widget.challengeId),
                        successMessage:
                            'Scorecard confirmed! Club War completed & team records updated.',
                      ),
              icon: const Icon(
                Icons.verified_outlined,
                size: 18,
                color: AppTheme.goldPrimary,
              ),
              label: const Text(
                'Confirm Scorecard & Finalize Club War',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.bold,
                  fontSize: 13.5,
                ),
              ),
            ),
          ),
        ],

        // Friendly Scorecard Entry Button
        if (canSubmitFriendlyScorecard) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 46,
            child: OutlinedButton.icon(
              key: const ValueKey('club_war_record_friendly_results_cta'),
              style: OutlinedButton.styleFrom(
                backgroundColor: _kCwCardObsidianScrim,
                foregroundColor: AppTheme.textPure,
                side: const BorderSide(color: _kCwGoldOutline, width: 1.1),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _busy
                  ? null
                  : () => _openFriendlyScorecardSheet(challenge, activeBouts),
              icon: const Icon(
                Icons.scoreboard_outlined,
                size: 17,
                color: AppTheme.goldPrimary,
              ),
              label: Text(
                status == 'SCORECARD_PENDING'
                    ? 'Edit / Re-submit Friendly Scorecard'
                    : 'Record Match Results (Friendly Scorecard)',
                style: const TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.bold,
                  fontSize: 12.5,
                ),
              ),
            ),
          ),
        ],

        // Official Rated Status Banner for Captains/Athletes
        if (isOfficial &&
            (status == 'LINEUP_LOCKED' ||
                status == 'SCHEDULE_PROPOSED' ||
                status == 'SCHEDULED' ||
                status == 'IN_PROGRESS')) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _kCwCardObsidianScrim,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _kCwGoldOutline, width: 1.0),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.gavel_rounded,
                  size: 18,
                  color: AppTheme.goldPrimary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Officiated by $refName • Scored live on Referee Scorepad',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.textSecondary,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        // Decline / Cancel Challenge subtle crimson control
        if (status != 'COMPLETED' &&
            status != 'DECLINED' &&
            status != 'CANCELLED') ...[
          const SizedBox(height: 14),
          Center(
            child: TextButton.icon(
              onPressed: _busy
                  ? null
                  : () async {
                      final isDecline = isOpponentCaptain &&
                          (status == 'PENDING_MIRROR' ||
                              status == 'PENDING_MATCHUP');
                      final confirmed = await showDialog<bool>(
                        context: context,
                        barrierColor: AppTheme.overlayG6Barrier,
                        builder: (ctx) => AlertDialog(
                          backgroundColor: AppTheme.overlayG6Surface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: const BorderSide(
                              color: AppTheme.overlayG6Border,
                            ),
                          ),
                          title: Text(
                            isDecline
                                ? 'Decline Club War Challenge?'
                                : 'Cancel Club War Challenge?',
                            style: const TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.textPure,
                            ),
                          ),
                          content: Text(
                            isDecline
                                ? 'The challenging team captains will be notified that your team declined this fight card.'
                                : 'This will cancel the fight card for both teams.',
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.of(ctx).pop(false),
                              child: const Text(
                                'Keep Fight Card',
                                style: TextStyle(color: AppTheme.textSecondary),
                              ),
                            ),
                            OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppTheme.crimson,
                                side: const BorderSide(
                                  color: _kCwCrimsonOutline,
                                ),
                              ),
                              onPressed: () => Navigator.of(ctx).pop(true),
                              child: Text(
                                isDecline
                                    ? 'Decline Challenge'
                                    : 'Cancel Challenge',
                              ),
                            ),
                          ],
                        ),
                      );
                      if (confirmed == true && mounted) {
                        await _runMutation(
                          () => isDecline
                              ? ref
                                  .read(socialRepositoryProvider)
                                  .declineTeamChallenge(widget.challengeId)
                              : ref
                                  .read(socialRepositoryProvider)
                                  .cancelTeamChallenge(widget.challengeId),
                          successMessage: isDecline
                              ? 'Challenge declined'
                              : 'Challenge cancelled',
                        );
                      }
                    },
              icon: const Icon(
                Icons.cancel_outlined,
                size: 15,
                color: AppTheme.crimson,
              ),
              label: Text(
                (isOpponentCaptain &&
                        (status == 'PENDING_MIRROR' ||
                            status == 'PENDING_MATCHUP'))
                    ? 'Decline Challenge'
                    : 'Cancel Challenge',
                style: const TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.crimson,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _ReadinessMiniBadge extends StatelessWidget {
  final String readiness;

  const _ReadinessMiniBadge({required this.readiness});

  @override
  Widget build(BuildContext context) {
    final norm = readiness.toUpperCase();
    final isReady = norm == 'READY';
    final isUnavailable = norm == 'UNAVAILABLE';
    final Color dotColor = isReady
        ? AppTheme.goldPrimary
        : (isUnavailable ? AppTheme.crimson : AppTheme.textMuted);
    final String label = isReady
        ? 'Ready'
        : (isUnavailable ? "Can't Make It" : 'Pending');

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            color: dotColor,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: isUnavailable ? AppTheme.crimson : AppTheme.textMuted,
          ),
        ),
      ],
    );
  }
}

// ============================================================================
// OPAQUE G6 MODAL: ROSTER PULLER PICKER SHEET (FOR MIRROR MATCHING)
// ============================================================================
class _RosterPullerPickerSheet extends ConsumerWidget {
  final String teamId;
  final int boutOrder;
  final String weightCategory;
  final String arm;

  const _RosterPullerPickerSheet({
    required this.teamId,
    required this.boutOrder,
    required this.weightCategory,
    required this.arm,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final teamAsync = ref.watch(teamProvider(teamId));

    return CrystalModalSheet(
      title: 'Assign Puller • Bout #$boutOrder',
      subtitle: '$weightCategory • ${_formatBoutArmLabel(arm)}',
      headerIcon: Icons.person_add_alt_1_rounded,
      useObsidianGoldPrimary: true,
      secondaryActionLabel: 'Cancel',
      child: SizedBox(
        height: 290,
        child: teamAsync.when(
          loading: () => const Center(
            child: CircularProgressIndicator(color: AppTheme.goldPrimary),
          ),
          error: (err, _) => Center(
            child: Text(
              AppErrorFormatter.format(err),
              style: const TextStyle(color: AppTheme.error, fontSize: 12.5),
            ),
          ),
          data: (team) {
            final rawMembers = (team['members'] as List?) ?? const [];
            final members = rawMembers
                .whereType<Map>()
                .map((m) => Map<String, dynamic>.from(m))
                .toList();
            if (members.isEmpty) {
              return const Center(
                child: Text(
                  'No athletes found on this team roster.',
                  style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                ),
              );
            }
            return ListView.separated(
              itemCount: members.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (ctx, idx) {
                final m = members[idx];
                final name = _cleanStr(m['displayName']) ??
                    _cleanStr(m['fullName']) ??
                    'Athlete';
                final stats = _formatAthleteEloForArm(m, arm);
                final isCaptain =
                    (_cleanStr(m['role']) ?? '').toUpperCase() == 'CAPTAIN';

                return InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    Navigator.of(context).pop(m);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0x14FFFFFF),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isCaptain ? _kCwGoldOutline : _kCwSubtleBorder,
                        width: 1.0,
                      ),
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 18,
                          backgroundColor: const Color(0xFF141822),
                          child: Text(
                            name.isNotEmpty ? name[0].toUpperCase() : '?',
                            style: const TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.goldPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                style: const TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                  color: AppTheme.textPure,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                stats,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.add_circle_outline_rounded,
                          color: AppTheme.goldPrimary,
                          size: 20,
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

// ============================================================================
// OPAQUE G6 MODAL: PROPOSE SCHEDULE & VENUE SHEET
// ============================================================================
class _ProposeScheduleSheet extends StatefulWidget {
  final Map<String, dynamic> challenge;

  const _ProposeScheduleSheet({required this.challenge});

  @override
  State<_ProposeScheduleSheet> createState() => _ProposeScheduleSheetState();
}

class _ProposeScheduleSheetState extends State<_ProposeScheduleSheet> {
  late DateTime _selectedDate;
  late TimeOfDay _selectedTime;
  late final TextEditingController _venueCtrl;
  late final TextEditingController _cityCtrl;

  @override
  void initState() {
    super.initState();
    final existingIso = _cleanStr(widget.challenge['scheduledAt']) ??
        _cleanStr(widget.challenge['proposedScheduledAt']);
    final parsed =
        existingIso != null ? DateTime.tryParse(existingIso)?.toLocal() : null;
    _selectedDate = parsed ?? DateTime.now().add(const Duration(days: 2));
    _selectedTime = parsed != null
        ? TimeOfDay(hour: parsed.hour, minute: parsed.minute)
        : const TimeOfDay(hour: 18, minute: 0);
    _venueCtrl = TextEditingController(
      text: _cleanStr(widget.challenge['venue']) ??
          _cleanStr(widget.challenge['proposedVenue']) ??
          '',
    );
    _cityCtrl = TextEditingController(
      text: _cleanStr(widget.challenge['city']) ??
          _cleanStr(widget.challenge['proposedCity']) ??
          '',
    );
  }

  @override
  void dispose() {
    _venueCtrl.dispose();
    _cityCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate.isBefore(now) ? now : _selectedDate,
      firstDate: now.subtract(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 365)),
      barrierColor: AppTheme.overlayG6Barrier,
      builder: (context, child) => Theme(
        data: ThemeData.dark().copyWith(
          colorScheme: const ColorScheme.dark(
            primary: AppTheme.goldPrimary,
            surface: AppTheme.overlayG6Surface,
            onSurface: AppTheme.textPure,
          ),
        ),
        child: child!,
      ),
    );
    if (picked != null && mounted) setState(() => _selectedDate = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _selectedTime,
      barrierColor: AppTheme.overlayG6Barrier,
      builder: (context, child) => Theme(
        data: ThemeData.dark().copyWith(
          colorScheme: const ColorScheme.dark(
            primary: AppTheme.goldPrimary,
            surface: AppTheme.overlayG6Surface,
            onSurface: AppTheme.textPure,
          ),
        ),
        child: child!,
      ),
    );
    if (picked != null && mounted) setState(() => _selectedTime = picked);
  }

  Future<void> _pinOnMap() async {
    final picked = await ArmSphereLocationPicker.show(
      context,
      title: 'Pin Club War Venue',
      initialLabel: _venueCtrl.text.trim(),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (_venueCtrl.text.trim().isEmpty &&
          picked.formattedAddress.trim().isNotEmpty) {
        _venueCtrl.text = picked.formattedAddress.trim();
      }
      if (picked.city.trim().isNotEmpty) {
        _cityCtrl.text = picked.city.trim();
      }
    });
  }

  void _submit() {
    final venue = _venueCtrl.text.trim();
    if (venue.length < 2) return;
    final combined = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
      _selectedTime.hour,
      _selectedTime.minute,
    );
    Navigator.of(context).pop(<String, String>{
      'scheduledAt': combined.toUtc().toIso8601String(),
      'venue': venue,
      if (_cityCtrl.text.trim().isNotEmpty) 'city': _cityCtrl.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    final dateStr =
        '${_selectedDate.year}-${_selectedDate.month.toString().padLeft(2, '0')}-${_selectedDate.day.toString().padLeft(2, '0')}';

    return CrystalModalSheet(
      title: 'Set Match Date & Venue',
      subtitle: 'Propose schedule for opposing captain confirmation',
      headerIcon: Icons.event_available_outlined,
      useObsidianGoldPrimary: true,
      secondaryActionLabel: 'Cancel',
      primaryActionLabel: 'Propose Schedule',
      primaryActionIcon: Icons.check_rounded,
      onPrimaryAction: _submit,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: _pickDate,
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0x14FFFFFF),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: _kCwSubtleBorder),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.calendar_today_outlined,
                          size: 16,
                          color: AppTheme.goldPrimary,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          dateStr,
                          style: const TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.textPure,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: _pickTime,
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0x14FFFFFF),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: _kCwSubtleBorder),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.schedule_rounded,
                          size: 16,
                          color: AppTheme.goldPrimary,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _selectedTime.format(context),
                          style: const TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.textPure,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _venueCtrl,
            onTapOutside: (_) => CrystalModalSheet.unfocusActiveInput(context),
            style: const TextStyle(color: AppTheme.textPrimary),
            decoration: CrystalModalSheet.inputDecoration(
              labelText: 'Venue / Club Table *',
              hintText: 'e.g. Iron Grip Gym, Gulberg',
              prefixIcon: Icons.place_outlined,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _cityCtrl,
                  onTapOutside: (_) =>
                      CrystalModalSheet.unfocusActiveInput(context),
                  style: const TextStyle(color: AppTheme.textPrimary),
                  decoration: CrystalModalSheet.inputDecoration(
                    labelText: 'City',
                    hintText: 'e.g. Lahore',
                    prefixIcon: Icons.location_city_outlined,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.goldPrimary,
                  side: const BorderSide(color: _kCwGoldOutline),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 14,
                  ),
                ),
                onPressed: _pinOnMap,
                icon: const Icon(Icons.map_outlined, size: 16),
                label: const Text('Pin'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// OPAQUE G6 MODAL: FRIENDLY SCORECARD ENTRY SHEET
// ============================================================================
class _FriendlyScorecardSheet extends StatefulWidget {
  final Map<String, dynamic> challenge;
  final List<Map<String, dynamic>> bouts;

  const _FriendlyScorecardSheet({
    required this.challenge,
    required this.bouts,
  });

  @override
  State<_FriendlyScorecardSheet> createState() =>
      _FriendlyScorecardSheetState();
}

class _FriendlyScorecardSheetState extends State<_FriendlyScorecardSheet> {
  // boutId -> 'CHALLENGER' | 'OPPONENT'
  final Map<String, String> _winnerByBout = <String, String>{};

  @override
  void initState() {
    super.initState();
    for (final b in widget.bouts) {
      final bId = _cleanStr(b['id']) ?? '';
      final existing = _cleanStr(b['winnerSide'])?.toUpperCase();
      _winnerByBout[bId] =
          (existing == 'OPPONENT') ? 'OPPONENT' : 'CHALLENGER';
    }
  }

  void _submit() {
    final results = <Map<String, dynamic>>[];
    for (final b in widget.bouts) {
      final bId = _cleanStr(b['id']) ?? '';
      final side = _winnerByBout[bId] ?? 'CHALLENGER';
      results.add({
        'boutId': bId,
        'winnerSide': side,
        'scoreChallenger': side == 'CHALLENGER' ? 3 : 0,
        'scoreOpponent': side == 'OPPONENT' ? 3 : 0,
      });
    }
    Navigator.of(context).pop(results);
  }

  @override
  Widget build(BuildContext context) {
    return CrystalModalSheet(
      title: 'Friendly Club War Scorecard',
      subtitle: 'Tap the winner of each bout • Confirmed by both captains',
      headerIcon: Icons.scoreboard_outlined,
      useObsidianGoldPrimary: true,
      secondaryActionLabel: 'Cancel',
      primaryActionLabel: 'Submit Scorecard',
      primaryActionIcon: Icons.check_rounded,
      onPrimaryAction: _submit,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 330),
        child: ListView.separated(
          shrinkWrap: true,
          itemCount: widget.bouts.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (ctx, idx) {
            final b = widget.bouts[idx];
            final bId = _cleanStr(b['id']) ?? '';
            final order = _toInt(b['boutOrder'], fallback: idx + 1);
            final wc = _cleanStr(b['weightCategory']) ?? 'Open';
            final armLabel = _formatBoutArmLabel(b['arm']);
            final cAth = b['challengerAthlete'] as Map?;
            final oAth = b['opponentAthlete'] as Map?;
            final cName = _cleanStr(cAth?['displayName']) ?? 'Challenger';
            final oName = _cleanStr(oAth?['displayName']) ?? 'Opponent';
            final selectedSide = _winnerByBout[bId] ?? 'CHALLENGER';

            return Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0x14FFFFFF),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _kCwSubtleBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'BOUT #$order • $wc • $armLabel',
                    style: const TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.goldLight,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _ArmChoiceButton(
                          label: cName,
                          isSelected: selectedSide == 'CHALLENGER',
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(
                                () => _winnerByBout[bId] = 'CHALLENGER');
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _ArmChoiceButton(
                          label: oName,
                          isSelected: selectedSide == 'OPPONENT',
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _winnerByBout[bId] = 'OPPONENT');
                          },
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
