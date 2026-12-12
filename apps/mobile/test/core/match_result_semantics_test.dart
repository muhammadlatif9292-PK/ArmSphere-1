import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/utils/match_result_semantics.dart';

void main() {
  group('CI-01A MatchResultSemanticsHelper', () {
    test('uses canonical API fields when present and never fabricates Pins', () {
      final semantics = MatchResultSemanticsHelper.evaluate({
        'scoreLine': '3-0',
        'parsedScoreA': 3,
        'parsedScoreB': 0,
        'resultMethod': 'SCORE_LINE',
        'scoreOrientationStatus': 'CONSISTENT',
        'scoreWinnerMismatch': false,
        'scoreUnit': 'BOUT_POINTS',
        'pinDominanceAvailable': false,
      });

      expect(semantics.hasConsistentNumericScore, isTrue);
      expect(semantics.hasScoreConflict, isFalse);
      expect(semantics.parsedScoreA, 3);
      expect(semantics.parsedScoreB, 0);
      expect(semantics.resultMethod, MatchResultMethod.scoreLine);
      expect(semantics.pinDominanceAvailable, isFalse);
      expect(
        MatchResultSemanticsHelper.formatFeedScoreLabel({
          'scoreLine': '3-0',
          'parsedScoreA': 3,
          'parsedScoreB': 0,
          'resultMethod': 'SCORE_LINE',
          'scoreOrientationStatus': 'CONSISTENT',
          'scoreWinnerMismatch': false,
        }),
        'Scoreline  3-0',
      );
    });

    test('missing scoreline defaults to unknown, never refereeDecision or 3-0', () {
      final semantics = MatchResultSemanticsHelper.evaluate({
        'scoreLine': null,
        'winnerId': 'ath-a',
        'challengerId': 'ath-a',
        'opponentId': 'ath-b',
        'status': 'VERIFIED',
      });

      expect(semantics.resultMethod, MatchResultMethod.unknown);
      expect(semantics.resultMethod, isNot(MatchResultMethod.refereeDecision));
      expect(semantics.scoreOrientationStatus, MatchScoreOrientationStatus.missing);
      expect(semantics.parsedScoreA, isNull);
      expect(semantics.parsedScoreB, isNull);
      expect(semantics.hasConsistentNumericScore, isFalse);
      expect(MatchResultSemanticsHelper.formatFeedScoreLabel({'scoreLine': null}), 'Official Result');
    });

    test('flags REF #EDF8B437-style conflict without silently reversing scores', () {
      final match = {
        'scoreLine': '2-3',
        'winnerId': 'red-latif',
        'challengerId': 'red-latif',
        'opponentId': 'blue-hamad',
        'status': 'VERIFIED',
      };
      final semantics = MatchResultSemanticsHelper.evaluate(match);

      expect(semantics.parsedScoreA, 2);
      expect(semantics.parsedScoreB, 3);
      expect(semantics.hasScoreConflict, isTrue);
      expect(semantics.hasConsistentNumericScore, isFalse);
      expect(
        MatchResultSemanticsHelper.formatFeedScoreLabel(match),
        'Score Under Review',
      );
      expect(
        MatchResultSemanticsHelper.formatAthletePerspectiveScore(
          match,
          isChallenger: true,
        ),
        'Score Under Review',
      );
    });

    test('handles Walkover and Forfeit / Injury cleanly without fake scores', () {
      final forfeit = MatchResultSemanticsHelper.evaluate({
        'scoreLine': 'Forfeit / Injury',
        'winnerId': 'ath-a',
        'status': 'COMPLETED',
      });
      expect(forfeit.resultMethod, MatchResultMethod.forfeitInjury);
      expect(forfeit.parsedScoreA, isNull);
      expect(forfeit.parsedScoreB, isNull);
      expect(
        MatchResultSemanticsHelper.formatMethodLabel(forfeit, compact: true),
        'FF',
      );

      final walkover = MatchResultSemanticsHelper.evaluate({
        'scoreLine': '3-0 (W/O)',
        'winnerId': 'ath-b',
        'status': 'COMPLETED',
      });
      expect(walkover.resultMethod, MatchResultMethod.walkover);
      expect(walkover.parsedScoreA, isNull);
      expect(
        MatchResultSemanticsHelper.formatMethodLabel(walkover, compact: true),
        'W/O',
      );
    });

    test('converts winner-perspective picker scores to canonical Corner-Ordered format', () {
      expect(
        MatchResultSemanticsHelper.toCornerOrderedScoreLine(
          winnerPerspectiveScore: '3-1',
          isWinnerAthleteA: true,
        ),
        '3-1',
      );
      expect(
        MatchResultSemanticsHelper.toCornerOrderedScoreLine(
          winnerPerspectiveScore: '3-1',
          isWinnerAthleteA: false,
        ),
        '1-3',
      );
      expect(
        MatchResultSemanticsHelper.toCornerOrderedScoreLine(
          winnerPerspectiveScore: 'Forfeit / Injury',
          isWinnerAthleteA: false,
        ),
        'Forfeit / Injury',
      );
    });
  });
}
