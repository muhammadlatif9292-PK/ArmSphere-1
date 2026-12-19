import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/athlete_provider.dart';
import '../../../core/providers/dependency_providers.dart';
import '../../../core/providers/live_matches_provider.dart';
import '../../../core/providers/notification_provider.dart';
import '../../../core/providers/rankings_provider.dart';
import '../../../core/providers/state_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/mythic_fighter_avatar.dart';
import '../../../core/widgets/mythic_typography.dart';

/// Bottom sheet allowing an athlete to **Confirm**, **Correct Score**
/// (counter-proposal, max 3 rounds), or **Decline** a pending 1v1 peer match.
///
/// Uses opaque `tokens.modalSurface` with zero `BackdropFilter` inside scrollables.
class PeerMatchConfirmationSheet extends ConsumerStatefulWidget {
  final Map<String, dynamic> matchData;

  const PeerMatchConfirmationSheet({
    super.key,
    required this.matchData,
  });

  static Future<bool?> show(
    BuildContext context, {
    required Map<String, dynamic> matchData,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PeerMatchConfirmationSheet(matchData: matchData),
    );
  }

  @override
  ConsumerState<PeerMatchConfirmationSheet> createState() =>
      _PeerMatchConfirmationSheetState();
}

class _PeerMatchConfirmationSheetState
    extends ConsumerState<PeerMatchConfirmationSheet> {
  bool _submitting = false;
  bool _showCounterEditor = false;
  late bool _challengerWon;
  late int _scoreA;
  late int _scoreB;
  final TextEditingController _noteController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final m = widget.matchData;
    final parsed = _parseScoreLine(m['scoreLine']?.toString());
    _scoreA = parsed.$1;
    _scoreB = parsed.$2;
    final challengerId =
        (m['challengerId'] ?? m['athleteAId'] ?? '').toString();
    final winnerId = (m['winnerId'] ?? '').toString();
    if (winnerId.isNotEmpty && challengerId.isNotEmpty) {
      _challengerWon = winnerId == challengerId;
    } else {
      _challengerWon = _scoreA >= _scoreB;
    }
    if (_scoreA == _scoreB) {
      _scoreA = _challengerWon ? 1 : 0;
      _scoreB = _challengerWon ? 0 : 1;
    }
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  (int, int) _parseScoreLine(String? raw) {
    if (raw == null || raw.trim().isEmpty) return (1, 0);
    final match = RegExp(r'(\d+)\s*[-:–]\s*(\d+)').firstMatch(raw);
    if (match == null) return (1, 0);
    return (
      int.tryParse(match.group(1) ?? '1') ?? 1,
      int.tryParse(match.group(2) ?? '0') ?? 0,
    );
  }

  void _invalidateAfterAction() {
    ref.invalidate(liveMatchesProvider);
    ref.invalidate(athleteProfileProvider);
    ref.invalidate(rankingsProvider);
    ref.invalidate(notificationProvider);
  }

  String _extractError(Object error) {
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map) {
        final msg = (data['message'] ?? data['error'])?.toString().trim();
        if (msg != null && msg.isNotEmpty) return msg;
      }
    }
    final raw = error.toString().replaceFirst('Exception: ', '').trim();
    return raw.isNotEmpty ? raw : 'Action could not be completed.';
  }

  Future<void> _confirm() async {
    final matchId = (widget.matchData['id'] ?? widget.matchData['matchId'] ?? '').toString();
    if (matchId.isEmpty || _submitting) return;
    HapticFeedback.mediumImpact();
    setState(() => _submitting = true);
    try {
      await ref.read(matchRepositoryProvider).confirmPeerMatch(matchId);
      _invalidateAfterAction();
      if (!mounted) return;
      final tokens = ArmSphereThemeTokens.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text('Peer match confirmed! Overall ELO updated.'),
          backgroundColor: tokens.semanticEmerald,
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      final tokens = ArmSphereThemeTokens.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text(_extractError(e)),
          backgroundColor: tokens.combatCrimson,
        ),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _counter() async {
    final matchId = (widget.matchData['id'] ?? widget.matchData['matchId'] ?? '').toString();
    if (matchId.isEmpty || _submitting) return;
    if (_scoreA == _scoreB) {
      final tokens = ArmSphereThemeTokens.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text('One side must have a higher score than the other.'),
          backgroundColor: tokens.combatCrimson,
        ),
      );
      return;
    }
    final high = _scoreA > _scoreB ? _scoreA : _scoreB;
    final low = _scoreA > _scoreB ? _scoreB : _scoreA;
    final nextScoreA = _challengerWon ? high : low;
    final nextScoreB = _challengerWon ? low : high;

    HapticFeedback.mediumImpact();
    setState(() => _submitting = true);
    try {
      await ref.read(matchRepositoryProvider).counterPeerMatch(
            matchId,
            scoreLine: '$nextScoreA-$nextScoreB',
            scorePerspective: 'CORNER_ORDERED',
            winnerSide: _challengerWon ? 'CHALLENGER' : 'OPPONENT',
            note: _noteController.text.trim(),
          );
      _invalidateAfterAction();
      if (!mounted) return;
      final tokens = ArmSphereThemeTokens.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text('Score correction sent to your opponent.'),
          backgroundColor: tokens.primaryAccent,
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      final tokens = ArmSphereThemeTokens.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text(_extractError(e)),
          backgroundColor: tokens.combatCrimson,
        ),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _decline() async {
    final matchId = (widget.matchData['id'] ?? widget.matchData['matchId'] ?? '').toString();
    if (matchId.isEmpty || _submitting) return;
    HapticFeedback.lightImpact();
    setState(() => _submitting = true);
    try {
      await ref.read(matchRepositoryProvider).declinePeerMatch(matchId);
      _invalidateAfterAction();
      if (!mounted) return;
      final tokens = ArmSphereThemeTokens.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text('Peer match proposal declined.'),
          backgroundColor: tokens.textMuted,
        ),
      );
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      final tokens = ArmSphereThemeTokens.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text(_extractError(e)),
          backgroundColor: tokens.combatCrimson,
        ),
      );
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final m = widget.matchData;
    final nameA =
        (m['challengerName'] ?? m['athleteAName'] ?? 'Red Corner').toString();
    final nameB =
        (m['opponentName'] ?? m['athleteBName'] ?? 'Blue Corner').toString();
    final avatarA =
        (m['challengerAvatarUrl'] ?? m['athleteAAvatarUrl'])?.toString();
    final avatarB =
        (m['opponentAvatarUrl'] ?? m['athleteBAvatarUrl'])?.toString();
    final arm = (m['arm'] ?? 'RIGHT').toString().toUpperCase();
    final armLabel = arm == 'LEFT' ? 'Left Arm' : 'Right Arm';
    final formatRounds = m['formatRounds'];
    final formatLabel =
        formatRounds is num ? 'BO${formatRounds.toInt()}' : 'Custom';
    final counterRound = (m['counterRound'] as num?)?.toInt() ?? 0;
    final maxCounterRounds = (m['maxCounterRounds'] as num?)?.toInt() ?? 3;
    final canCounter = counterRound < maxCounterRounds;
    final note = (m['lastProposalNote'] ?? m['note'])?.toString().trim();

    final high = _scoreA > _scoreB ? _scoreA : _scoreB;
    final low = _scoreA > _scoreB ? _scoreB : _scoreA;
    final displayA = _challengerWon ? high : low;
    final displayB = _challengerWon ? low : high;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: BoxDecoration(
          color: tokens.modalSurface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border.all(color: tokens.cardBorder),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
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
                const SizedBox(height: 12),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.combatSteelBlue.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: tokens.combatSteelBlue.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Text(
                        'PEER',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.8,
                          color: tokens.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Confirm 1v1 Result',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: tokens.textPure,
                        ),
                      ),
                    ),
                    if (counterRound > 0)
                      Container(
                        key: const ValueKey('peer_counter_round_badge'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.semanticAmber.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: tokens.semanticAmber.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Text(
                          'Counter $counterRound/$maxCounterRounds',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: tokens.semanticAmber,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),

                // Score Card
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: tokens.cardSurface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: tokens.cardBorder),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              children: [
                                MythicFighterAvatar(
                                  imageUrl: avatarA,
                                  initial: nameA.isNotEmpty ? nameA[0].toUpperCase() : 'R',
                                  size: 40,
                                  borderColor: tokens.combatCrimson,
                                  borderWidth: _challengerWon ? 2 : 1,
                                ),
                                const SizedBox(height: 5),
                                StaticSafeNameText(
                                  nameA,
                                  maxLines: 1,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.textPure,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Column(
                              children: [
                                TabularMetricText(
                                  '$displayA : $displayB',
                                  key: const ValueKey('peer_confirm_score'),
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 24,
                                    fontWeight: FontWeight.w900,
                                    color: tokens.primaryAccent,
                                  ),
                                ),
                                Text(
                                  '$armLabel • $formatLabel',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: tokens.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: Column(
                              children: [
                                MythicFighterAvatar(
                                  imageUrl: avatarB,
                                  initial: nameB.isNotEmpty ? nameB[0].toUpperCase() : 'B',
                                  size: 40,
                                  borderColor: tokens.combatSteelBlue,
                                  borderWidth: !_challengerWon ? 2 : 1,
                                ),
                                const SizedBox(height: 5),
                                StaticSafeNameText(
                                  nameB,
                                  maxLines: 1,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: tokens.textPure,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (note != null && note.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: tokens.canvas.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '“$note”',
                            style: TextStyle(
                              fontSize: 12,
                              fontStyle: FontStyle.italic,
                              color: tokens.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                // Clarity banner
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.combatSteelBlue.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: tokens.combatSteelBlue.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.verified_user_outlined,
                        size: 16,
                        color: tokens.textSecondary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Official Verified ELO unaffected • Updates Overall ELO only.',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: tokens.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                if (_showCounterEditor) ...[
                  const SizedBox(height: 12),
                  Container(
                    key: const ValueKey('peer_counter_editor'),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: tokens.cardSurface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: tokens.semanticAmber.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () =>
                                    setState(() => _challengerWon = true),
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: _challengerWon
                                      ? tokens.combatCrimson
                                          .withValues(alpha: 0.18)
                                      : null,
                                  side: BorderSide(
                                    color: _challengerWon
                                        ? tokens.combatCrimson
                                        : tokens.cardBorder,
                                  ),
                                ),
                                child: Text(
                                  nameA,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () =>
                                    setState(() => _challengerWon = false),
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: !_challengerWon
                                      ? tokens.combatSteelBlue
                                          .withValues(alpha: 0.18)
                                      : null,
                                  side: BorderSide(
                                    color: !_challengerWon
                                        ? tokens.combatSteelBlue
                                        : tokens.cardBorder,
                                  ),
                                ),
                                child: Text(
                                  nameB,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            _MiniScoreAdjust(
                              label: 'Win',
                              value: high,
                              tokens: tokens,
                              onMinus: high > low + 1
                                  ? () => setState(() {
                                        _scoreA = high - 1;
                                        _scoreB = low;
                                      })
                                  : null,
                              onPlus: high < 99
                                  ? () => setState(() {
                                        _scoreA = high + 1;
                                        _scoreB = low;
                                      })
                                  : null,
                            ),
                            _MiniScoreAdjust(
                              label: 'Lose',
                              value: low,
                              tokens: tokens,
                              onMinus: low > 0
                                  ? () => setState(() {
                                        _scoreA = high;
                                        _scoreB = low - 1;
                                      })
                                  : null,
                              onPlus: low + 1 < high
                                  ? () => setState(() {
                                        _scoreA = high;
                                        _scoreB = low + 1;
                                      })
                                  : null,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _noteController,
                          maxLength: 140,
                          decoration: const InputDecoration(
                            hintText: 'Optional note (e.g. "I won round 2")',
                            isDense: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),

                if (!_showCounterEditor)
                  SizedBox(
                    height: 48,
                    child: ElevatedButton.icon(
                      key: const ValueKey('peer_confirm_result_btn'),
                      onPressed: _submitting ? null : _confirm,
                      icon: _submitting
                          ? SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: tokens.canvas,
                              ),
                            )
                          : const Icon(Icons.check_circle_rounded, size: 18),
                      label: const Text(
                        'Confirm Result',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w900,
                          fontSize: 13.5,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: tokens.primaryAccent,
                        foregroundColor: tokens.canvas,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  )
                else
                  SizedBox(
                    height: 48,
                    child: ElevatedButton.icon(
                      key: const ValueKey('peer_send_counter_btn'),
                      onPressed: _submitting ? null : _counter,
                      icon: const Icon(Icons.edit_rounded, size: 17),
                      label: const Text(
                        'Send Correction',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w900,
                          fontSize: 13.5,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: tokens.semanticAmber,
                        foregroundColor: tokens.canvas,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        key: const ValueKey('peer_correct_score_btn'),
                        onPressed: (_submitting || !canCounter)
                            ? null
                            : () => setState(
                                  () => _showCounterEditor = !_showCounterEditor,
                                ),
                        child: Text(
                          _showCounterEditor
                              ? 'Cancel Edit'
                              : (canCounter ? 'Correct Score' : 'Limit Reached'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        key: const ValueKey('peer_decline_btn'),
                        onPressed: _submitting ? null : _decline,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: tokens.combatCrimson,
                          side: BorderSide(
                            color: tokens.combatCrimson.withValues(alpha: 0.5),
                          ),
                        ),
                        child: const Text('Decline / Cancel'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniScoreAdjust extends StatelessWidget {
  final String label;
  final int value;
  final ArmSphereThemeTokens tokens;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;

  const _MiniScoreAdjust({
    required this.label,
    required this.value,
    required this.tokens,
    this.onMinus,
    this.onPlus,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '$label ',
          style: TextStyle(fontSize: 11, color: tokens.textSecondary),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          onPressed: onMinus,
          icon: const Icon(Icons.remove_circle_outline, size: 19),
        ),
        TabularMetricText(
          '$value',
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 16,
            fontWeight: FontWeight.w900,
            color: tokens.textPure,
          ),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          onPressed: onPlus,
          icon: const Icon(Icons.add_circle_outline, size: 19),
        ),
      ],
    );
  }
}
