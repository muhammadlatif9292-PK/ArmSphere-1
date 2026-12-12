import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/tournament/widgets/compact_bracket_match_card.dart';

void main() {
  Widget wrap(Widget child) {
    return MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(width: 240, child: child),
        ),
      ),
    );
  }

  group('CI-01A CompactBracketMatchCard score semantics', () {
    testWidgets('renders consistent corner-ordered numeric scores', (tester) async {
      await tester.pumpWidget(
        wrap(
          const CompactBracketMatchCard(
            match: {
              'id': 'm-1',
              'athleteAId': 'a1',
              'athleteBId': 'a2',
              'athleteAName': 'Ali Khan',
              'athleteBName': 'Usman Tariq',
              'winnerId': 'a2',
              'scoreLine': '1-3',
              'parsedScoreA': 1,
              'parsedScoreB': 3,
              'resultMethod': 'SCORE_LINE',
              'scoreOrientationStatus': 'CONSISTENT',
              'scoreWinnerMismatch': false,
              'status': 'COMPLETED',
            },
          ),
        ),
      );

      expect(find.text('1'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('3-0'), findsNothing);
    });

    testWidgets('renders compact W/O tag instead of splitting walkover prose on dash', (tester) async {
      await tester.pumpWidget(
        wrap(
          const CompactBracketMatchCard(
            match: {
              'id': 'm-2',
              'athleteAId': 'a1',
              'athleteBId': 'a2',
              'athleteAName': 'Ali Khan',
              'athleteBName': 'Usman Tariq',
              'winnerId': 'a1',
              'scoreLine': '3-0 (W/O)',
              'parsedScoreA': null,
              'parsedScoreB': null,
              'resultMethod': 'WALKOVER',
              'scoreOrientationStatus': 'NON_NUMERIC',
              'scoreWinnerMismatch': false,
              'status': 'COMPLETED',
            },
          ),
        ),
      );

      expect(find.text('W/O'), findsOneWidget);
      expect(find.text('0 (W/O)'), findsNothing);
      expect(find.text('3'), findsNothing);
    });

    testWidgets('renders REVIEW badge on historical score conflict instead of misleading numbers', (tester) async {
      await tester.pumpWidget(
        wrap(
          const CompactBracketMatchCard(
            match: {
              'id': 'edf8b437',
              'athleteAId': 'latif',
              'athleteBId': 'hamad',
              'athleteAName': 'Muhammad Latif',
              'athleteBName': 'Muhammad Hamad Latif',
              'winnerId': 'latif',
              'scoreLine': '2-3',
              'parsedScoreA': 2,
              'parsedScoreB': 3,
              'resultMethod': 'SCORE_LINE',
              'scoreOrientationStatus': 'CONFLICT',
              'scoreWinnerMismatch': true,
              'status': 'COMPLETED',
            },
          ),
        ),
      );

      expect(find.text('REVIEW'), findsOneWidget);
      expect(find.text('2'), findsNothing);
      expect(find.text('3'), findsNothing);
    });

    testWidgets('never fabricates 0 or 3-0 when completed match has missing scoreLine', (tester) async {
      await tester.pumpWidget(
        wrap(
          const CompactBracketMatchCard(
            match: {
              'id': 'm-3',
              'athleteAId': 'a1',
              'athleteBId': 'a2',
              'athleteAName': 'Ali Khan',
              'athleteBName': 'Usman Tariq',
              'winnerId': 'a1',
              'scoreLine': null,
              'parsedScoreA': null,
              'parsedScoreB': null,
              'resultMethod': 'UNKNOWN',
              'scoreOrientationStatus': 'MISSING',
              'scoreWinnerMismatch': false,
              'status': 'COMPLETED',
            },
          ),
        ),
      );

      expect(find.text('—'), findsOneWidget);
      expect(find.text('0'), findsNothing);
      expect(find.text('3-0'), findsNothing);
    });
  });
}
