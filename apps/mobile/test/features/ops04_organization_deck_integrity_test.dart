// test/features/ops04_organization_deck_integrity_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/config/map_config.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/armsphere_qr_scanner_modal.dart';
import 'package:mobile/features/tournament/screens/tournament_operator_hub_cards_views.dart';
import 'package:mobile/features/tournament/services/tournament_offline_store.dart';

/// Bounded frame pump for [ArmSphereQrScannerScreen] widget tests: the
/// scanner keeps a repeating scan-line animation alive under `flutter_test`,
/// so `pumpAndSettle` never returns while it is mounted.
Future<void> pumpScannerFrames(WidgetTester tester, [int frames = 40]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  group('OPS-04 Geolocation Anchor, Mismatch Guard & Weight Normalization', () {
    test('detects city pin mismatch against Lahore default and accepts true Rawalpindi coordinates', () {
      final anchor = ArmSphereMapConfig.lookupCityAnchor('Rawalpindi');
      expect(anchor, isNotNull);
      expect(anchor!.canonicalCity, 'Rawalpindi');
      expect(anchor.canonicalProvince, 'Punjab');
      expect(anchor.latitude, closeTo(33.5651, 0.01));
      expect(anchor.longitude, closeTo(73.0169, 0.01));

      final mismatch = ArmSphereMapConfig.evaluateLocationMismatch(
        expectedCity: 'Rawalpindi',
        expectedProvince: 'Punjab',
        resolvedCity: 'Lahore',
        resolvedProvince: 'Punjab',
        latitude: ArmSphereMapConfig.defaultLatitude,
        longitude: ArmSphereMapConfig.defaultLongitude,
      );
      expect(mismatch.hasPinMismatch, isTrue);
      expect(mismatch.hasAnyWarning, isTrue);
      expect(mismatch.headline, contains('Mismatch'));

      final validMatch = ArmSphereMapConfig.evaluateLocationMismatch(
        expectedCity: 'Rawalpindi',
        expectedProvince: 'Punjab',
        resolvedCity: 'Rawalpindi',
        resolvedProvince: 'Punjab',
        latitude: anchor.latitude,
        longitude: anchor.longitude,
      );
      expect(validMatch.hasPinMismatch, isFalse);
      expect(validMatch.hasCityProvinceConflict, isFalse);
      expect(validMatch.hasAnyWarning, isFalse);

      expect(
        ArmSphereMapConfig.toCompactProvinceLabel('Khyber Pakhtunkhwa'),
        'KPK',
      );
      expect(
        ArmSphereMapConfig.toCompactProvinceLabel('Islamabad Capital Territory'),
        'Islamabad',
      );
    });

    test('normalizes bare numeric weight tokens cleanly to canonical kg tokens', () {
      expect(TournamentOfflineStore.normalizeWeightToken('55'), '55kg');
      expect(TournamentOfflineStore.normalizeWeightToken('70 KG'), '70kg');
      expect(TournamentOfflineStore.normalizeWeightToken('105+'), '105kg+');
    });
  });

  group('OPS-04 Walk-In ELO Integrity Lock & Gate/Weigh-In Eligibility', () {
    test('marks walk-in unrated entrants non-ELO and leaves rated opponents unchanged in bout submission', () async {
      final walkIn = <String, dynamic>{
        'id': 'walkin_u1',
        'athleteId': 'walkin_u1',
        'athleteName': 'Local Walk-In Puller',
        'registrationMode': 'WALK_IN_UNRATED',
        'isWalkInUnrated': true,
        'excludeFromElo': true,
        'rightArmElo': null,
      };
      final rated = <String, dynamic>{
        'id': 'rated_a1',
        'athleteId': 'rated_a1',
        'userId': 'user_rated_1',
        'athleteName': 'Hamza Khan',
        'rightArmElo': 1520,
        'eloRating': 1520,
      };

      expect(isWalkInUnratedAthlete(walkIn), isTrue);
      expect(isWalkInUnratedAthlete(rated), isFalse);
      expect(resolveAthleteElo(walkIn), isNull);
      expect(resolveAthleteElo(rated), 1520);
      expect(
        formatAthleteEloLabel(null, isWalkInUnrated: true),
        'Unrated • Non-ELO',
      );
      expect(
        isMatchEloExcluded(
          {'athleteAId': 'walkin_u1', 'athleteBId': 'rated_a1'},
          [walkIn, rated],
        ),
        isTrue,
      );

      final tournamentId = 'tourney_ops04_elo_guard';
      await TournamentOfflineStore.upsertReleasedTournament(null, {
        'id': tournamentId,
        'name': 'Rawalpindi Cup',
        'isReleased': true,
        'status': 'REGISTRATION_OPEN',
        'appliedAthletes': [walkIn, rated],
        'card3MatchupsState': {
          'matchesByCategory': {
            '80 KG • Right Arm': [
              {
                'id': 'match_walkin_guard_1',
                'athleteAId': 'walkin_u1',
                'athleteAName': 'Local Walk-In Puller',
                'athleteAIsWalkInUnrated': true,
                'athleteAElo': null,
                'athleteBId': 'rated_a1',
                'athleteBName': 'Hamza Khan',
                'athleteBElo': 1520,
                'excludeFromElo': true,
                'categoryLabel': '80 KG • Right Arm',
                'roundNumber': 1,
                'matchIndex': 1,
                'status': 'PENDING',
              },
            ],
          },
          'unlockedRoundsByCategory': <String, dynamic>{},
        },
      });

      final outcome = await TournamentOfflineStore.submitRefereeMatchResultOfflineSafe(
        hive: null,
        tournamentId: tournamentId,
        matchupId: 'match_walkin_guard_1',
        winnerId: 'walkin_u1',
        winnerName: 'Local Walk-In Puller',
        loserId: 'rated_a1',
        loserName: 'Hamza Khan',
        scoreLine: '3-1',
      );

      expect(outcome['eloTransferDelta'], 0);
      final updated = TournamentOfflineStore.getReleasedTournamentById(
        hive: null,
        tournamentId: tournamentId,
      )!;
      final updatedAthletes = (updated['appliedAthletes'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final updatedRated =
          updatedAthletes.firstWhere((a) => a['id'] == 'rated_a1');
      final updatedWalkIn =
          updatedAthletes.firstWhere((a) => a['id'] == 'walkin_u1');
      expect(updatedRated['rightArmElo'], 1520);
      expect(updatedWalkIn['rightArmElo'], isNull);
    });

    test('resolveAthleteTournamentEligibilityBlock & gate scanner enforce paid PKR status, cancelled lock, and 0..3 guest caps', () async {
      final paidTournament = <String, dynamic>{
        'id': 'tourney_ops04_gate_1',
        'name': 'Lahore Open 2026',
        'isReleased': true,
        'status': 'PUBLISHED',
        'entryFeePkr': 2500,
        'spectatorGateConfig': {
          'spectatorAccessMode': 'FREE',
          'spectatorFeePkr': 0,
          'allowedGuestsPerAthlete': 3,
        },
        'appliedAthletes': [
          {
            'id': 'reg_unpaid',
            'userId': 'user_unpaid',
            'athleteName': 'Unpaid Athlete',
            'categoryLabel': '80 KG • Right Arm',
            'status': 'PENDING_PAYMENT',
            'paymentStatus': 'PENDING_VERIFICATION',
            'paymentAmountPkr': 2500,
          },
          {
            'id': 'reg_cancelled',
            'userId': 'user_cancelled',
            'athleteName': 'Cancelled Athlete',
            'categoryLabel': '80 KG • Right Arm',
            'status': 'CANCELLED',
            'paymentStatus': 'VERIFIED',
          },
          {
            'id': 'reg_cleared',
            'userId': 'user_cleared',
            'athleteName': 'Cleared Athlete',
            'categoryLabel': '80 KG • Right Arm',
            'status': 'APPROVED',
            'paymentStatus': 'VERIFIED',
            'paymentConfirmedByOrganizer': true,
            'profileQrCode': 'ARMSPHERE-ATHLETE-QR:user_cleared',
          },
        ],
      };

      final athletes = (paidTournament['appliedAthletes'] as List)
          .cast<Map<String, dynamic>>();
      expect(
        resolveAthleteTournamentEligibilityBlock(athletes[0], paidTournament),
        contains('Card 2'),
      );
      expect(
        resolveAthleteTournamentEligibilityBlock(athletes[1], paidTournament),
        contains('CANCELLED'),
      );
      expect(
        resolveAthleteTournamentEligibilityBlock(athletes[2], paidTournament),
        isNull,
      );

      await TournamentOfflineStore.upsertReleasedTournament(null, paidTournament);

      final blockedUnpaid =
          await TournamentOfflineStore.verifyEntranceByQrOrNameOfflineSafe(
        hive: null,
        tournamentId: 'tourney_ops04_gate_1',
        qrOrNameQuery: 'ARMSPHERE-ATHLETE-QR:user_unpaid',
        accompanyingGuests: 0,
      );
      expect(blockedUnpaid['allowed'], isFalse);

      final admitted3Guests =
          await TournamentOfflineStore.verifyEntranceByQrOrNameOfflineSafe(
        hive: null,
        tournamentId: 'tourney_ops04_gate_1',
        qrOrNameQuery: 'ARMSPHERE-ATHLETE-QR:user_cleared',
        accompanyingGuests: 3,
      );
      expect(admitted3Guests['allowed'], isTrue);

      // Update cap to 0 -> 1 accompanying guest must be rejected
      await TournamentOfflineStore.upsertReleasedTournament(null, {
        ...paidTournament,
        'spectatorGateConfig': {
          'spectatorAccessMode': 'FREE',
          'spectatorFeePkr': 0,
          'allowedGuestsPerAthlete': 0,
        },
        'maxGuestsPerAthlete': 0,
      });

      final blockedGuestOnZeroCap =
          await TournamentOfflineStore.verifyEntranceByQrOrNameOfflineSafe(
        hive: null,
        tournamentId: 'tourney_ops04_gate_1',
        qrOrNameQuery: 'ARMSPHERE-ATHLETE-QR:user_cleared',
        accompanyingGuests: 1,
      );
      expect(blockedGuestOnZeroCap['allowed'], isFalse);
      expect(blockedGuestOnZeroCap['detail'], contains('0'));
    });
  });

  group('OPS-04 Widget Checks — PKR Reconciliation & QR Scanner Athlete Search', () {
    testWidgets(
      'Card2AppliedAthletesView renders PKR Reconciliation queue banner on paid tournaments and hides on free events',
      (tester) async {
        final athletes = [
          {
            'id': 'reg_p1',
            'userId': 'u_p1',
            'athleteName': 'Bilal Ahmed',
            'categoryLabel': '80 KG • Right Arm',
            'divisionLabel': '80 KG • Right Arm',
            'arm': 'RIGHT',
            'status': 'PENDING_PAYMENT',
            'paymentStatus': 'PENDING_VERIFICATION',
            'paymentAmountPkr': 2500,
          },
          {
            'id': 'reg_w1',
            'athleteName': 'Walk-In Guest',
            'categoryLabel': '80 KG • Right Arm',
            'divisionLabel': '80 KG • Right Arm',
            'arm': 'RIGHT',
            'registrationMode': 'WALK_IN_UNRATED',
            'isWalkInUnrated': true,
            'excludeFromElo': true,
          },
        ];

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
              home: Scaffold(
                body: Card2AppliedAthletesView(
                  tournament: const {
                    'id': '11111111-1111-4111-8111-111111111111',
                    'name': 'Lahore Open 2026',
                    'entryFeePkr': 2500,
                  },
                  separatedDivisions: const [
                    {
                      'divisionId': '80_RIGHT',
                      'label': '80 KG • Right Arm',
                    },
                  ],
                  appliedAthletes: athletes,
                  autoSaveBannerText: 'Saved',
                  onUpdateAthletes: (_) {},
                  onOpenWeighInForAthlete: (_) {},
                  onBackToHub: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('card2_pkr_reconciliation_banner')),
          findsOneWidget,
        );
        expect(find.text('PKR PAYMENT RECONCILIATION'), findsOneWidget);
        expect(find.text('Review PKR Payments'), findsOneWidget);
        expect(find.textContaining('1 Pending Review'), findsOneWidget);
        expect(find.text('WALK-IN • UNRATED'), findsOneWidget);
        expect(find.text('PAYMENT UNDER REVIEW'), findsOneWidget);

        // Free 0 PKR tournament -> reconciliation banner is absent
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
              home: Scaffold(
                body: Card2AppliedAthletesView(
                  tournament: const {
                    'id': 'free_evt_1',
                    'name': 'Community Open',
                    'entryFeePkr': 0,
                  },
                  separatedDivisions: const [
                    {
                      'divisionId': '80_RIGHT',
                      'label': '80 KG • Right Arm',
                    },
                  ],
                  appliedAthletes: [athletes.last],
                  autoSaveBannerText: 'Saved',
                  onUpdateAthletes: (_) {},
                  onOpenWeighInForAthlete: (_) {},
                  onBackToHub: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('card2_pkr_reconciliation_banner')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'ArmSphereQrScannerScreen supports searchableAthletes lookup emitting canonical ARMSPHERE-ATHLETE-QR:<uid>',
      (tester) async {
        String? validatedQr;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: ArmSphereQrScannerScreen<String>(
              title: 'Arena Gate QR Scanner',
              subtitle: 'Align the athlete Profile QR inside the frame',
              manualHint: 'Paste ARMSPHERE-ATHLETE-QR or User ID',
              manualButtonLabel: 'Verify Code',
              searchableAthletes: const [
                {
                  'id': 'reg_alpha',
                  'userId': 'user_alpha_77',
                  'athleteName': 'Salman Qureshi',
                  'categoryLabel': '85 KG • Right Arm',
                  'profileQrCode': 'ARMSPHERE-ATHLETE-QR:user_alpha_77',
                },
                {
                  'id': 'reg_beta',
                  'userId': 'user_beta_88',
                  'athleteName': 'Tariq Mehmood',
                  'categoryLabel': '95 KG • Left Arm',
                  'profileQrCode': 'ARMSPHERE-ATHLETE-QR:user_beta_88',
                },
              ],
              onValidate: (rawQr) async {
                validatedQr = rawQr;
                return QrScanValidationResult<String>.valid(rawQr);
              },
                ),
              ),
            ),
          ),
        );
        await pumpScannerFrames(tester);

        // Camera permission plugins are absent under flutter_test, so the
        // scanner falls back to manual entry (which auto-expands). Only tap
        // the accordion label if the athlete search field is not yet visible.
        final searchField =
            find.byKey(const ValueKey('armsphere_qr_athlete_search_input'));
        if (searchField.evaluate().isEmpty) {
          await tester.tap(
            find.text('Enter Profile QR, ID, or Search Athlete'),
          );
          await pumpScannerFrames(tester);
        }
        expect(searchField, findsOneWidget);
        await tester.enterText(searchField, 'Salman');
        await pumpScannerFrames(tester);

        final resultRow =
            find.byKey(const ValueKey('qr_scanner_athlete_user_alpha_77'));
        expect(resultRow, findsOneWidget);
        expect(
          find.byKey(const ValueKey('qr_scanner_athlete_user_beta_88')),
          findsNothing,
        );

        await tester.tap(resultRow);
        await pumpScannerFrames(tester);

        expect(validatedQr, 'ARMSPHERE-ATHLETE-QR:user_alpha_77');
      },
    );
  });
}
