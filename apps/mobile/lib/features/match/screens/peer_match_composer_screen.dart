import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/athlete_provider.dart';
import '../../../core/providers/dependency_providers.dart';
import '../../../core/providers/live_matches_provider.dart';
import '../../../core/providers/rankings_provider.dart';
import '../../../core/providers/state_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/mythic_fighter_avatar.dart';
import '../../../core/widgets/mythic_typography.dart';
import '../../auth/providers/auth_provider.dart';

/// One-screen zero-scroll independent 1v1 peer-confirmed match composer
/// launched directly from `HoldAndSlideQrButton -> Scan Match`.
///
/// Updates ONLY Overall ELO once the opponent confirms — never Official
/// Verified ELO, official career W/L, or official leaderboard rank.
class PeerMatchComposerScreen extends ConsumerStatefulWidget {
  final String opponentId;
  final Map<String, dynamic>? opponentInitialData;

  const PeerMatchComposerScreen({
    super.key,
    required this.opponentId,
    this.opponentInitialData,
  });

  @override
  ConsumerState<PeerMatchComposerScreen> createState() =>
      _PeerMatchComposerScreenState();
}

class _PeerMatchComposerScreenState
    extends ConsumerState<PeerMatchComposerScreen> {
  static const List<int?> _formatOptions = <int?>[1, 3, 5, 7, null];

  String _arm = 'RIGHT';
  int? _formatRounds = 3; // null => Custom
  bool _iWon = true;
  int _winnerScore = 2;
  int _loserScore = 0;

  bool _checkingEligibility = true;
  bool _eligible = true;
  String? _eligibilityMessage;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _checkEligibility();
  }

  Future<void> _checkEligibility() async {
    if (!mounted) return;
    setState(() {
      _checkingEligibility = true;
    });
    try {
      final res = await ref.read(matchRepositoryProvider).getPeerEligibility(
            opponentId: widget.opponentId,
            arm: _arm,
          );
      if (!mounted) return;
      final isEligible = res['eligible'] != false;
      final msg = (res['message'] ?? res['reason'])?.toString().trim();
      setState(() {
        _eligible = isEligible;
        _eligibilityMessage =
            (msg != null && msg.isNotEmpty) ? msg : null;
        _checkingEligibility = false;
      });
    } catch (_) {
      if (!mounted) return;
      // Do not hard-block composition if the preflight check briefly fails;
      // server enforces all cooldowns authoritatively inside the transaction.
      setState(() {
        _eligible = true;
        _eligibilityMessage = null;
        _checkingEligibility = false;
      });
    }
  }

  void _selectArm(String arm) {
    if (_arm == arm) return;
    HapticFeedback.selectionClick();
    setState(() => _arm = arm);
    _checkEligibility();
  }

  void _selectFormat(int? rounds) {
    HapticFeedback.selectionClick();
    setState(() {
      _formatRounds = rounds;
      if (rounds != null) {
        final winsNeeded = (rounds ~/ 2) + 1;
        _winnerScore = winsNeeded;
        _loserScore = 0;
      } else {
        if (_winnerScore <= _loserScore) {
          _winnerScore = _loserScore + 1;
        }
      }
    });
  }

  List<int> _possibleLoserScores(int rounds) {
    final winsNeeded = (rounds ~/ 2) + 1;
    return List<int>.generate(winsNeeded, (i) => i);
  }

  String _formatLabel(int? rounds) => rounds == null ? 'Custom' : 'BO$rounds';

  String _extractApiError(Object error) {
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map) {
        final msg = (data['message'] ?? data['error'])?.toString().trim();
        if (msg != null && msg.isNotEmpty) return msg;
      }
    }
    final raw = error.toString().replaceFirst('Exception: ', '').trim();
    return raw.isNotEmpty ? raw : 'Could not send peer match proposal.';
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (_winnerScore <= _loserScore) {
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text('Winning score must be greater than losing score.'),
          backgroundColor: ArmSphereThemeTokens.of(context).combatCrimson,
        ),
      );
      return;
    }

    HapticFeedback.mediumImpact();
    setState(() => _submitting = true);

    final myScore = _iWon ? _winnerScore : _loserScore;
    final oppScore = _iWon ? _loserScore : _winnerScore;
    final scoreLine = '$myScore-$oppScore';
    final idempotencyKey =
        'peer_${widget.opponentId}_${_arm}_${DateTime.now().millisecondsSinceEpoch}';

    try {
      await ref.read(matchRepositoryProvider).proposePeerMatch(
            opponentId: widget.opponentId,
            arm: _arm,
            scoreLine: scoreLine,
            winnerSide: _iWon ? 'CHALLENGER' : 'OPPONENT',
            scorePerspective: 'CORNER_ORDERED',
            formatRounds: _formatRounds,
            idempotencyKey: idempotencyKey,
          );
      ref.invalidate(liveMatchesProvider);
      ref.invalidate(athleteProfileProvider);
      ref.invalidate(rankingsProvider);

      if (!mounted) return;
      final tokens = ArmSphereThemeTokens.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text(
            'Sent! Waiting for your opponent to confirm.',
          ),
          backgroundColor: tokens.semanticEmerald,
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      final tokens = ArmSphereThemeTokens.of(context);
      HapticFeedback.heavyImpact();
      final msg = _extractApiError(e);
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text(msg),
          backgroundColor: tokens.combatCrimson,
        ),
      );
      _checkEligibility();
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  void _openRefereeHandoff() {
    HapticFeedback.selectionClick();
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.push('/referee/submit');
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final authProfile = ref.watch(authProvider).userProfile ?? const {};
    final selfProfile =
        ref.watch(athleteProfileProvider).valueOrNull ?? authProfile;

    final myName = (selfProfile['displayName'] ??
            selfProfile['fullName'] ??
            selfProfile['name'] ??
            'You')
        .toString();
    final myAvatar =
        (selfProfile['avatarUrl'] ?? selfProfile['profilePhoto'])?.toString();

    final opp = widget.opponentInitialData;
    final oppName = (opp?['displayName'] ??
            opp?['fullName'] ??
            opp?['name'] ??
            'Opponent')
        .toString();
    final oppAvatar =
        (opp?['avatarUrl'] ?? opp?['profilePhoto'])?.toString();

    final myScore = _iWon ? _winnerScore : _loserScore;
    final oppScore = _iWon ? _loserScore : _winnerScore;

    return Scaffold(
      backgroundColor: tokens.canvas,
      appBar: AppBar(
        backgroundColor: tokens.canvas,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: tokens.textPrimary),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Row(
          children: [
            Flexible(
              child: Text(
                '1v1 Match',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: tokens.textPure,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: tokens.combatSteelBlue.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: tokens.combatSteelBlue.withValues(alpha: 0.48),
                ),
              ),
              child: Text(
                'Peer • Casual ELO',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (constraints.maxHeight - 18).clamp(0.0, double.infinity),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Upper compact controls block
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // 1. Face-off Corner Strip (Side-by-side Red vs Blue)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.cardSurface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: tokens.cardBorder),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: _CornerCompetitorTile(
                                  name: myName,
                                  cornerLabel: 'YOU • RED',
                                  avatarUrl: myAvatar,
                                  accentColor: tokens.combatCrimson,
                                  tokens: tokens,
                                  isWinner: _iWon,
                                ),
                              ),
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 6),
                                child: Column(
                                  children: [
                                    TabularMetricText(
                                      '$myScore : $oppScore',
                                      key: const ValueKey('peer_score_preview'),
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 18,
                                        fontWeight: FontWeight.w900,
                                        color: tokens.primaryAccent,
                                      ),
                                    ),
                                    Text(
                                      'VS',
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                        color: tokens.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Expanded(
                                child: _CornerCompetitorTile(
                                  name: oppName,
                                  cornerLabel: 'OPP • BLUE',
                                  avatarUrl: oppAvatar,
                                  accentColor: tokens.combatSteelBlue,
                                  tokens: tokens,
                                  isWinner: !_iWon,
                                  alignEnd: true,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),

                        // 2. Live Cooldown / Daily Cap Eligibility Banner
                        Container(
                          key: const ValueKey('peer_eligibility_banner'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 7,
                          ),
                          decoration: BoxDecoration(
                            color: (_eligible
                                    ? tokens.semanticEmerald
                                    : tokens.semanticAmber)
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: (_eligible
                                      ? tokens.semanticEmerald
                                      : tokens.semanticAmber)
                                  .withValues(alpha: 0.42),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                _checkingEligibility
                                    ? Icons.hourglass_top_rounded
                                    : (_eligible
                                        ? Icons.check_circle_outline_rounded
                                        : Icons.schedule_rounded),
                                size: 15,
                                color: _eligible
                                    ? tokens.semanticEmerald
                                    : tokens.semanticAmber,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _checkingEligibility
                                      ? 'Checking match eligibility…'
                                      : (_eligible
                                          ? 'Eligible • Updates Overall ELO only (Official ELO untouched)'
                                          : (_eligibilityMessage ??
                                              'Cooldown or daily limit reached for this matchup.')),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontBody,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: _eligible
                                        ? tokens.textSecondary
                                        : tokens.semanticAmber,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),

                        // 3. Arm Selector
                        _SectionMiniLabel(label: 'ARM', tokens: tokens),
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            Expanded(
                              child: _CompactToggleButton(
                                key: const ValueKey('peer_arm_right'),
                                label: 'Right Arm',
                                selected: _arm == 'RIGHT',
                                accentColor: tokens.primaryAccent,
                                tokens: tokens,
                                onTap: () => _selectArm('RIGHT'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _CompactToggleButton(
                                key: const ValueKey('peer_arm_left'),
                                label: 'Left Arm',
                                selected: _arm == 'LEFT',
                                accentColor: tokens.combatSteelBlue,
                                tokens: tokens,
                                onTap: () => _selectArm('LEFT'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),

                        // 4. Format Chips (BO1 / BO3 / BO5 / BO7 / Custom)
                        _SectionMiniLabel(label: 'FORMAT', tokens: tokens),
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            for (int i = 0; i < _formatOptions.length; i++) ...[
                              if (i > 0) const SizedBox(width: 6),
                              Expanded(
                                child: _CompactToggleButton(
                                  key: ValueKey(
                                    'peer_format_${_formatOptions[i] ?? 'custom'}',
                                  ),
                                  label: _formatLabel(_formatOptions[i]),
                                  selected: _formatRounds == _formatOptions[i],
                                  accentColor: tokens.primaryAccent,
                                  tokens: tokens,
                                  fontSize: 11,
                                  verticalPadding: 8,
                                  onTap: () => _selectFormat(_formatOptions[i]),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 10),

                        // 5. Winner Toggle
                        _SectionMiniLabel(label: 'WINNER', tokens: tokens),
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            Expanded(
                              child: _CompactToggleButton(
                                key: const ValueKey('peer_winner_me'),
                                label: 'You Won',
                                selected: _iWon,
                                accentColor: tokens.combatCrimson,
                                tokens: tokens,
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setState(() => _iWon = true);
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _CompactToggleButton(
                                key: const ValueKey('peer_winner_opponent'),
                                label: 'Opponent Won',
                                selected: !_iWon,
                                accentColor: tokens.combatSteelBlue,
                                tokens: tokens,
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setState(() => _iWon = false);
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),

                        // 6. Score Selector (Dynamic pills for BOx or Steppers for Custom)
                        _SectionMiniLabel(label: 'SCORE', tokens: tokens),
                        const SizedBox(height: 5),
                        if (_formatRounds != null)
                          Row(
                            children: [
                              for (final loser in _possibleLoserScores(_formatRounds!)) ...[
                                if (loser > 0) const SizedBox(width: 6),
                                Expanded(
                                  child: _CompactToggleButton(
                                    key: ValueKey('peer_score_pill_${_winnerScore}_$loser'),
                                    label: '$_winnerScore–$loser',
                                    selected: _loserScore == loser,
                                    accentColor: tokens.primaryAccent,
                                    tokens: tokens,
                                    verticalPadding: 9,
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      setState(() => _loserScore = loser);
                                    },
                                  ),
                                ),
                              ],
                            ],
                          )
                        else
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.cardSurface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: tokens.cardBorder),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: _ScoreStepper(
                                    label: 'Winner',
                                    value: _winnerScore,
                                    tokens: tokens,
                                    accentColor: tokens.primaryAccent,
                                    onDecrement: _winnerScore > _loserScore + 1
                                        ? () => setState(() => _winnerScore--)
                                        : null,
                                    onIncrement: _winnerScore < 99
                                        ? () => setState(() => _winnerScore++)
                                        : null,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: _ScoreStepper(
                                    label: 'Loser',
                                    value: _loserScore,
                                    tokens: tokens,
                                    accentColor: tokens.textSecondary,
                                    onDecrement: _loserScore > 0
                                        ? () => setState(() => _loserScore--)
                                        : null,
                                    onIncrement: _loserScore + 1 < _winnerScore
                                        ? () => setState(() => _loserScore++)
                                        : null,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),

                    // Lower CTA + Referee handoff footer
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            height: 48,
                            child: ElevatedButton.icon(
                              key: const ValueKey('peer_send_confirmation_btn'),
                              onPressed: (_submitting || !_eligible) ? null : _submit,
                              icon: _submitting
                                  ? SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: tokens.canvas,
                                      ),
                                    )
                                  : const Icon(Icons.send_rounded, size: 17),
                              label: Text(
                                _submitting
                                    ? 'SENDING…'
                                    : 'Send for Confirmation',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 0.4,
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: tokens.primaryAccent,
                                foregroundColor: tokens.canvas,
                                disabledBackgroundColor:
                                    tokens.cardBorder.withValues(alpha: 0.7),
                                disabledForegroundColor: tokens.textMuted,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Center(
                            child: TextButton.icon(
                              key: const ValueKey('peer_assign_referee_link'),
                              onPressed: _openRefereeHandoff,
                              icon: Icon(
                                Icons.sports_score_rounded,
                                size: 15,
                                color: tokens.textSecondary,
                              ),
                              label: Text(
                                'Have a Referee? Assign Referee',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontBody,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: tokens.textSecondary,
                                ),
                              ),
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
      ),
    );
  }
}

class _SectionMiniLabel extends StatelessWidget {
  final String label;
  final ArmSphereThemeTokens tokens;

  const _SectionMiniLabel({required this.label, required this.tokens});

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: TextStyle(
        fontFamily: AppTheme.fontDisplay,
        fontSize: 10,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.0,
        color: tokens.textMuted,
      ),
    );
  }
}

class _CornerCompetitorTile extends StatelessWidget {
  final String name;
  final String cornerLabel;
  final String? avatarUrl;
  final Color accentColor;
  final ArmSphereThemeTokens tokens;
  final bool isWinner;
  final bool alignEnd;

  const _CornerCompetitorTile({
    required this.name,
    required this.cornerLabel,
    required this.avatarUrl,
    required this.accentColor,
    required this.tokens,
    required this.isWinner,
    this.alignEnd = false,
  });

  @override
  Widget build(BuildContext context) {
    final avatar = MythicFighterAvatar(
      imageUrl: avatarUrl,
      initial: name.isNotEmpty ? name[0].toUpperCase() : 'A',
      size: 36,
      borderColor: isWinner ? accentColor : tokens.cardBorder,
      borderWidth: isWinner ? 2.0 : 1.0,
    );
    final info = Expanded(
      child: Column(
        crossAxisAlignment:
            alignEnd ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            cornerLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 9,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
              color: accentColor,
            ),
          ),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: tokens.textPure,
            ),
          ),
        ],
      ),
    );
    return Row(
      children: alignEnd
          ? [info, const SizedBox(width: 8), avatar]
          : [avatar, const SizedBox(width: 8), info],
    );
  }
}

class _CompactToggleButton extends StatelessWidget {
  final String label;
  final bool selected;
  final Color accentColor;
  final ArmSphereThemeTokens tokens;
  final VoidCallback onTap;
  final double fontSize;
  final double verticalPadding;

  const _CompactToggleButton({
    super.key,
    required this.label,
    required this.selected,
    required this.accentColor,
    required this.tokens,
    required this.onTap,
    this.fontSize = 12,
    this.verticalPadding = 10,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? accentColor.withValues(alpha: 0.16)
          : tokens.cardSurface,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: 6,
            vertical: verticalPadding,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected
                  ? accentColor.withValues(alpha: 0.72)
                  : tokens.cardBorder,
              width: selected ? 1.4 : 1.0,
            ),
          ),
          alignment: Alignment.center,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: fontSize,
                fontWeight: FontWeight.w800,
                color: selected ? tokens.textPure : tokens.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ScoreStepper extends StatelessWidget {
  final String label;
  final int value;
  final ArmSphereThemeTokens tokens;
  final Color accentColor;
  final VoidCallback? onDecrement;
  final VoidCallback? onIncrement;

  const _ScoreStepper({
    required this.label,
    required this.value,
    required this.tokens,
    required this.accentColor,
    required this.onDecrement,
    required this.onIncrement,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: tokens.textMuted,
                ),
              ),
              TabularMetricText(
                '$value',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: accentColor,
                ),
              ),
            ],
          ),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: onDecrement,
              icon: const Icon(Icons.remove_circle_outline_rounded, size: 20),
              color: onDecrement != null ? tokens.textPrimary : tokens.textMuted,
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: onIncrement,
              icon: const Icon(Icons.add_circle_outline_rounded, size: 20),
              color: onIncrement != null ? accentColor : tokens.textMuted,
            ),
          ],
        ),
      ],
    );
  }
}
