// lib/features/admin/screens/admin_arena_ops_screen.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/admin_provider.dart';
import '../../../core/providers/tournament_provider.dart';
import '../../../core/security/admin_permissions.dart';
import '../../../core/security/high_stakes_action_guard.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/display_formatters.dart';
import '../../../core/widgets/app_empty_state.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_slash_painter.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/status_chip.dart';
import '../../auth/providers/auth_provider.dart';
import '../widgets/admin_crystal_widgets.dart';

/// Tab 3 (`Arena Ops` — `/tournaments` in Admin Mode):
/// Competition Integrity, Championship Belts, and Tournament Operations with 3 segments:
/// 0. `Match Oversight` (Official Score Correction & Match Voiding with ELO Recalculation)
/// 1. `Belt Titles` (Create Championship Belt, Lineage Timeline, Vacate/Strip Belt, Pending Challenges)
/// 2. `Tournaments` (Direct Operational Console Launch for Weigh-Ins, Brackets & Podium Ceremonies)
class AdminArenaOpsScreen extends ConsumerStatefulWidget {
  const AdminArenaOpsScreen({super.key});

  @override
  ConsumerState<AdminArenaOpsScreen> createState() =>
      _AdminArenaOpsScreenState();
}

class _AdminArenaOpsScreenState extends ConsumerState<AdminArenaOpsScreen> {
  final TextEditingController _matchSearchCtrl = TextEditingController();
  String _matchSearch = '';
  String _matchStatusFilter = '';

  @override
  void dispose() {
    _matchSearchCtrl.dispose();
    super.dispose();
  }

  void _refreshSegment(int segment) {
    if (segment == 0) {
      ref.invalidate(adminMatchesProvider);
    } else if (segment == 1) {
      ref.invalidate(adminChampionshipTitlesProvider);
      ref.invalidate(adminPendingChallengesProvider);
    } else {
      ref.invalidate(tournamentProvider);
    }
  }

  // ===========================================================================
  // MATCH SCORE PARSER & OVERRIDE / VOID BOTTOM SHEET
  // ===========================================================================
  int parseScore(dynamic match, int playerIndex) {
    if (match == null) return 0;
    if (playerIndex == 0) {
      final canonicalA = match['parsedScoreA'] ?? match['scoreA'];
      if (canonicalA != null) {
        return int.tryParse(canonicalA.toString()) ?? 0;
      }
    }
    if (playerIndex == 1) {
      final canonicalB = match['parsedScoreB'] ?? match['scoreB'];
      if (canonicalB != null) {
        return int.tryParse(canonicalB.toString()) ?? 0;
      }
    }

    final scoreLine = match['scoreLine']?.toString() ?? '';
    final parts = scoreLine.split(RegExp(r'[\s\-:]+'));
    if (parts.length > playerIndex) {
      return int.tryParse(parts[playerIndex].trim()) ?? 0;
    }
    return 0;
  }

