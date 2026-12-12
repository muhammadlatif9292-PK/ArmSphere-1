import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/widgets/championship_name_marquee.dart';
import 'package:mobile/core/widgets/event_status_badge.dart';
import 'package:mobile/features/match/screens/head_to_head_screen.dart';

void main() {
  group('WO-07 Anti-Marquee ChampionshipNameMarquee', () {
    testWidgets('renders static Text without horizontal Scrollable ticker', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 120,
              child: ChampionshipNameMarquee(
                text: 'Muhammad Hamad Latif Championship Nameplate',
                style: const TextStyle(fontSize: 16),
              ),
            ),
          ),
        ),
      );

      expect(find.byType(Text), findsOneWidget);
      expect(find.byType(SingleChildScrollView), findsNothing);
      final textWidget = tester.widget<Text>(find.byType(Text));
      expect(textWidget.overflow, TextOverflow.ellipsis);
      expect(textWidget.maxLines, 1);
    });
  });

  group('WO-08 Unified EventStatusBadge & Resolver', () {
    test('maps canonical statuses consistently', () {
      expect(resolveEventStatusStyle('LIVE').label, 'LIVE NOW');
      expect(resolveEventStatusStyle('LIVE').isLive, isTrue);
      expect(
        resolveEventStatusStyle('REGISTRATION_OPEN').label,
        'REGISTRATION OPEN',
      );
      expect(resolveEventStatusStyle('OPEN').label, 'REGISTRATION OPEN');
      expect(resolveEventStatusStyle('WEIGH_IN_OPEN').label, 'WEIGH-IN OPEN');
      expect(resolveEventStatusStyle('UPCOMING').label, 'SCHEDULED');
      expect(resolveEventStatusStyle('COMPLETED').label, 'COMPLETED');
      expect(resolveEventStatusStyle('CANCELLED').label, 'CANCELLED');
    });

    testWidgets('EventStatusBadge renders canonical label', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: EventStatusBadge(status: 'REGISTRATION_OPEN'),
          ),
        ),
      );
      expect(find.text('REGISTRATION OPEN'), findsOneWidget);
    });
  });

  group('WO-08 Tale of the Tape Smart Sorting', () {
    test('partitions populated physical metrics ahead of mutually unrecorded rows', () {
      final rows = <TapeMetricRow>[
        const TapeMetricRow(
          label: 'FOREARM CIRCUMFERENCE',
          redVal: null,
          blueVal: null,
          unit: 'cm',
          maxExpected: 50,
        ),
        const TapeMetricRow(
          label: 'BODY WEIGHT',
          redVal: 84.5,
          blueVal: null,
          unit: 'kg',
          maxExpected: 130,
        ),
        const TapeMetricRow(
          label: 'HAND LENGTH',
          redVal: 0,
          blueVal: 0,
          unit: 'cm',
          maxExpected: 26,
        ),
        const TapeMetricRow(
          label: 'BICEP CIRCUMFERENCE',
          redVal: 41.0,
          blueVal: 43.2,
          unit: 'cm',
          maxExpected: 55,
        ),
      ];

      final partitioned = partitionTapeMetrics(rows);
      expect(
        partitioned.populated.map((r) => r.label).toList(),
        equals(['BODY WEIGHT', 'BICEP CIRCUMFERENCE']),
      );
      expect(
        partitioned.unrecorded.map((r) => r.label).toList(),
        equals(['FOREARM CIRCUMFERENCE', 'HAND LENGTH']),
      );
    });
  });
}
