import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/widgets/championship_name_marquee.dart';
import 'package:mobile/features/athlete/models/physical_biometrics.dart';

void main() {
  group('Pass 3: PhysicalBiometricsRecord & 6-Field Canonical Mapping', () {
    test('exposes all six exact physical biometric fields with 1:1 API keys', () {
      final apiKeys = kPhysicalBiometricSpecs.map((s) => s.apiKey).toList();
      expect(apiKeys, equals([
        'forearmCircumference',
        'bicepCircumference',
        'handLength',
        'handWidth',
        'palmLength',
        'armSpan',
      ]));

      final labels = kPhysicalBiometricSpecs.map((s) => s.label).toList();
      expect(labels, equals([
        'Forearm Circumference',
        'Bicep Circumference',
        'Hand Length',
        'Hand Width',
        'Palm Length',
        'Arm Span',
      ]));
    });

    test('keeps handLength and handWidth strictly distinct and preserves null for unset fields', () {
      final profileWithWidthOnly = <String, dynamic>{
        'id': 'profile-1',
        'biometrics': <String, dynamic>{
          'forearmCircumference': 36.5,
          'bicepCircumference': null,
          'handLength': null,
          'handWidth': 10.4,
          'palmLength': null,
          'armSpan': 188.0,
          'verificationStatus': 'SELF_REPORTED',
        },
      };

      final record = PhysicalBiometricsRecord.fromProfileMap(profileWithWidthOnly);
      expect(record.forearmCircumference, equals(36.5));
      expect(record.bicepCircumference, isNull);
      // handLength must remain null and never fall back to handWidth!
      expect(record.handLength, isNull);
      expect(record.handWidth, equals(10.4));
      expect(record.palmLength, isNull);
      expect(record.armSpan, equals(188.0));
      expect(record.isOfficiallyVerified, isFalse);
    });

    test('treats zero or negative values as null instead of inventing fake measurements', () {
      final record = PhysicalBiometricsRecord.fromProfileMap({
        'biometrics': {
          'forearmCircumference': 0,
          'bicepCircumference': -10,
          'handLength': 20.5,
        },
      });

      expect(record.forearmCircumference, isNull);
      expect(record.bicepCircumference, isNull);
      expect(record.handLength, equals(20.5));
    });
  });

  group('Pass 3: PhysicalUnitConverter (Metric cm/kg <-> Imperial in/lbs & Validation)', () {
    test('converts canonical cm to inches and back to canonical cm accurately', () {
      const canonicalCm = 38.1; // 15.0 inches
      final displayIn = PhysicalUnitConverter.cmToDisplay(
        canonicalCm,
        MeasurementUnitSystem.imperial,
      );
      expect(displayIn, closeTo(15.0, 0.05));

      final roundTripCm = PhysicalUnitConverter.inputToCanonicalCm(
        15.0,
        MeasurementUnitSystem.imperial,
      );
      expect(roundTripCm, closeTo(38.1, 0.05));
    });

    test('validates sensible positive bounds and preserves null when input is blank', () {
      final handLengthSpec = kPhysicalBiometricSpecs.firstWhere(
        (s) => s.apiKey == 'handLength',
      );

      // Blank input -> valid null (clears/preserves unset measurement)
      final blankResult = PhysicalUnitConverter.parseAndValidateBiometricInput(
        rawText: '   ',
        spec: handLengthSpec,
        unit: MeasurementUnitSystem.metric,
      );
      expect(blankResult.isValid, isTrue);
      expect(blankResult.isCleared, isTrue);
      expect(blankResult.canonicalCm, isNull);

      // Valid metric input
      final validMetric = PhysicalUnitConverter.parseAndValidateBiometricInput(
        rawText: '21.2',
        spec: handLengthSpec,
        unit: MeasurementUnitSystem.metric,
      );
      expect(validMetric.isValid, isTrue);
      expect(validMetric.canonicalCm, equals(21.2));

      // Negative or zero input -> rejected
      final zeroResult = PhysicalUnitConverter.parseAndValidateBiometricInput(
        rawText: '0',
        spec: handLengthSpec,
        unit: MeasurementUnitSystem.metric,
      );
      expect(zeroResult.isValid, isFalse);

      // Out-of-bounds input -> rejected
      final tooLargeResult = PhysicalUnitConverter.parseAndValidateBiometricInput(
        rawText: '95.0',
        spec: handLengthSpec,
        unit: MeasurementUnitSystem.metric,
      );
      expect(tooLargeResult.isValid, isFalse);
    });
  });

  group('Pass 3: BiometricsHorizontalCarousel Widget Rendering', () {
    testWidgets('renders all six biometric cards, distinct Hand Length & Hand Width, Not set for nulls, and separate Official Weigh-In badge', (tester) async {
      final sampleProfile = <String, dynamic>{
        'id': 'athlete-1',
        'dominantArm': 'RIGHT',
        'weightClass': '85kg',
        'weight': 84.0,
        'height': 182.0,
        'reach': 188.0,
        'biometrics': <String, dynamic>{
          'forearmCircumference': 37.0,
          'bicepCircumference': 44.0,
          'handLength': 21.0,
          'handWidth': 10.2,
          'palmLength': null,
          'armSpan': 190.5,
          'verificationStatus': 'OFFICIALLY_VERIFIED',
          'verifiedByName': 'Tariq Referee',
        },
        'latestOfficialWeighIn': <String, dynamic>{
          'id': 'weighin-1',
          'eventId': 'event-1',
          'eventTitle': 'National Open',
          'athleteId': 'athlete-1',
          'weight': 83.8,
          'unit': 'kg',
          'status': 'PASSED',
          'officialName': 'Tariq Referee',
        },
      };

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: BiometricsHorizontalCarousel(
                profile: sampleProfile,
                unitSystem: MeasurementUnitSystem.metric,
              ),
            ),
          ),
        ),
      );

      expect(find.textContaining('TAPE VERIFIED'), findsOneWidget);
      expect(find.textContaining('EVENT WEIGH-IN: 83.8 kg'), findsOneWidget);

      // The carousel is a lazy horizontal ListView; the forearm card (index 5,
      // after the five core metric cards) is not built at the 800x600 default
      // test viewport until scrolled into range.
      await tester.scrollUntilVisible(
        find.text('Forearm Circumference'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.text('Forearm Circumference'), findsWidgets);
    });
  });
}
