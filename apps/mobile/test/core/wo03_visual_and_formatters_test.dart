import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/utils/display_formatters.dart';

void main() {
  group('WO-03 — Raw GPS coordinate stripping & location hygiene', () {
    test('looksLikeRawCoordinates detects decimal GPS pairs and fragments', () {
      expect(ArmSphereFormatters.looksLikeRawCoordinates('31.52040, 74.35870'), isTrue);
      expect(ArmSphereFormatters.looksLikeRawCoordinates('31.5204,74.3587'), isTrue);
      expect(ArmSphereFormatters.looksLikeRawCoordinates('-33.8688, 151.2093'), isTrue);
      expect(ArmSphereFormatters.looksLikeRawCoordinates('31.52040'), isTrue);
      expect(ArmSphereFormatters.looksLikeRawCoordinates('Charsadda, KPK'), isFalse);
      expect(ArmSphereFormatters.looksLikeRawCoordinates('Sector F-7, Islamabad'), isFalse);
      expect(ArmSphereFormatters.looksLikeRawCoordinates(null), isFalse);
    });

    test('formatCleanAddress strips raw GPS coordinates and UNKNOWN tokens', () {
      expect(
        ArmSphereFormatters.formatCleanAddress([
          '31.52040, 74.35870',
          'Charsadda KPK',
          'Charsadda KPK',
          'UNKNOWN',
        ]),
        'Charsadda, KPK',
      );
      expect(
        ArmSphereFormatters.formatCleanAddress(['31.52040, 74.35870']),
        '',
      );
    });

    test('formatPublicLocation never leaks raw coordinates and uses clean fallback', () {
      expect(
        ArmSphereFormatters.formatPublicLocation(
          venueName: '31.52040, 74.35870',
          address: '31.52040, 74.35870',
          city: '',
          province: '',
          fallback: 'Venue Announced Soon',
        ),
        'Venue Announced Soon',
      );
      expect(
        ArmSphereFormatters.formatPublicLocation(
          venueName: '31.52040, 74.35870',
          city: 'Charsadda',
          province: 'KPK',
        ),
        'Charsadda, KPK',
      );
    });
  });

  group('WO-03 — Tale of the Tape ELO favorability dead-heat logic', () {
    test('returns EVEN MATCHUP and DEAD HEAT when ELO diff is 0', () {
      final res = ArmSphereFormatters.formatEloFavorability(
        eloDiff: 0,
        favoredName: 'Sher Khan',
      );
      expect(res.isEven, isTrue);
      expect(res.headline, 'EVEN MATCHUP');
      expect(res.badgeLabel, 'DEAD HEAT');
    });

    test('returns favored athlete first name and positive point delta when ELO diff > 0', () {
      final res = ArmSphereFormatters.formatEloFavorability(
        eloDiff: 42,
        favoredName: 'Zainab Tariq',
      );
      expect(res.isEven, isFalse);
      expect(res.headline, 'Zainab');
      expect(res.badgeLabel, '+42 PTS FAVOR');
    });
  });
}
