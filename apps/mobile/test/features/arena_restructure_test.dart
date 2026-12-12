import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/athlete/widgets/next_competition_card.dart';

void main() {
  group('WO-04 — Arena Next Competition live state resolution', () {
    final now = DateTime.utc(2026, 12, 12, 10, 0);

    test('prioritizes active athlete registration with division, countdown, and clean location', () {
      final summary = resolveNextCompetitionSummary(
        now: now,
        registrations: [
          {
            'id': 'reg_1',
            'eventId': 'evt_kpk',
            'eventName': 'KPK Open Championship',
            'division': 'SENIOR',
            'weightClass': '85kg',
            'arm': 'RIGHT',
            'status': 'CONFIRMED',
          },
        ],
        tournaments: [
          {
            'id': 'evt_kpk',
            'name': 'KPK Open Championship',
            'status': 'REGISTRATION_OPEN',
            'startDate': now.add(const Duration(days: 3, hours: 5)).toIso8601String(),
            'venue': '31.52040, 74.35870',
            'city': 'Charsadda',
            'province': 'KPK',
          },
        ],
      );

      expect(summary.kind, NextCompetitionStateKind.registered);
      expect(summary.eventId, 'evt_kpk');
      expect(summary.title, 'KPK Open Championship');
      expect(summary.divisionSummary, 'Senior • 85kg • Right Arm');
      expect(summary.statusChipLabel, 'REGISTERED');
      expect(summary.countdownLabel, 'IN 3D 5H');
      // Never leaks raw GPS coordinates
      expect(summary.locationLabel, 'Charsadda, KPK');
    });

    test('falls back to 1 open sanctioned tournament spotlight when no registrations exist', () {
      final summary = resolveNextCompetitionSummary(
        now: now,
        registrations: const [],
        tournaments: [
          {
            'id': 'evt_open',
            'name': 'Islamabad Autumn Pull',
            'status': 'REGISTRATION_OPEN',
            'startDate': now.add(const Duration(days: 8)).toIso8601String(),
            'city': 'Islamabad',
            'province': 'Islamabad',
          },
        ],
      );

      expect(summary.kind, NextCompetitionStateKind.openSpotlight);
      expect(summary.title, 'Islamabad Autumn Pull');
      expect(summary.statusChipLabel, 'REGISTRATION OPEN');
      expect(summary.locationLabel, 'Islamabad');
    });

    test('renders clean standby state when no registrations or open tournaments exist', () {
      final summary = resolveNextCompetitionSummary(
        now: now,
        registrations: const [],
        tournaments: const [],
      );

      expect(summary.kind, NextCompetitionStateKind.standby);
      expect(summary.title, 'No Upcoming Competitions');
      expect(summary.statusChipLabel, 'STANDBY');
    });
  });
}
