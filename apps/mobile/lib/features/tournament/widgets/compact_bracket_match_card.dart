import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/utils/match_result_semantics.dart';
import '../../../core/widgets/pulse_indicator.dart';

/// Compact Match Card inside Tournament Bracket Trees
///
/// Upgraded to Canonical Stage 2 Specification (Slice 8 / [P0-04]):
/// - RepaintBoundary isolation for 60fps panning virtualization.
/// - Luminous cyan pulsing glow (`#38BDF8` / `AppTheme.info`) on active table bouts.
/// - Space Grotesk numeric score and athlete name typography.
class CompactBracketMatchCard extends StatelessWidget {
  final Map<String, dynamic> match;

  const CompactBracketMatchCard({
    super.key,
    required this.match,
  });

  @override
  Widget build(BuildContext context) {
    final hasTable =
        match['tableNumber'] != null || match['table'] != null;
    final tableNo = (match['tableNumber'] ?? match['table'] ?? '').toString();
    final p1 = (match['athleteAName'] ?? match['athleteA'] ?? 'TBD').toString();
    final p2 = (match['athleteBName'] ?? match['athleteB'] ?? 'TBD').toString();
    final semantics = MatchResultSemanticsHelper.evaluate(match);
    final hasConsistentNumeric = semantics.hasConsistentNumericScore;
    final compactMethodTag = hasConsistentNumeric
        ? null
        : MatchResultSemanticsHelper.formatMethodLabel(semantics, compact: true);
    final score1 = hasConsistentNumeric ? '${semantics.parsedScoreA}' : '';
    final score2 = hasConsistentNumeric ? '${semantics.parsedScoreB}' : '';

    final statusStr = (match['status']?.toString().toUpperCase()) ?? 'SCHEDULED';
    final isLive = statusStr == 'LIVE' || statusStr == 'IN_PROGRESS' || statusStr == 'CALL_TO_TABLE';
    final isCompleted = statusStr == 'COMPLETED' || statusStr == 'VERIFIED';

    final winnerId = match['winnerId']?.toString();
    final athleteAId = match['athleteAId']?.toString();
    final athleteBId = match['athleteBId']?.toString();

    bool isAWinner = false;
    bool isBWinner = false;

    if (isCompleted && winnerId != null && winnerId.isNotEmpty) {
      if (winnerId == athleteAId || match['winnerName'] == p1) {
        isAWinner = true;
      } else if (winnerId == athleteBId || match['winnerName'] == p2) {
        isBWinner = true;
      }
    }

    final tablePhrase = hasTable ? ' on Table $tableNo' : '';
    final semanticsLabel = isCompleted
        ? 'Completed match$tablePhrase. $p1 scored $score1, $p2 scored $score2. ${isAWinner ? "$p1 won." : (isBWinner ? "$p2 won." : "")} Tap to view head to head.'
        : (isLive
            ? 'Live match$tablePhrase. $p1 versus $p2. Current score $score1 to $score2. Tap to view head to head.'
            : 'Scheduled match$tablePhrase. $p1 versus $p2. Round ${match['round'] ?? '1'}. Status: $statusStr. Tap to view head to head.');

    return RepaintBoundary(
      child: Semantics(
        container: true,
        button: true,
        label: semanticsLabel,
        child: GestureDetector(
          onTap: () {
            HapticFeedback.selectionClick();
            GoRouter.of(context).push(
              '/matches/head-to-head',
              extra: {
                'matchId': match['id']?.toString() ?? 'match-1',
                'athleteA': p1,
                'athleteB': p2,
                'weightClass': match['weightClass'] ?? match['category'] ?? '-85 KG',
                'matchTitle':
                    '${hasTable ? 'TABLE $tableNo' : 'BOUT'} • ${match['round'] ?? 'BOUT'}',
              },
            );
          },
        child: Container(
          decoration: BoxDecoration(
          color: AppTheme.cardSurface,
          borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
          border: Border.all(
            color: isLive
                ? AppTheme.info
                : ((isAWinner || isBWinner)
                    ? AppTheme.goldPrimary.withValues(alpha: 0.5)
                    : AppTheme.borderSubtle),
            width: (isLive || isAWinner || isBWinner) ? 1.5 : 1.0,
          ),
          boxShadow: isLive
              ? [
                  BoxShadow(
                    color: AppTheme.info.withValues(alpha: 0.35),
                    blurRadius: 10,
                    spreadRadius: 1.5,
                  ),
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.5),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.3),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Header Row: Table Number & Status Pill
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // Only badge a table when the data actually carries one;
                // fabricating '1' duplicates score text and misleads readers.
                if (hasTable)
                  Row(
                    children: [
                      Container(
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          color: isLive ? AppTheme.info.withValues(alpha: 0.2) : AppTheme.elevatedSurface,
                          shape: BoxShape.circle,
                          border: isLive ? Border.all(color: AppTheme.info, width: 1) : null,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          tableNo,
                          style: TextStyle(
                            fontFamily: 'Space Grotesk',
                            color: isLive ? AppTheme.info : AppTheme.textPrimary,
                            fontWeight: FontWeight.bold,
                            fontSize: 9,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'TABLE $tableNo',
                        style: TextStyle(
                          fontFamily: 'Space Grotesk',
                          color: isLive ? AppTheme.info : AppTheme.textMuted,
                          fontSize: 9.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                if (isLive)
                  Semantics(
                    liveRegion: true,
                    label: hasTable
                        ? 'Match is live on table $tableNo'
                        : 'Match is live',
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppTheme.info.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: AppTheme.info.withValues(alpha: 0.5)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          PulseIndicator(size: 4.0, color: AppTheme.info),
                          SizedBox(width: 4),
                          Text(
                            'LIVE',
                            style: TextStyle(
                              fontFamily: 'Space Grotesk',
                              color: AppTheme.info,
                              fontWeight: FontWeight.bold,
                              fontSize: 8.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (isCompleted)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppTheme.success.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'FINAL',
                      style: TextStyle(
                        fontFamily: 'Space Grotesk',
                        color: AppTheme.success,
                        fontWeight: FontWeight.bold,
                        fontSize: 8,
                      ),
                    ),
                  )
                else
                  Text(
                    statusStr,
                    style: const TextStyle(
                      fontFamily: 'Space Grotesk',
                      color: AppTheme.textMuted,
                      fontSize: 8,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
              ],
            ),
            const Divider(color: AppTheme.borderSubtle, height: 8, thickness: 0.5),

            // Competitor 1 Row
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    p1,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Space Grotesk',
                      fontSize: 11,
                      fontWeight: isAWinner ? FontWeight.w800 : FontWeight.w500,
                      color: isCompleted
                          ? (isAWinner ? AppTheme.goldPrimary : AppTheme.textMuted)
                          : AppTheme.textPrimary,
                    ),
                  ),
                ),
                if (hasConsistentNumeric)
                  Text(
                    score1,
                    style: TextStyle(
                      fontFamily: 'Space Grotesk',
                      fontSize: 11,
                      fontWeight: isAWinner ? FontWeight.w800 : FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: isAWinner ? AppTheme.goldPrimary : AppTheme.textMuted,
                    ),
                  )
                else if (isCompleted && isAWinner && compactMethodTag != null)
                  Text(
                    compactMethodTag,
                    style: const TextStyle(
                      fontFamily: 'Space Grotesk',
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.goldPrimary,
                    ),
                  ),
              ],
            ),

            // Competitor 2 Row
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    p2,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Space Grotesk',
                      fontSize: 11,
                      fontWeight: isBWinner ? FontWeight.w800 : FontWeight.w500,
                      color: isCompleted
                          ? (isBWinner ? AppTheme.goldPrimary : AppTheme.textMuted)
                          : AppTheme.textPrimary,
                    ),
                  ),
                ),
                if (hasConsistentNumeric)
                  Text(
                    score2,
                    style: TextStyle(
                      fontFamily: 'Space Grotesk',
                      fontSize: 11,
                      fontWeight: isBWinner ? FontWeight.w800 : FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: isBWinner ? AppTheme.goldPrimary : AppTheme.textMuted,
                    ),
                  )
                else if (isCompleted && isBWinner && compactMethodTag != null)
                  Text(
                    compactMethodTag,
                    style: const TextStyle(
                      fontFamily: 'Space Grotesk',
                      fontSize: 9.5,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.goldPrimary,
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
