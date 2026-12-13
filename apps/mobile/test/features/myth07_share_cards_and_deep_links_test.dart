import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:mobile/core/cache/mythic_swr_cache.dart';
import 'package:mobile/core/providers/athlete_provider.dart';
import 'package:mobile/core/providers/dependency_providers.dart';
import 'package:mobile/core/providers/live_matches_provider.dart';
import 'package:mobile/core/providers/state_providers.dart';
import 'package:mobile/core/routing/app_router.dart';
import 'package:mobile/core/storage/hive_storage.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/official_qr_pass_sheet.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/match/screens/head_to_head_screen.dart';
import 'package:mobile/features/match/screens/match_detail_screen.dart';
import 'package:mobile/features/sharing/models/share_card_models.dart';
import 'package:mobile/features/sharing/services/share_card_export_service.dart';
import 'package:mobile/features/sharing/widgets/public_share_qr_view.dart';
import 'package:mobile/features/sharing/widgets/share_card_preview_sheet.dart';
import 'package:mobile/features/sharing/widgets/shareable_fighter_card_widget.dart';
import 'package:mobile/features/sharing/widgets/shareable_matchup_card_widget.dart';
import 'package:mobile/features/sharing/widgets/shareable_official_result_card_widget.dart';

class _TestAuthNotifier extends StateNotifier<AuthState>
    implements AuthNotifier {
  _TestAuthNotifier(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHiveStorage extends HiveStorage {
  final Map<String, dynamic> _store = <String, dynamic>{};

  @override
  Future<void> cacheData(String key, dynamic value) async {
    _store[key] = value;
  }

  @override
  dynamic getCachedData(String key) => _store[key];

  @override
  Future<void> evictCache(String key) async {
    _store.remove(key);
  }

  @override
  Future<void> evictByPrefix(String prefix) async {
    _store.removeWhere((k, _) => k.startsWith(prefix));
  }
}

class _FakeAthleteProfileNotifier extends AthleteProfileNotifier {
  final Map<String, dynamic> _profile;
  _FakeAthleteProfileNotifier(this._profile);

  @override
  Future<Map<String, dynamic>> build() async => _profile;
}

class _FakeAthleteComparisonNotifier extends AthleteComparisonNotifier {
  final Map<String, dynamic> _data;
  _FakeAthleteComparisonNotifier(this._data);

  @override
  Future<Map<String, dynamic>> build(AthleteComparisonArgs arg) async => _data;
}

class _FakeMatchDetailNotifier extends MatchDetailNotifier {
  final Map<String, dynamic> _data;
  _FakeMatchDetailNotifier(this._data);

  @override
  Future<Map<String, dynamic>> build(String arg) async => _data;

  @override
  Future<void> refresh({bool forceRefresh = true}) async {}
}

class _RecordingSharePlatformDelegate implements ShareCardPlatformDelegate {
  int shareCalls = 0;
  int saveCalls = 0;
  String? lastSharedFileName;
  String? lastSharedText;
  int lastSharedByteLength = 0;
  String? lastSavedFileName;
  int lastSavedByteLength = 0;

  @override
  Future<ShareCardPlatformActionResult> sharePng({
    required Uint8List pngBytes,
    required String fileName,
    required String shareText,
    String? subject,
  }) async {
    shareCalls++;
    lastSharedFileName = fileName;
    lastSharedText = shareText;
    lastSharedByteLength = pngBytes.length;
    return const ShareCardPlatformActionResult(
      success: true,
      message: 'Share sheet opened',
    );
  }

  @override
  Future<ShareCardPlatformActionResult> savePngToGallery({
    required Uint8List pngBytes,
    required String fileName,
  }) async {
    saveCalls++;
    lastSavedFileName = fileName;
    lastSavedByteLength = pngBytes.length;
    return const ShareCardPlatformActionResult(
      success: true,
      message: 'Saved card image to Pictures/ArmSphere',
    );
  }
}

Widget _wrapThemed({
  required ArmSphereVisualTheme visualTheme,
  required Widget child,
  List<Override> overrides = const <Override>[],
  double width = 360,
  double height = 780,
}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: AppTheme.themeFor(visualTheme),
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, height)),
        child: child,
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    ShareCardExportService.resetPlatformDelegateForTesting();
  });

  group('MYTH-07 — Public Domain Two-Path Rule & Strict Official QR Isolation', () {
    test('default build config resolves Path B cleanly without fake domains', () {
      final config = PublicShareLinkConfig();
      expect(config.isPathBFallback, isTrue);
      expect(config.isPathAConfigured, isFalse);
      expect(config.baseUrl, isNull);
      expect(config.buildAthleteProfileUrl('ath_101'), isNull);
      expect(config.buildOfficialResultUrl('match_202'), isNull);
      expect(
        config.buildMatchupUrl(athleteId1: 'ath_1', athleteId2: 'ath_2'),
        isNull,
      );
      expect(config.buildTeamUrl('team_77'), isNull);
      expect(config.buildEventUrl('event_88'), isNull);
    });

    test('Path A builds canonical HTTPS URLs and blocks Official QR prefix', () {
      final config = PublicShareLinkConfig(
        configuredBaseUrl: 'https://app.armsphere.com/',
      );
      expect(config.isPathAConfigured, isTrue);
      expect(config.isPathBFallback, isFalse);

      final athleteUrl = config.buildAthleteProfileUrl('ath_77');
      final matchupById = config.buildMatchupUrl(matchId: 'bout_19');
      final matchupPair = config.buildMatchupUrl(
        athleteId1: 'ath_1',
        athleteId2: 'ath_2',
      );
      final resultUrl = config.buildOfficialResultUrl('bout_19');
      final teamUrl = config.buildTeamUrl('team_9');
      final eventUrl = config.buildEventUrl('tourney_5');

      expect(athleteUrl, 'https://app.armsphere.com/athlete/ath_77');
      expect(
        matchupById,
        'https://app.armsphere.com/matches/bout_19/head-to-head',
      );
      expect(
        matchupPair,
        'https://app.armsphere.com/matches/head-to-head?athleteId1=ath_1&athleteId2=ath_2',
      );
      expect(resultUrl, 'https://app.armsphere.com/matches/bout_19');
      expect(teamUrl, 'https://app.armsphere.com/teams/team_9');
      expect(eventUrl, 'https://app.armsphere.com/tournament/tourney_5');

      for (final url in <String?>[
        athleteUrl,
        matchupById,
        matchupPair,
        resultUrl,
        teamUrl,
        eventUrl,
      ]) {
        expect(url, isNotNull);
        expect(url!.startsWith('https://'), isTrue);
        expect(url.contains('ARMSPHERE-ATHLETE-QR:'), isFalse);
      }

      // Rejects placeholder IDs and injected check-in credential payloads
      expect(config.buildAthleteProfileUrl('_'), isNull);
      expect(config.buildAthleteProfileUrl('me'), isNull);
      expect(
        config.buildAthleteProfileUrl('ARMSPHERE-ATHLETE-QR:user_42'),
        isNull,
      );
      expect(
        () => PublicShareLinkConfig.assertSafePublicSharePayload(
          'ARMSPHERE-ATHLETE-QR:user_42',
        ),
        throwsStateError,
      );
      expect(
        () => PublicShareLinkConfig.assertSafePublicSharePayload(
          'http://insecure.armsphere.com/athlete/1',
        ),
        throwsStateError,
      );
    });

    test('OfficialQrPassSheet OfflineQrPassPayload remains completely isolated', () {
      final now = DateTime.now().toUtc();
      final official = OfflineQrPassPayload(
        userId: 'user_official_99',
        displayName: 'Tariq Khan',
        qrPayload: 'ARMSPHERE-ATHLETE-QR:user_official_99',
        verificationLabel: 'TIER 2 VERIFIED',
        officialEventEligible: true,
        cachedAt: now,
        expiresAt: now.add(const Duration(hours: 24)),
      );
      expect(official.qrPayload, 'ARMSPHERE-ATHLETE-QR:user_official_99');
      expect(official.isUsableOffline(now: now), isTrue);
      // Confirm public share assertion rejects official check-in credential
      expect(
        () => PublicShareLinkConfig.assertSafePublicSharePayload(
          official.qrPayload,
        ),
        throwsStateError,
      );
    });
  });

  group('MYTH-07 — Regional Landmark Mapper (6 Regions + Safe Fallbacks)', () {
    test('maps all 6 supported regions accurately', () {
      final isb = resolveRegionalLandmark(
        province: 'Islamabad Capital Territory',
        city: 'Islamabad',
      );
      expect(isb.kind, RegionalLandmarkKind.islamabadFaisal);
      expect(isb.assetPath, RegionalLandmarkAssets.islamabadFaisal);

      // Rawalpindi in Punjab maps accurately to Islamabad / Twin Cities
      final pindi = resolveRegionalLandmark(
        province: 'Punjab',
        city: 'Rawalpindi',
      );
      expect(pindi.kind, RegionalLandmarkKind.islamabadFaisal);
      expect(pindi.hadCityRegionMismatch, isFalse);

      final lhr = resolveRegionalLandmark(
        province: 'Punjab',
        city: 'Lahore',
      );
      expect(lhr.kind, RegionalLandmarkKind.lahoreMinar);
      expect(lhr.assetPath, RegionalLandmarkAssets.lahoreMinar);

      final kpk = resolveRegionalLandmark(
        province: 'Khyber Pakhtunkhwa',
        city: 'Peshawar',
      );
      expect(kpk.kind, RegionalLandmarkKind.kpkKhyber);
      expect(kpk.assetPath, RegionalLandmarkAssets.kpkKhyber);

      final khi = resolveRegionalLandmark(
        province: 'Sindh',
        city: 'Karachi',
      );
      expect(khi.kind, RegionalLandmarkKind.karachiQuaid);
      expect(khi.assetPath, RegionalLandmarkAssets.karachiQuaid);

      final qta = resolveRegionalLandmark(
        province: 'Balochistan',
        city: 'Quetta',
      );
      expect(qta.kind, RegionalLandmarkKind.balochistanPass);
      expect(qta.assetPath, RegionalLandmarkAssets.balochistanPass);

      final northGb = resolveRegionalLandmark(
        province: 'Gilgit-Baltistan',
        city: 'Skardu',
      );
      expect(northGb.kind, RegionalLandmarkKind.northPeaks);
      expect(northGb.assetPath, RegionalLandmarkAssets.northPeaks);

      final northAjk = resolveRegionalLandmark(
        province: 'Azad Kashmir',
        city: 'Muzaffarabad',
      );
      expect(northAjk.kind, RegionalLandmarkKind.northPeaks);
      expect(northAjk.assetPath, RegionalLandmarkAssets.northPeaks);
    });

    test('falls back to obsidian on null, unknown, non-Lahore Punjab, or mismatch', () {
      final emptyRes = resolveRegionalLandmark(province: null, city: null);
      expect(emptyRes.usesObsidianFallback, isTrue);
      expect(emptyRes.assetPath, isNull);

      final futureRes = resolveRegionalLandmark(
        province: 'Future Region X',
        city: 'Unknown City',
      );
      expect(futureRes.usesObsidianFallback, isTrue);

      // City-specific Punjab accuracy: Multan should NOT display Minar-e-Pakistan
      final multanRes = resolveRegionalLandmark(
        province: 'Punjab',
        city: 'Multan',
      );
      expect(multanRes.usesObsidianFallback, isTrue);

      // Contradictory city/province -> obsidian fallback + mismatch flag
      final mismatch = resolveRegionalLandmark(
        province: 'Punjab',
        city: 'Karachi',
      );
      expect(mismatch.usesObsidianFallback, isTrue);
      expect(mismatch.hadCityRegionMismatch, isTrue);
    });
  });

  group('MYTH-07 — ShareableFighterCardWidget (360dp, Dual Themes, Path A/B)', () {
    final longNameProfile = <String, dynamic>{
      'id': 'ath_long_77',
      'displayName': 'Muhammad Alexander Qureshi-Al-Mansoor',
      'username': 'iron_qureshi',
      'city': 'Karachi',
      'province': 'Sindh',
      'weightClass': '95kg Senior',
      'rightArmElo': 1745,
      'leftArmElo': 1620,
      'wins': 14,
      'losses': 4,
      // Explicitly unverified, no rank, no photo -> must not invent badges
      'identityVerificationStatus': 'UNVERIFIED',
    };

    for (final appTheme in ArmSphereVisualTheme.values) {
      for (final cardStyle in ShareCardVisualStyle.values) {
        testWidgets(
          'renders ${cardStyle.name} Fighter Card in ${appTheme.name} at 360dp with Path B & missing photo without overflow',
          (tester) async {
            final cardData = ShareableFighterCardData.fromProfile(
              longNameProfile,
              activeTeamName: 'Karachi Iron Titans',
            );
            expect(cardData.isTier2Verified, isFalse);
            expect(cardData.rankPosition, isNull);
            expect(cardData.photoUrl, isNull);

            await tester.pumpWidget(
              _wrapThemed(
                visualTheme: appTheme,
                width: 360,
                height: 760,
                child: Scaffold(
                  body: Center(
                    child: SizedBox(
                      width: 320,
                      child: ShareableFighterCardWidget(
                        data: cardData,
                        style: cardStyle,
                        linkConfig: PublicShareLinkConfig(configuredBaseUrl: ''),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();

            expect(tester.takeException(), isNull);
            expect(
              find.byKey(ValueKey<String>('shareable_fighter_card_${cardStyle.name}')),
              findsOneWidget,
            );
            expect(find.byKey(const ValueKey<String>('fighter_card_footer_path_b')), findsOneWidget);
            expect(find.byType(PublicShareQrMatrixView), findsNothing);
            expect(find.textContaining('armsphere.app'), findsNothing);
            expect(find.textContaining('ARMSPHERE-ATHLETE-QR:'), findsNothing);
            expect(find.textContaining('TIER 2 VERIFIED'), findsNothing);
            expect(find.text('@iron_qureshi'), findsOneWidget);
          },
        );
      }
    }

    testWidgets('Path A Fighter Card renders PublicShareQrMatrixView with HTTPS URL only', (tester) async {
      final cardData = ShareableFighterCardData.fromProfile(
        <String, dynamic>{
          ...longNameProfile,
          'identityVerificationStatus': 'VERIFIED',
          'nationalRank': 3,
        },
      );
      final pathAConfig = PublicShareLinkConfig(
        configuredBaseUrl: 'https://app.armsphere.com',
      );

      await tester.pumpWidget(
        _wrapThemed(
          visualTheme: ArmSphereVisualTheme.forgedMythic,
          child: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                child: ShareableFighterCardWidget(
                  data: cardData,
                  style: ShareCardVisualStyle.forgedGold,
                  linkConfig: pathAConfig,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey<String>('fighter_card_footer_path_a')), findsOneWidget);
      final qrWidget = tester.widget<PublicShareQrMatrixView>(
        find.byType(PublicShareQrMatrixView),
      );
      expect(qrWidget.publicUrl, 'https://app.armsphere.com/athlete/ath_long_77');
      expect(qrWidget.publicUrl.contains('ARMSPHERE-ATHLETE-QR:'), isFalse);
      expect(find.text('TIER 2 VERIFIED'), findsOneWidget);
      expect(find.text('#3'), findsOneWidget);
    });
  });

  group('MYTH-07 — Matchup Card & Official Result Card Truthful Gating', () {
    testWidgets('ShareableMatchupCardWidget renders paired athletes cleanly in Path A and Path B', (tester) async {
      const matchupData = ShareableMatchupCardData(
        matchId: 'match_500',
        redAthleteId: 'ath_red',
        blueAthleteId: 'ath_blue',
        redName: 'Zainab Tariq-Al-Hussaini',
        blueName: 'Hamza Malik',
        redClubOrRegion: 'Lahore, Punjab',
        blueClubOrRegion: 'Peshawar, KPK',
        armLabel: 'RIGHT ARM',
        divisionLabel: '85KG SENIOR',
        redElo: 1680,
        blueElo: 1645,
        favorabilityHeadline: 'SLIGHT EDGE • ZAINAB',
        metrics: <MatchupCardMetricRow>[
          MatchupCardMetricRow(label: 'WIN RATE', redValue: '76%', blueValue: '71%'),
          MatchupCardMetricRow(label: 'FOREARM', redValue: '41.5 cm', blueValue: '40.0 cm'),
        ],
      );

      await tester.pumpWidget(
        _wrapThemed(
          visualTheme: ArmSphereVisualTheme.classicArena,
          child: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                child: ShareableMatchupCardWidget(
                  data: matchupData,
                  style: ShareCardVisualStyle.noirAura,
                  linkConfig: PublicShareLinkConfig(
                    configuredBaseUrl: 'https://app.armsphere.com',
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey<String>('matchup_card_footer_path_a')), findsOneWidget);
      final qr = tester.widget<PublicShareQrMatrixView>(
        find.byType(PublicShareQrMatrixView),
      );
      expect(
        qr.publicUrl,
        'https://app.armsphere.com/matches/match_500/head-to-head',
      );
      expect(qr.publicUrl.contains('ARMSPHERE-ATHLETE-QR:'), isFalse);
      expect(find.text('FOREARM'), findsOneWidget);
    });

    testWidgets('ShareableOfficialResultCardWidget shows winner & pins ONLY when verified and available', (tester) async {
      final verifiedMatch = <String, dynamic>{
        'id': 'bout_verified_1',
        'status': 'VERIFIED',
        'arm': 'RIGHT',
        'weightClass': '90kg',
        'eventName': 'Pakistan National Armwrestling Open',
        'athleteAId': 'ath_a',
        'athleteBId': 'ath_b',
        'athleteAName': 'Usman Raza',
        'athleteBName': 'Bilal Ahmed',
        'winnerId': 'ath_a',
        'score': '3-1',
        'resultMethod': 'PIN_VICTORY',
        'challengerEloChange': 18,
        'opponentEloChange': -18,
        'pinDominanceAvailable': true,
        'pinCountA': 3,
        'pinCountB': 1,
      };
      final verifiedData = ShareableOfficialResultCardData.fromMatch(
        matchId: 'bout_verified_1',
        matchData: verifiedMatch,
      );
      expect(verifiedData.canShareVerifiedResult, isTrue);
      expect(verifiedData.showPinTelemetry, isTrue);

      await tester.pumpWidget(
        _wrapThemed(
          visualTheme: ArmSphereVisualTheme.forgedMythic,
          child: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                child: ShareableOfficialResultCardWidget(
                  data: verifiedData,
                  style: ShareCardVisualStyle.forgedGold,
                  linkConfig: PublicShareLinkConfig(configuredBaseUrl: ''),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey<String>('official_result_card_winner_banner')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('official_result_card_pin_telemetry')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('official_result_card_neutral_safe_banner')), findsNothing);
      expect(find.byKey(const ValueKey<String>('result_card_footer_path_b')), findsOneWidget);
    });

    testWidgets('ShareableOfficialResultCardWidget hides winner & pin telemetry on unverified or conflicting bout', (tester) async {
      final conflictingMatch = <String, dynamic>{
        'id': 'bout_conflict_9',
        'status': 'VERIFIED',
        'arm': 'RIGHT',
        'athleteAId': 'ath_a',
        'athleteBId': 'ath_b',
        'athleteAName': 'Usman Raza',
        'athleteBName': 'Bilal Ahmed',
        // Contradicts score 0-3!
        'winnerId': 'ath_a',
        'score': '0-3',
        'pinDominanceAvailable': true,
        'pinCountA': 0,
        'pinCountB': 3,
      };
      final conflictData = ShareableOfficialResultCardData.fromMatch(
        matchId: 'bout_conflict_9',
        matchData: conflictingMatch,
      );
      expect(conflictData.canShareVerifiedResult, isFalse);
      expect(conflictData.showPinTelemetry, isFalse);

      await tester.pumpWidget(
        _wrapThemed(
          visualTheme: ArmSphereVisualTheme.classicArena,
          child: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                child: ShareableOfficialResultCardWidget(
                  data: conflictData,
                  style: ShareCardVisualStyle.classicTitanium,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey<String>('official_result_card_neutral_safe_banner')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('official_result_card_winner_banner')), findsNothing);
      expect(find.byKey(const ValueKey<String>('official_result_card_pin_telemetry')), findsNothing);
    });

    testWidgets('MatchDetailScreen exposes Official Result share button ONLY for verified bouts', (tester) async {
      final hive = _FakeHiveStorage();
      final authState = const AuthState(
        status: AuthStatus.authenticated,
        userProfile: <String, dynamic>{'id': 'u_1', 'role': 'ATHLETE'},
        activeRole: 'ATHLETE',
        verifiedRoles: <String>['ATHLETE'],
      );

      final pendingMatch = <String, dynamic>{
        'id': 'bout_pending_7',
        'status': 'PENDING_VERIFICATION',
        'arm': 'RIGHT',
        'athleteAId': 'ath_a',
        'athleteBId': 'ath_b',
        'athleteAName': 'Ali Raza',
        'athleteBName': 'Saad Khan',
      };

      await tester.pumpWidget(
        _wrapThemed(
          visualTheme: ArmSphereVisualTheme.forgedMythic,
          overrides: <Override>[
            hiveStorageProvider.overrideWithValue(hive),
            authProvider.overrideWith((_) => _TestAuthNotifier(authState)),
            matchDetailProvider('bout_pending_7').overrideWith(
              () => _FakeMatchDetailNotifier(pendingMatch),
            ),
            matchDetailSwrMetaProvider('bout_pending_7').overrideWith(
              (ref) => const SwrCacheMeta.empty(),
            ),
          ],
          child: const MatchDetailScreen(matchId: 'bout_pending_7'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('bout_share_official_result_btn')), findsNothing);
      expect(find.byKey(const ValueKey<String>('bout_appbar_share_result_btn')), findsNothing);

      final verifiedMatch = <String, dynamic>{
        'id': 'bout_ok_8',
        'status': 'VERIFIED',
        'arm': 'RIGHT',
        'athleteAId': 'ath_a',
        'athleteBId': 'ath_b',
        'athleteAName': 'Ali Raza',
        'athleteBName': 'Saad Khan',
        'winnerId': 'ath_a',
        'score': '3-0',
      };

      await tester.pumpWidget(
        _wrapThemed(
          visualTheme: ArmSphereVisualTheme.classicArena,
          overrides: <Override>[
            hiveStorageProvider.overrideWithValue(hive),
            authProvider.overrideWith((_) => _TestAuthNotifier(authState)),
            matchDetailProvider('bout_ok_8').overrideWith(
              () => _FakeMatchDetailNotifier(verifiedMatch),
            ),
            matchDetailSwrMetaProvider('bout_ok_8').overrideWith(
              (ref) => const SwrCacheMeta.empty(),
            ),
          ],
          child: const MatchDetailScreen(matchId: 'bout_ok_8'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('bout_appbar_share_result_btn')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('bout_share_official_result_btn')),
        200,
      );
      expect(find.byKey(const ValueKey<String>('bout_share_official_result_btn')), findsOneWidget);
    });

    testWidgets('HeadToHeadScreen shows Share Matchup Card when paired athletes exist', (tester) async {
      final authState = const AuthState(
        status: AuthStatus.authenticated,
        userProfile: <String, dynamic>{'id': 'u_1', 'role': 'ATHLETE'},
        activeRole: 'ATHLETE',
        verifiedRoles: <String>['ATHLETE'],
      );
      final comparisonPayload = <String, dynamic>{
        'athlete1': <String, dynamic>{
          'id': 'ath_1',
          'userId': 'u_1',
          'displayName': 'Salman Khan',
          'province': 'Punjab',
          'weightClass': '90kg',
          'rightArmElo': 1610,
          'leftArmElo': 1540,
          'wins': 9,
          'losses': 2,
          'forearmCircumference': 41.0,
        },
        'athlete2': <String, dynamic>{
          'id': 'ath_2',
          'userId': 'u_2',
          'displayName': 'Kamran Shah',
          'province': 'KPK',
          'weightClass': '90kg',
          'rightArmElo': 1590,
          'leftArmElo': 1550,
          'wins': 8,
          'losses': 3,
          'forearmCircumference': 39.5,
        },
        'headToHead': <String, dynamic>{
          'totalEncounters': 1,
          'athlete1Wins': 1,
          'athlete2Wins': 0,
        },
      };

      await tester.pumpWidget(
        _wrapThemed(
          visualTheme: ArmSphereVisualTheme.forgedMythic,
          overrides: <Override>[
            authProvider.overrideWith((_) => _TestAuthNotifier(authState)),
            athleteProfileProvider.overrideWith(
              () => _FakeAthleteProfileNotifier(
                Map<String, dynamic>.from(comparisonPayload['athlete1'] as Map),
              ),
            ),
            athleteComparisonProvider((athlete1Id: 'ath_1', athlete2Id: 'ath_2'))
                .overrideWith(() => _FakeAthleteComparisonNotifier(comparisonPayload)),
            headToHeadSwrMetaProvider.overrideWith(
              (ref) => const SwrCacheMeta.empty(),
            ),
          ],
          child: const HeadToHeadScreen(
            athleteId1: 'ath_1',
            athleteId2: 'ath_2',
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey<String>('tape_share_matchup_card_btn')),
        250,
      );
      expect(
        find.byKey(const ValueKey<String>('tape_share_matchup_card_btn')),
        findsOneWidget,
      );
    });
  });

  group('MYTH-07 — Memory-Safe Export, Style Switcher & Platform Actions', () {
    test('computeSafeExportPixelRatio caps ratio cleanly for low-memory devices', () {
      final normalRatio = computeSafeExportPixelRatio(
        logicalSize: const Size(360, 640),
      );
      expect(normalRatio, closeTo(3.0, 0.01));

      final lowMemRatio = computeSafeExportPixelRatio(
        logicalSize: const Size(360, 640),
        lowMemoryMode: true,
      );
      expect(lowMemRatio, lessThanOrEqualTo(2.0));

      final emptyRatio = computeSafeExportPixelRatio(
        logicalSize: Size.zero,
        lowMemoryMode: true,
      );
      expect(emptyRatio, 1.5);
    });

    testWidgets('ShareCardPreviewSheet switches all 3 styles and triggers copy action', (tester) async {
      final recorder = _RecordingSharePlatformDelegate();
      ShareCardExportService.overridePlatformDelegateForTesting(recorder);

      String? copiedClipboardText;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          final args = call.arguments as Map<dynamic, dynamic>;
          copiedClipboardText = args['text']?.toString();
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final cardData = ShareableFighterCardData.fromProfile(
        <String, dynamic>{
          'id': 'ath_55',
          'displayName': 'Tariq Mahmood',
          'username': 'tariq_m',
          'city': 'Islamabad',
          'province': 'Islamabad',
          'rightArmElo': 1700,
        },
      );

      await tester.pumpWidget(
        _wrapThemed(
          visualTheme: ArmSphereVisualTheme.classicArena,
          child: Scaffold(
            body: ShareCardPreviewSheet(
              sheetTitle: 'SHARE FIGHTER CARD',
              fileBaseName: 'armsphere_fighter_tariq',
              shareCaption: 'Tariq Mahmood (@tariq_m) on ArmSphere',
              copyableUrl: 'https://app.armsphere.com/athlete/ath_55',
              fallbackCopyLabel: 'Copy Handle',
              fallbackCopyText: '@tariq_m',
              cardBuilder: (style) => ShareableFighterCardWidget(
                data: cardData,
                style: style,
                linkConfig: PublicShareLinkConfig(
                  configuredBaseUrl: 'https://app.armsphere.com',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Default is Forged Gold even when app Settings theme is Classic Arena
      expect(find.byKey(const ValueKey<String>('shareable_fighter_card_forgedGold')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('share_card_style_noirAura')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('shareable_fighter_card_noirAura')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('share_card_style_classicTitanium')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('shareable_fighter_card_classicTitanium')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('share_card_copy_action_btn')));
      await tester.pumpAndSettle();
      expect(copiedClipboardText, 'https://app.armsphere.com/athlete/ath_55');
    });
  });

  group('MYTH-07 — Canonical Deep-Link Routes & Redirect Aliases', () {
    test('routerProvider resolves canonical athlete, team, tournament, and match routes', () {
      final container = ProviderContainer(
        overrides: <Override>[
          authProvider.overrideWith(
            (_) => _TestAuthNotifier(
              const AuthState(
                status: AuthStatus.authenticated,
                userProfile: <String, dynamic>{'id': 'u_1', 'role': 'ATHLETE'},
                activeRole: 'ATHLETE',
                verifiedRoles: <String>['ATHLETE'],
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      final router = container.read(routerProvider);
      final config = router.configuration;

      expect(config.findMatch(Uri.parse('/athlete/ath_123')).isNotEmpty, isTrue);
      expect(config.findMatch(Uri.parse('/athlete/public/ath_123')).isNotEmpty, isTrue);
      expect(config.findMatch(Uri.parse('/athletes/ath_123')).isNotEmpty, isTrue);
      expect(config.findMatch(Uri.parse('/teams/team_42')).isNotEmpty, isTrue);
      expect(config.findMatch(Uri.parse('/team/team_42')).isNotEmpty, isTrue);
      expect(config.findMatch(Uri.parse('/tournament/event_9')).isNotEmpty, isTrue);
      expect(config.findMatch(Uri.parse('/tournaments/event_9')).isNotEmpty, isTrue);
      expect(config.findMatch(Uri.parse('/matches/bout_77')).isNotEmpty, isTrue);
      expect(config.findMatch(Uri.parse('/matches/bout_77/head-to-head')).isNotEmpty, isTrue);
      expect(
        config
            .findMatch(
              Uri.parse('/matches/head-to-head?athleteId1=a1&athleteId2=a2'),
            )
            .isNotEmpty,
        isTrue,
      );
    });
  });
}