  Future<void> _openMatchOverrideSheet({
    required Map<String, dynamic> match,
    required String activeRole,
    required String? jurisdiction,
  }) async {
    final String matchId = match['id']?.toString() ?? '';
    final String athleteAId = match['athleteAId']?.toString() ??
        match['challengerId']?.toString() ??
        'athlete_a';
    final String athleteBId = match['athleteBId']?.toString() ??
        match['opponentId']?.toString() ??
        'athlete_b';
    final String athleteAName = match['athleteAName']?.toString() ??
        match['challengerName']?.toString() ??
        (match['athleteA'] is Map
            ? match['athleteA']['displayName']?.toString()
            : null) ??
        (match['challenger'] is Map
            ? match['challenger']['displayName']?.toString()
            : null) ??
        'Red Corner Athlete';
    final String athleteBName = match['athleteBName']?.toString() ??
        match['opponentName']?.toString() ??
        (match['athleteB'] is Map
            ? match['athleteB']['displayName']?.toString()
            : null) ??
        (match['opponent'] is Map
            ? match['opponent']['displayName']?.toString()
            : null) ??
        'Blue Corner Athlete';

    final scoreACtrl = TextEditingController(
      text: parseScore(match, 0).toString(),
    );
    final scoreBCtrl = TextEditingController(
      text: parseScore(match, 1).toString(),
    );
    final reasonCtrl = TextEditingController();
    final weighInRegIdCtrl = TextEditingController(
      text: match['registrationId']?.toString() ?? athleteAId,
    );
    final weighInKgCtrl = TextEditingController(
      text: (match['weighInKg'] ?? '85.0').toString(),
    );
    String weighInStatus = 'PASSED';
    String? inspectedSummary;
    String selectedWinnerId =
        match['winnerId']?.toString() ?? athleteAId;
    if (selectedWinnerId != athleteAId && selectedWinnerId != athleteBId) {
      selectedWinnerId = athleteAId;
    }

    bool isSubmitting = false;

    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final tokens = ArmSphereThemeTokens.of(ctx);
            return CrystalModalSheet(
              title: 'MATCH INTEGRITY & SCORE OVERRIDE',
              subtitle: '$athleteAName vs. $athleteBName',
              headerIcon: Icons.tune_rounded,
              primaryActionLabel: 'Commit Score Correction',
              primaryActionIcon: Icons.check_circle_rounded,
              isPrimaryLoading: isSubmitting,
              secondaryActionLabel: 'Cancel',
              onPrimaryAction: () async {
                final reason = reasonCtrl.text.trim();
                if (reason.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    CrystalSnackBar(
                      content: const Text(
                        'An official audit reason is mandatory to override match results.',
                      ),
                      backgroundColor: tokens.combatCrimson,
                    ),
                  );
                  return;
                }
                final confirmation =
                    await ref.read(highStakesActionGuardProvider).confirm(
                          context: ctx,
                          action: HighStakesActionType.matchResultOverride48h,
                          summary:
                              'Override official match score for $athleteAName vs. $athleteBName',
                        );
                if (!confirmation.confirmed) {
                  if (mounted && confirmation.message != null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      CrystalSnackBar(content: Text(confirmation.message!)),
                    );
                  }
                  return;
                }
                setSheetState(() => isSubmitting = true);
                try {
                  await ref.read(adminRepositoryProvider).correctMatchResult(
                        matchId: matchId,
                        winnerId: selectedWinnerId,
                        scoreA: int.tryParse(scoreACtrl.text.trim()) ?? 0,
                        scoreB: int.tryParse(scoreBCtrl.text.trim()) ?? 0,
                        reason: reason,
                      );
                  ref.invalidate(adminMatchesProvider);
                  await AdminCrossAppSync.syncMatchMutations(ref);
                  if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      CrystalSnackBar(
                        content: const Text(
                          'Official match score corrected and ELO ratings recalculated.',
                        ),
                        backgroundColor: tokens.semanticEmerald,
                      ),
                    );
                  }
                } catch (e) {
                  setSheetState(() => isSubmitting = false);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      CrystalSnackBar(
                        content: Text('Match override failed: $e'),
                        backgroundColor: tokens.combatCrimson,
                      ),
                    );
                  }
                }
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if ((match['status'] ?? '').toString().toUpperCase() ==
                          'OVERRIDDEN' ||
                      match['isOverride'] == true ||
                      match['overridesMatchId'] != null ||
                      (match['overrideReason'] != null &&
                          match['overrideReason']
                              .toString()
                              .trim()
                              .isNotEmpty)) ...[
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: tokens.denseCardSurface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: tokens.combatCrimson.withValues(alpha: 0.45),
                          width: 1.0,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2.5,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.combatCrimson
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color: tokens.combatCrimson
                                        .withValues(alpha: 0.45),
                                  ),
                                ),
                                child: Text(
                                  (match['status'] ?? '')
                                              .toString()
                                              .toUpperCase() ==
                                          'OVERRIDDEN'
                                      ? 'SUPERSEDED BOUT (OVERRIDDEN)'
                                      : 'OFFICIAL REFEREE OVERRIDE',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    color: tokens.combatCrimson,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                              ),
                              const Spacer(),
                              Text(
                                'Ref: ${(match['overriddenByRefereeName'] ?? match['refereeName'] ?? 'Assigned Official')}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.primaryAccent,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            (match['status'] ?? '').toString().toUpperCase() ==
                                    'OVERRIDDEN'
                                ? 'Original Score: ${match['scoreLine'] ?? 'Not Recorded'}  →  Replaced by: ${match['replacedByScore'] ?? 'Override'}'
                                : 'Overrode Prior Score: ${match['previousScore'] ?? 'Prior'}  →  New Score: ${match['scoreLine'] ?? 'Not Recorded'}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: tokens.textPure,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          if (match['supersededByMatchId'] != null ||
                              match['overridesMatchId'] != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              match['supersededByMatchId'] != null
                                  ? 'Replacement Match ID: ${match['supersededByMatchId']}'
                                  : 'Superseded Match ID: ${match['overridesMatchId']}',
                              style: TextStyle(
                                fontSize: 11,
                                color: tokens.textMuted,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                          if ((match['overrideReason'] ?? '')
                              .toString()
                              .trim()
                              .isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: tokens.recessedSurface,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: tokens.cardBorder,
                                  width: 1.0,
                                ),
                              ),
                              child: Text(
                                '"${match['overrideReason'].toString().trim()}"',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontStyle: FontStyle.italic,
                                  color: tokens.textSecondary,
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  Text(
                    'SELECT OFFICIAL WINNER',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: tokens.primaryAccent,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: CrystalActionButton(
                          label: athleteAName,
                          icon: Icons.emoji_events_rounded,
                          isPrimary: selectedWinnerId == athleteAId,
                          accentColor: tokens.primaryAccent,
                          onTap: () => setSheetState(
                            () => selectedWinnerId = athleteAId,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: CrystalActionButton(
                          label: athleteBName,
                          icon: Icons.emoji_events_rounded,
                          isPrimary: selectedWinnerId == athleteBId,
                          accentColor: tokens.primaryAccent,
                          onTap: () => setSheetState(
                            () => selectedWinnerId = athleteBId,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: scoreACtrl,
                          keyboardType: TextInputType.number,
                          style: TextStyle(
                            color: tokens.textPure,
                            fontSize: 14,
                          ),
                          decoration: CrystalModalSheet.inputDecoration(
                            labelText: '$athleteAName Score',
                            tokens: tokens,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: scoreBCtrl,
                          keyboardType: TextInputType.number,
                          style: TextStyle(
                            color: tokens.textPure,
                            fontSize: 14,
                          ),
                          decoration: CrystalModalSheet.inputDecoration(
                            labelText: '$athleteBName Score',
                            tokens: tokens,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: reasonCtrl,
                    maxLines: 3,
                    style: TextStyle(
                      color: tokens.textPure,
                      fontSize: 13.5,
                    ),
                    decoration: CrystalModalSheet.inputDecoration(
                      labelText: 'Mandatory Audit Reason',
                      hintText:
                          'Cite video replay review, referee scorepad error, or arbitration ruling...',
                      tokens: tokens,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Divider(color: tokens.cardBorder),
                  const SizedBox(height: 10),
                  CrystalActionButton(
                    label: 'VOID MATCH & REVERT ELO IMPACT',
                    icon: Icons.cancel_rounded,
                    fullWidth: true,
                    accentColor: tokens.combatCrimson,
                    isLoading: isSubmitting,
                    onTap: () async {
                      final reason = reasonCtrl.text.trim();
                      if (reason.isEmpty) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          CrystalSnackBar(
                            content: const Text(
                              'Enter an official audit reason before voiding a sanctioned match.',
                            ),
                            backgroundColor: tokens.combatCrimson,
                          ),
                        );
                        return;
                      }
                      setSheetState(() => isSubmitting = true);
                      try {
                        await ref.read(adminRepositoryProvider).voidMatch(
                              matchId: matchId,
                              reason: reason,
                            );
                        ref.invalidate(adminMatchesProvider);
                        await AdminCrossAppSync.syncMatchMutations(ref);
                        if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            CrystalSnackBar(
                              content: const Text(
                                'Match voided and ELO rating changes reverted.',
                              ),
                              backgroundColor: tokens.semanticAmber,
                            ),
                          );
                        }
                        } catch (e) {
                          setSheetState(() => isSubmitting = false);
                        }
                      },
                    ),
                    const SizedBox(height: 16),
                    Divider(color: tokens.cardBorder),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'OFFICIAL WEIGH-IN & LEDGER OVERRIDE',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                            color: tokens.primaryAccent,
                          ),
                        ),
                        CrystalHeaderActionPill(
                          label: 'INSPECT BOUT',
                          icon: Icons.fact_check_rounded,
                          accentColor: tokens.combatSteelBlue,
                          onTap: () async {
                            try {
                              final data = await ref
                                  .read(adminRepositoryProvider)
                                  .inspectMatch(matchId);
                              setSheetState(() {
                                inspectedSummary =
                                    'Verified Bout #${matchId.length > 6 ? matchId.substring(0, 6) : matchId} • Status: ${data['status'] ?? match['status'] ?? 'VERIFIED'}';
                              });
                            } catch (_) {
                              setSheetState(() {
                                inspectedSummary =
                                    'Bout #${matchId.length > 6 ? matchId.substring(0, 6) : matchId} • Status: ${match['status'] ?? 'COMPLETED'}';
                              });
                            }
                          },
                        ),
                      ],
                    ),
                    if (inspectedSummary != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        inspectedSummary!,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: tokens.combatSteelBlue,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextField(
                            controller: weighInRegIdCtrl,
                            style: TextStyle(
                              color: tokens.textPure,
                              fontSize: 13,
                            ),
                            decoration: CrystalModalSheet.inputDecoration(
                              labelText: 'Registration / Athlete ID',
                              tokens: tokens,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: weighInKgCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            style: TextStyle(
                              color: tokens.textPure,
                              fontSize: 13,
                            ),
                            decoration: CrystalModalSheet.inputDecoration(
                              labelText: 'Weight (kg)',
                              tokens: tokens,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: CrystalActionButton(
                            label: 'WEIGH-IN PASS',
                            icon: Icons.check_circle_outline_rounded,
                            isPrimary: weighInStatus == 'PASSED',
                            accentColor: tokens.semanticEmerald,
                            onTap: () async {
                              setSheetState(() {
                                weighInStatus = 'PASSED';
                                isSubmitting = true;
                              });
                              try {
                                await ref
                                    .read(adminRepositoryProvider)
                                    .manageWeighIn(
                                      registrationId:
                                          weighInRegIdCtrl.text.trim(),
                                      weight: double.tryParse(
                                            weighInKgCtrl.text.trim(),
                                          ) ??
                                          85.0,
                                      status: 'PASSED',
                                    );
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    CrystalSnackBar(
                                      content: const Text(
                                        'Official weigh-in recorded as PASSED.',
                                      ),
                                      backgroundColor: tokens.semanticEmerald,
                                    ),
                                  );
                                }
                              } catch (_) {} finally {
                                setSheetState(() => isSubmitting = false);
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: CrystalActionButton(
                            label: 'WEIGH-IN FAIL',
                            icon: Icons.warning_amber_rounded,
                            isPrimary: weighInStatus == 'FAILED',
                            accentColor: tokens.semanticAmber,
                            onTap: () async {
                              setSheetState(() {
                                weighInStatus = 'FAILED';
                                isSubmitting = true;
                              });
                              try {
                                await ref
                                    .read(adminRepositoryProvider)
                                    .manageWeighIn(
                                      registrationId:
                                          weighInRegIdCtrl.text.trim(),
                                      weight: double.tryParse(
                                            weighInKgCtrl.text.trim(),
                                          ) ??
                                          85.0,
                                      status: 'FAILED',
                                    );
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    CrystalSnackBar(
                                      content: const Text(
                                        'Official weigh-in marked as FAILED.',
                                      ),
                                      backgroundColor: tokens.semanticAmber,
                                    ),
                                  );
                                }
                              } catch (_) {} finally {
                                setSheetState(() => isSubmitting = false);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
        );
      },
    );
  }

  // ===========================================================================
  // CREATE CHAMPIONSHIP BELT BOTTOM SHEET
  // ===========================================================================
  Future<void> _openCreateBeltSheet() async {
    final nameCtrl = TextEditingController();
    final weightCtrl = TextEditingController(text: '95kg');
    String selectedArm = 'RIGHT';
    String selectedDivision = 'SENIOR';
    bool isSubmitting = false;

    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final tokens = ArmSphereThemeTokens.of(ctx);
            return CrystalModalSheet(
              title: 'ESTABLISH CHAMPIONSHIP BELT',
              subtitle:
                  'Create an official national or divisional championship title',
              headerIcon: Icons.workspace_premium_rounded,
              primaryActionLabel: 'Create Belt',
              primaryActionIcon: Icons.emoji_events_rounded,
              isPrimaryLoading: isSubmitting,
              secondaryActionLabel: 'Cancel',
              onPrimaryAction: () async {
                if (nameCtrl.text.trim().isEmpty ||
                    weightCtrl.text.trim().isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    CrystalSnackBar(
                      content: const Text(
                        'Title name and weight class are required.',
                      ),
                      backgroundColor: tokens.combatCrimson,
                    ),
                  );
                  return;
                }
                setSheetState(() => isSubmitting = true);
                try {
                  await ref
                      .read(adminRepositoryProvider)
                      .createChampionshipTitle(
                        name: nameCtrl.text.trim(),
                        arm: selectedArm,
                        division: selectedDivision,
                        weightClass: weightCtrl.text.trim(),
                      );
                  ref.invalidate(adminChampionshipTitlesProvider);
                  await AdminCrossAppSync.syncChampionshipMutations(ref);
                  if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      CrystalSnackBar(
                        content: Text(
                          'Created championship belt "${nameCtrl.text.trim()}"',
                        ),
                        backgroundColor: tokens.semanticEmerald,
                      ),
                    );
                  }
                } catch (e) {
                  setSheetState(() => isSubmitting = false);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      CrystalSnackBar(
                        content: Text('Failed to create belt: $e'),
                        backgroundColor: tokens.combatCrimson,
                      ),
                    );
                  }
                }
              },
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: nameCtrl,
                    style: TextStyle(
                      color: tokens.textPure,
                      fontSize: 13.5,
                    ),
                    decoration: CrystalModalSheet.inputDecoration(
                      labelText: 'Championship Belt Title',
                      hintText:
                          'e.g., Pakistan National Heavyweight Right Arm Title',
                      tokens: tokens,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: selectedArm,
                          dropdownColor: tokens.modalSurface,
                          style: TextStyle(
                            color: tokens.textPure,
                            fontSize: 13.5,
                          ),
                          decoration: CrystalModalSheet.inputDecoration(
                            labelText: 'Arm Category',
                            tokens: tokens,
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'RIGHT',
                              child: Text('RIGHT ARM'),
                            ),
                            DropdownMenuItem(
                              value: 'LEFT',
                              child: Text('LEFT ARM'),
                            ),
                          ],
                          onChanged: (v) {
                            if (v != null) setSheetState(() => selectedArm = v);
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: selectedDivision,
                          dropdownColor: tokens.modalSurface,
                          style: TextStyle(
                            color: tokens.textPure,
                            fontSize: 13.5,
                          ),
                          decoration: CrystalModalSheet.inputDecoration(
                            labelText: 'Division',
                            tokens: tokens,
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'SENIOR',
                              child: Text('SENIOR PRO'),
                            ),
                            DropdownMenuItem(
                              value: 'JUNIOR',
                              child: Text('JUNIOR U21'),
                            ),
                            DropdownMenuItem(
                              value: 'FEMALE',
                              child: Text('WOMEN OPEN'),
                            ),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              setSheetState(() => selectedDivision = v);
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: weightCtrl,
                    style: TextStyle(
                      color: tokens.textPure,
                      fontSize: 13.5,
                    ),
                    decoration: CrystalModalSheet.inputDecoration(
                      labelText: 'Weight Class',
                      hintText: 'e.g., 75kg, 85kg, 95kg, 105kg, +105kg',
                      tokens: tokens,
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

  // ===========================================================================
  // BELT LINEAGE & VACATE/STRIP SHEET
  // ===========================================================================
  Future<void> _openBeltDetailSheet({
    required Map<String, dynamic> belt,
    required bool canManageChampionships,
  }) async {
    final String titleId = belt['id']?.toString() ?? '';
    final String titleName =
        belt['name']?.toString() ?? 'Championship Title';
    final String holderName = belt['currentHolderName']?.toString() ??
        (belt['currentHolder'] is Map
            ? belt['currentHolder']['displayName']?.toString()
            : null) ??
        'VACANT';
    final holderIdCtrl = TextEditingController(
      text: belt['currentHolderId']?.toString() ?? '',
    );
    final defenseMatchIdCtrl = TextEditingController();
    bool isSubmitting = false;

    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return Consumer(
          builder: (ctx, sheetRef, _) {
            final lineageAsync =
                sheetRef.watch(adminTitleLineageProvider(titleId));
            final lineage =
                lineageAsync.valueOrNull ?? const <Map<String, dynamic>>[];

            return StatefulBuilder(
              builder: (sCtx, setSheetState) {
                final tokens = ArmSphereThemeTokens.of(sCtx);
                Future<void> vacateOrStrip(String reasonCode) async {
                  setSheetState(() => isSubmitting = true);
                  try {
                    await ref
                        .read(adminRepositoryProvider)
                        .vacateChampionshipTitle(
                          titleId: titleId,
                          reason: reasonCode,
                        );
                    ref.invalidate(adminChampionshipTitlesProvider);
                    ref.invalidate(adminTitleLineageProvider(titleId));
                    await AdminCrossAppSync.syncChampionshipMutations(ref);
                    if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        CrystalSnackBar(
                          content: Text(
                            'Title "$titleName" marked $reasonCode',
                          ),
                          backgroundColor: tokens.semanticAmber,
                        ),
                      );
                    }
                  } catch (e) {
                    setSheetState(() => isSubmitting = false);
                  }
                }

                return CrystalModalSheet(
                  title: 'CHAMPIONSHIP LINEAGE & STATUS',
                  subtitle: '$titleName • Reigning: $holderName',
                  headerIcon: Icons.emoji_events_rounded,
                  secondaryActionLabel: 'Close',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (canManageChampionships) ...[
                        Text(
                          'CHAMPIONSHIP REIGN MANAGEMENT',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                            color: tokens.primaryAccent,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: holderIdCtrl,
                                style: TextStyle(
                                  color: tokens.textPure,
                                  fontSize: 13,
                                ),
                                decoration: CrystalModalSheet.inputDecoration(
                                  labelText: 'Champion Athlete ID',
                                  hintText: 'Assign or defend holder ID',
                                  tokens: tokens,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: defenseMatchIdCtrl,
                                style: TextStyle(
                                  color: tokens.textPure,
                                  fontSize: 13,
                                ),
                                decoration: CrystalModalSheet.inputDecoration(
                                  labelText: 'Defense Match ID',
                                  hintText: 'Optional bout ID',
                                  tokens: tokens,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: CrystalActionButton(
                                label: 'ASSIGN HOLDER',
                                icon: Icons.workspace_premium_rounded,
                                accentColor: tokens.primaryAccent,
                                isLoading: isSubmitting,
                                onTap: () async {
                                  final targetAthleteId =
                                      holderIdCtrl.text.trim();
                                  if (targetAthleteId.isEmpty) return;
                                  setSheetState(() => isSubmitting = true);
                                  try {
                                    await ref
                                        .read(adminRepositoryProvider)
                                        .manageChampionshipTitle(
                                          titleId: titleId,
                                          action: 'ASSIGN',
                                          athleteId: targetAthleteId,
                                        );
                                    ref.invalidate(
                                      adminChampionshipTitlesProvider,
                                    );
                                    ref.invalidate(
                                      adminTitleLineageProvider(titleId),
                                    );
                                    await AdminCrossAppSync
                                        .syncChampionshipMutations(ref);
                                    if (sheetCtx.mounted) {
                                      Navigator.of(sheetCtx).pop();
                                    }
                                    if (mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        CrystalSnackBar(
                                          content: Text(
                                            'Assigned holder for "$titleName".',
                                          ),
                                          backgroundColor: tokens.semanticEmerald,
                                        ),
                                      );
                                    }
                                  } catch (_) {
                                    setSheetState(() => isSubmitting = false);
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: CrystalActionButton(
                                label: 'LOG DEFENSE',
                                icon: Icons.shield_rounded,
                                accentColor: tokens.semanticEmerald,
                                isLoading: isSubmitting,
                                onTap: () async {
                                  final winnerId = holderIdCtrl.text.trim();
                                  if (winnerId.isEmpty) return;
                                  final matchId =
                                      defenseMatchIdCtrl.text.trim().isNotEmpty
                                          ? defenseMatchIdCtrl.text.trim()
                                          : '00000000-0000-0000-0000-000000000001';
                                  setSheetState(() => isSubmitting = true);
                                  try {
                                    await ref
                                        .read(adminRepositoryProvider)
                                        .defendChampionshipTitle(
                                          titleId: titleId,
                                          winnerId: winnerId,
                                          matchId: matchId,
                                        );
                                    ref.invalidate(
                                      adminChampionshipTitlesProvider,
                                    );
                                    ref.invalidate(
                                      adminTitleLineageProvider(titleId),
                                    );
                                    await AdminCrossAppSync
                                        .syncChampionshipMutations(ref);
                                    if (sheetCtx.mounted) {
                                      Navigator.of(sheetCtx).pop();
                                    }
                                    if (mounted) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        CrystalSnackBar(
                                          content: Text(
                                            'Recorded official title defense for "$titleName".',
                                          ),
                                          backgroundColor: tokens.semanticEmerald,
                                        ),
                                      );
                                    }
                                  } catch (_) {
                                    setSheetState(() => isSubmitting = false);
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                      ],
                      if (canManageChampionships &&
                          holderName.toUpperCase() != 'VACANT') ...[
                        Row(
                          children: [
                            Expanded(
                              child: CrystalActionButton(
                                label: 'VACATE BELT',
                                icon: Icons.remove_moderator_rounded,
                                accentColor: tokens.semanticAmber,
                                isLoading: isSubmitting,
                                onTap: () => vacateOrStrip('VACATED'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: CrystalActionButton(
                                label: 'STRIP TITLE',
                                icon: Icons.gavel_rounded,
                                accentColor: tokens.combatCrimson,
                                isLoading: isSubmitting,
                                onTap: () => vacateOrStrip('STRIPPED'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                      ],
                      Text(
                        'HISTORICAL TITLE LINEAGE',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                          color: tokens.primaryAccent,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (lineage.isEmpty)
                        ElevatedActionCard(
                          padding: const EdgeInsets.all(14),
                          child: Text(
                            'No historical title defenses recorded for this belt yet.',
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.textSecondary,
                            ),
                          ),
                        )
                      else
                        ...lineage.map((entry) {
                          final champ = entry['holderName']?.toString() ??
                              entry['athleteName']?.toString() ??
                              'Champion';
                          final defenses = entry['defensesCount'] ??
                              entry['defenses'] ??
                              0;
                          final wonAt = entry['wonAt']?.toString() ??
                              entry['startDate']?.toString() ??
                              'Official Reign';
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: ElevatedActionCard(
                              padding: const EdgeInsets.all(12),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.military_tech_rounded,
                                    color: tokens.primaryAccent,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          champ,
                                          style: TextStyle(
                                            fontFamily: AppTheme.fontDisplay,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color: tokens.textPure,
                                          ),
                                        ),
                                        Text(
                                          'Reign started: $wonAt',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: tokens.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  StatusChip.info(label: '$defenses DEFENSES'),
                                ],
                              ),
                            ),
                          );
                        }),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final activeRole = (authState.activeRole ??
            authState.userProfile?['role']?.toString() ??
            'SYSTEM_ADMIN')
        .toUpperCase();
    final jurisdiction =
        AdminPermissions.resolveJurisdiction(authState.userProfile);

    final selectedSegment = ref.watch(adminArenaOpsSegmentProvider);
    final matchesAsync = ref.watch(adminMatchesProvider);
    final titlesAsync = ref.watch(adminChampionshipTitlesProvider);
    final challengesAsync = ref.watch(adminPendingChallengesProvider);
    final tournamentsAsync = ref.watch(tournamentProvider);

    final canManageChampionships = AdminPermissions.canPerform(
      activeRole,
      AdminAction.manageChampionships,
    );

    final bool insideRootShell = MainShellScope.isInsideShell(context);
    final double bottomDockGap =
        insideRootShell ? MainShellScope.dockTopBoundary(context) : 0.0;
    final double listBottomPadding = insideRootShell
        ? MainShellScope.dockedScrollBottomPadding(context, restingGap: 20.0)
        : (MediaQuery.paddingOf(context).bottom + 24.0);
    final tokens = ArmSphereThemeTokens.of(context);
    final scrollController = MainShellScope.scrollControllerForTab(context, 2);

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.adminCommand,
      backdropMode: MythicBackdropMode.ambient,
      enableEmberVignette: true,
      safeAreaTop: true,
      safeAreaBottom: false,
      resizeToAvoidBottomInset: false,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AdminAuthorityHeader(
              title: 'Arena Ops',
              subtitle:
                  'Sanctioned bout overrides, championship belts, and tournament desks',
              activeRole: activeRole,
              jurisdiction: jurisdiction,
              onRefresh: () => _refreshSegment(selectedSegment),
            ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: CrystalVaporDissolve(
              bottomMargin: bottomDockGap,
              child: RefreshIndicator(
                color: tokens.primaryAccent,
                backgroundColor: tokens.cardSurface,
                onRefresh: () async => _refreshSegment(selectedSegment),
                child: ListView(
                  key: const PageStorageKey<String>('admin_tab_arena_ops'),
                  controller: scrollController,
                  padding: EdgeInsets.fromLTRB(
                    16,
                    10,
                    16,
                    listBottomPadding,
                  ),
                  children: [
                    AdminSegmentedDeck(
                      selectedIndex: selectedSegment,
                      onChanged: (idx) => ref
                          .read(adminArenaOpsSegmentProvider.notifier)
                          .state = idx,
                      segments: [
                        AdminSegmentItem(
                          label: 'Match Oversight',
                          icon: Icons.sports_mma_rounded,
                          count: matchesAsync.valueOrNull?.length,
                        ),
                        AdminSegmentItem(
                          label: 'Belt Titles',
                          icon: Icons.workspace_premium_rounded,
                          count: titlesAsync.valueOrNull?.length,
                        ),
                        AdminSegmentItem(
                          label: 'Tournaments',
                          icon: Icons.emoji_events_rounded,
                          count: tournamentsAsync.valueOrNull?.length,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    if (selectedSegment == 0)
                      _buildMatchOversightSegment(
                        tokens: tokens,
                        matchesAsync: matchesAsync,
                        activeRole: activeRole,
                        jurisdiction: jurisdiction,
                      )
                    else if (selectedSegment == 1)
                      _buildBeltTitlesSegment(
                        tokens: tokens,
                        titlesAsync: titlesAsync,
                        challengesAsync: challengesAsync,
                        canManageChampionships: canManageChampionships,
                      )
                    else
                      _buildTournamentsSegment(
                        tokens: tokens,
                        tournamentsAsync: tournamentsAsync,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMatchOversightSegment({
    required ArmSphereThemeTokens tokens,
    required AsyncValue<List<Map<String, dynamic>>> matchesAsync,
    required String activeRole,
    required String? jurisdiction,
  }) {
    final allMatches =
        matchesAsync.valueOrNull ?? const <Map<String, dynamic>>[];
    final filtered = allMatches.where((m) {
      final aName = (m['athleteAName'] ??
              m['challengerName'] ??
              (m['athleteA'] is Map ? m['athleteA']['displayName'] : null) ??
              (m['challenger'] is Map ? m['challenger']['displayName'] : null) ??
              '')
          .toString()
          .toLowerCase();
      final bName = (m['athleteBName'] ??
              m['opponentName'] ??
              (m['athleteB'] is Map ? m['athleteB']['displayName'] : null) ??
              (m['opponent'] is Map ? m['opponent']['displayName'] : null) ??
              '')
          .toString()
          .toLowerCase();
      final status = (m['status'] ?? 'COMPLETED').toString().toUpperCase();
      final matchesSearch = _matchSearch.isEmpty ||
          aName.contains(_matchSearch.toLowerCase()) ||
          bName.contains(_matchSearch.toLowerCase());
      final bool matchesStatus;
      if (_matchStatusFilter.isEmpty) {
        matchesStatus = true;
      } else if (_matchStatusFilter == 'COMPLETED') {
        matchesStatus = status == 'COMPLETED' || status == 'VERIFIED';
      } else if (_matchStatusFilter == 'IN_PROGRESS') {
        matchesStatus =
            status == 'IN_PROGRESS' || status == 'PENDING_VERIFICATION';
      } else {
        matchesStatus = status == _matchStatusFilter;
      }
      return matchesSearch && matchesStatus;
    }).toList();

    final canOverride = AdminPermissions.canPerform(
      activeRole,
      AdminAction.overrideMatch,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Match Oversight ${allMatches.length}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.4,
            color: tokens.textPrimary,
            fontFeatures: const [FontFeature.tabularFigures()],
            shadows: tokens.adaptiveTextShadows,
          ),
        ),
        const SizedBox(height: 10),
        AdminCrystalSearchBar(
          controller: _matchSearchCtrl,
          hintText: 'Search sanctioned bouts by athlete name...',
          onChanged: (v) => setState(() => _matchSearch = v),
          onClear: () {
            _matchSearchCtrl.clear();
            setState(() => _matchSearch = '');
          },
          filterOptions: const [
            '',
            'COMPLETED',
            'OVERRIDDEN',
            'IN_PROGRESS',
            'DISPUTED',
            'VOIDED',
          ],
          selectedFilter: _matchStatusFilter,
          onFilterSelected: (f) => setState(() => _matchStatusFilter = f),
        ),
        const SizedBox(height: 14),
        if (filtered.isEmpty)
          const AppEmptyState(
            icon: Icons.sports_kabaddi_rounded,
            title: 'No Sanctioned Matches Found',
            description:
                'Official tournament and supermatch bouts appear here for score verification and ELO auditing.',
          )
        else
          ...filtered.map((match) {
            final aName = match['athleteAName']?.toString() ??
                match['challengerName']?.toString() ??
                (match['athleteA'] is Map
                    ? match['athleteA']['displayName']?.toString()
                    : null) ??
                (match['challenger'] is Map
                    ? match['challenger']['displayName']?.toString()
                    : null) ??
                'Red Corner';
            final bName = match['athleteBName']?.toString() ??
                match['opponentName']?.toString() ??
                (match['athleteB'] is Map
                    ? match['athleteB']['displayName']?.toString()
                    : null) ??
                (match['opponent'] is Map
                    ? match['opponent']['displayName']?.toString()
                    : null) ??
                'Blue Corner';
            final scoreA = parseScore(match, 0);
            final scoreB = parseScore(match, 1);
            final arm = match['arm']?.toString() ?? 'RIGHT';
            final weight = match['weightClass']?.toString() ?? 'Open';
            final status =
                (match['status'] ?? 'COMPLETED').toString().toUpperCase();
            final bool isOverriddenStatus = status == 'OVERRIDDEN';
            final bool isReplacementOverride =
                match['isOverride'] == true || match['overridesMatchId'] != null;
            final String overrideReason =
                (match['overrideReason'] ?? '').toString().trim();

            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ElevatedActionCard(
                onTap: () => _openMatchOverrideSheet(
                  match: match,
                  activeRole: activeRole,
                  jurisdiction: jurisdiction,
                ),
                padding: const EdgeInsets.all(14),
                borderColor: (isOverriddenStatus || isReplacementOverride)
                    ? tokens.combatCrimson.withValues(alpha: 0.45)
                    : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            '${ArmSphereFormatters.formatArmLabel(arm, uppercase: true)} • $weight',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: tokens.primaryAccent,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isReplacementOverride && !isOverriddenStatus) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2.5,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.combatCrimson
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color: tokens.combatCrimson
                                        .withValues(alpha: 0.45),
                                  ),
                                ),
                                child: Text(
                                  match['previousScore'] != null
                                      ? 'OVERRIDE (WAS ${match['previousScore']})'
                                      : 'OVERRIDE',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    color: tokens.combatCrimson,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                            ],
                            if (isOverriddenStatus)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2.5,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.combatCrimson
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color: tokens.combatCrimson
                                        .withValues(alpha: 0.45),
                                  ),
                                ),
                                child: Text(
                                  match['replacedByScore'] != null
                                      ? 'OVERRIDDEN → ${match['replacedByScore']}'
                                      : 'OVERRIDDEN',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    color: tokens.combatCrimson,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                              )
                            else if (status == 'VOIDED')
                              const StatusChip.error(label: 'VOIDED')
                            else
                              StatusChip.info(label: status),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            aName,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: tokens.textPure,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: tokens.combatCrimson.withValues(alpha: 0.50),
                              width: 1.0,
                            ),
                          ),
                          child: Text(
                            '$scoreA  —  $scoreB',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: tokens.textPure,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            bName,
                            textAlign: TextAlign.end,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: tokens.textPure,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (overrideReason.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.recessedSurface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: tokens.cardBorder,
                            width: 1.0,
                          ),
                        ),
                        child: Text(
                          'Referee Override Reason: "$overrideReason"',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: tokens.textSecondary,
                          ),
                        ),
                      ),
                    ],
                    if (canOverride) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Tap to inspect override chain, correct official score, or void match result',
                        style: TextStyle(
                          fontSize: 11,
                          color: tokens.textMuted,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildBeltTitlesSegment({
    required ArmSphereThemeTokens tokens,
    required AsyncValue<List<Map<String, dynamic>>> titlesAsync,
    required AsyncValue<List<Map<String, dynamic>>> challengesAsync,
    required bool canManageChampionships,
  }) {
    final titles = titlesAsync.valueOrNull ?? const <Map<String, dynamic>>[];
    final challenges =
        challengesAsync.valueOrNull ?? const <Map<String, dynamic>>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'OFFICIAL CHAMPIONSHIP BELTS',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 12,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.0,
            color: tokens.primaryAccent,
          ),
        ),
        if (canManageChampionships) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              CrystalHeaderActionPill(
                label: 'Sync Prestige',
                icon: Icons.auto_fix_high_rounded,
                accentColor: tokens.combatSteelBlue,
                onTap: () async {
                  try {
                    await ref
                        .read(adminRepositoryProvider)
                        .recomputePrestigeScores();
                    await AdminCrossAppSync.syncChampionshipMutations(ref);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        CrystalSnackBar(
                          content: const Text(
                            'Pound-for-pound championship prestige scores recalculated.',
                          ),
                          backgroundColor: tokens.semanticEmerald,
                        ),
                      );
                    }
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        CrystalSnackBar(
                          content: Text('Prestige sync failed: $e'),
                          backgroundColor: tokens.combatCrimson,
                        ),
                      );
                    }
                  }
                },
              ),
              CrystalHeaderActionPill(
                label: 'Create Belt',
                icon: Icons.add_rounded,
                accentColor: tokens.primaryAccent,
                onTap: _openCreateBeltSheet,
              ),
            ],
          ),
        ],
        const SizedBox(height: 10),
        if (titles.isEmpty)
          const AppEmptyState(
            icon: Icons.workspace_premium_rounded,
            title: 'No Championship Belts Established',
            description:
                'Create national or divisional championship belts to track title holders and defenses.',
          )
        else
          ...titles.map((belt) {
            final name = belt['name']?.toString() ?? 'Championship Belt';
            final arm = belt['arm']?.toString() ?? 'RIGHT';
            final div = belt['division']?.toString() ?? 'SENIOR';
            final weight = belt['weightClass']?.toString() ?? 'Open';
            final holder = belt['currentHolderName']?.toString() ??
                (belt['currentHolder'] is Map
                    ? belt['currentHolder']['displayName']?.toString()
                    : null) ??
                'VACANT';

            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ElevatedActionCard(
                onTap: () => _openBeltDetailSheet(
                  belt: belt,
                  canManageChampionships: canManageChampionships,
                ),
                padding: const EdgeInsets.all(14),
                borderColor: tokens.primaryAccent.withValues(alpha: 0.4),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: tokens.primaryAccent.withValues(alpha: 0.45),
                          width: 1.0,
                        ),
                      ),
                      child: Icon(
                        Icons.workspace_premium_rounded,
                        color: tokens.primaryAccent,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: tokens.textPure,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '$div • ${ArmSphereFormatters.formatArmLabel(arm)} • $weight • Holder: $holder',
                            style: TextStyle(
                              fontSize: 12,
                              color: tokens.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    holder.toUpperCase() == 'VACANT'
                        ? const StatusChip.warning(label: 'VACANT')
                        : const StatusChip.success(label: 'ACTIVE'),
                  ],
                ),
              ),
            );
          }),

        if (challenges.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            'PENDING TITLE CHALLENGES',
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
              color: tokens.primaryAccent,
            ),
          ),
          const SizedBox(height: 10),
          ...challenges.map((ch) {
            final chId = ch['id']?.toString() ?? '';
            final challenger = ch['challengerName']?.toString() ?? 'Challenger';
            final titleName = ch['titleName']?.toString() ?? 'Title Match';
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ElevatedActionCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$challenger challenges for $titleName',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: tokens.textPure,
                      ),
                    ),
                    if (canManageChampionships && chId.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          CrystalHeaderActionPill(
                            label: 'SANCTION CHALLENGE',
                            icon: Icons.check_rounded,
                            accentColor: tokens.semanticEmerald,
                            onTap: () async {
                              await ref
                                  .read(adminRepositoryProvider)
                                  .respondToChallenge(
                                    challengeId: chId,
                                    accept: true,
                                  );
                              ref.invalidate(adminPendingChallengesProvider);
                              await AdminCrossAppSync.syncChampionshipMutations(ref);
                            },
                          ),
                          const SizedBox(width: 8),
                          CrystalHeaderActionPill(
                            label: 'DECLINE',
                            icon: Icons.close_rounded,
                            accentColor: tokens.combatCrimson,
                            onTap: () async {
                              await ref
                                  .read(adminRepositoryProvider)
                                  .respondToChallenge(
                                    challengeId: chId,
                                    accept: false,
                                  );
                              ref.invalidate(adminPendingChallengesProvider);
                              await AdminCrossAppSync.syncChampionshipMutations(ref);
                            },
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            );
          }),
        ],
      ],
    );
  }

  Widget _buildTournamentsSegment({
    required ArmSphereThemeTokens tokens,
    required AsyncValue<List<Map<String, dynamic>>> tournamentsAsync,
  }) {
    final events =
        tournamentsAsync.valueOrNull ?? const <Map<String, dynamic>>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (events.isEmpty)
          const AppEmptyState(
            icon: Icons.emoji_events_outlined,
            title: 'No Sanctioned Tournaments Found',
            description:
                'Scheduled federation tournaments appear here with direct access to Weigh-Ins, Brackets, and Awards.',
          )
        else
          ...events.map((ev) {
            final id = ev['id']?.toString() ?? '';
            final title = ev['name']?.toString() ??
                ev['title']?.toString() ??
                'Sanctioned Tournament';
            final city = ev['city']?.toString() ??
                ev['location']?.toString() ??
                'National Arena';
            final status =
                (ev['status'] ?? 'UPCOMING').toString().toUpperCase();

            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: ElevatedActionCard(
                onTap: id.isEmpty
                    ? null
                    : () => context.push('/tournament/$id/operations'),
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: tokens.textPure,
                            ),
                          ),
                        ),
                        StatusChip.info(label: status),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      city,
                      style: TextStyle(
                        fontSize: 12,
                        color: tokens.textSecondary,
                      ),
                    ),
                    if (id.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          CrystalHeaderActionPill(
                            label: 'OPS CONSOLE',
                            icon: Icons.dashboard_customize_rounded,
                            accentColor: tokens.primaryAccent,
                            onTap: () =>
                                context.push('/tournament/$id/operations'),
                          ),
                          CrystalHeaderActionPill(
                            label: 'WEIGH-IN DESK',
                            icon: Icons.monitor_weight_rounded,
                            accentColor: tokens.combatSteelBlue,
                            onTap: () =>
                                context.push('/tournament/$id/weigh-in'),
                          ),
                          CrystalHeaderActionPill(
                            label: 'BRACKETS',
                            icon: Icons.account_tree_rounded,
                            accentColor: tokens.combatCrimson,
                            onTap: () =>
                                context.push('/tournament/$id/brackets'),
                          ),
                          CrystalHeaderActionPill(
                            label: 'PODIUM AWARDS',
                            icon: Icons.emoji_events_rounded,
                            accentColor: tokens.semanticEmerald,
                            onTap: () => context.push('/tournament/$id/awards'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}
