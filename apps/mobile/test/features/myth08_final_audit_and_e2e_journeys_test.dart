import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:mobile/core/cache/mythic_swr_cache.dart';
import 'package:mobile/core/constants/armsphere_asset_resolver.dart';
import 'package:mobile/core/constants/asset_paths.dart';
import 'package:mobile/core/providers/athlete_provider.dart';
import 'package:mobile/core/providers/dependency_providers.dart';
import 'package:mobile/core/providers/discover_provider.dart';
import 'package:mobile/core/providers/live_matches_provider.dart';
import 'package:mobile/core/providers/state_providers.dart';
import 'package:mobile/core/providers/tournament_provider.dart';
import 'package:mobile/core/providers/visual_theme_provider.dart';
import 'package:mobile/core/providers/theme_entitlements_provider.dart';
import 'package:mobile/core/routing/app_router.dart';
import 'package:mobile/core/storage/hive_storage.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/utils/match_result_semantics.dart';
import 'package:mobile/core/widgets/mythic_asset_image.dart';
import 'package:mobile/core/widgets/mythic_backdrop_scaffold.dart';
import 'package:mobile/core/widgets/official_qr_pass_sheet.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/match/screens/head_to_head_screen.dart';
import 'package:mobile/features/match/screens/match_detail_screen.dart';
import 'package:mobile/features/settings/widgets/arena_theme_switcher_card.dart';
import 'package:mobile/features/sharing/models/share_card_models.dart';
import 'package:mobile/features/sharing/widgets/public_share_qr_view.dart';
import 'package:mobile/features/sharing/widgets/shareable_fighter_card_widget.dart';
import 'package:mobile/features/sharing/widgets/shareable_official_result_card_widget.dart';
import 'package:mobile/features/tournament/screens/event_registration_screen.dart';
import 'package:mobile/features/tournament/services/tournament_offline_store.dart';
import 'package:mobile/features/verification/models/verification_models.dart';
import 'package:mobile/features/verification/providers/verification_provider.dart';
import 'package:mobile/features/verification/widgets/verification_status_widgets.dart';

/// Controlled test clock (MYTH-08): never depend on relative wall-clock
/// DateTime.now() for event schedules, QR pass freshness, or expiry checks.
final DateTime _kTestClockNow = DateTime.utc(2026, 6, 15, 10, 0);

const String _kLongAthleteNameA =
    'Muhammad Abdulrahman Al-Qureshi Khan';
const String _kLongAthleteNameB =
    'Sardar Humayun-ud-Din Afridi Baloch';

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

class _FakeTournamentNotifier extends TournamentNotifier {
  final List<Map<String, dynamic>> events;
  Map<String, dynamic>? lastRegistrationPayload;

  _FakeTournamentNotifier(this.events);

  @override
  Future<List<Map<String, dynamic>>> build() async => events;

  @override
  Future<void> refresh() async {}

  @override
  Future<Map<String, dynamic>?> registerAthlete({
    required String eventId,
    required String athleteId,
    required String division,
    required String weightClass,
    required String arm,
    String? divisionId,
    String? notes,
    int? guestCount,
    String? paymentMethod,
  }) async {
    lastRegistrationPayload = <String, dynamic>{
      'eventId': eventId,
      'athleteId': athleteId,
      'division': division,
      'weightClass': weightClass,
      'arm': arm,
      if (divisionId != null && divisionId.isNotEmpty) 'divisionId': divisionId,
      if (guestCount != null) 'guestCount': guestCount,
      if (paymentMethod != null) 'paymentMethod': paymentMethod,
    };
    return <String, dynamic>{'id': 'reg_myth08_01', 'status': 'CONFIRMED'};
  }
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

Future<void> _setViewport(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  tearDown(() {
    OfflineQrPassCache.clearMemoryCache();
  });

  // ===========================================================================
  // JOURNEY 1 — Verification Gate -> Event Registration -> Official QR Pass
  // ===========================================================================
  group('MYTH-08 Journey 1: Verification Gate, Registration & Official QR Lifecycle', () {
    testWidgets(
      'Tier 1 athlete is blocked at Event Registration while Tier 2 resolves canonical users.id Official QR Pass without cross-account leakage',
      (WidgetTester tester) async {
        await _setViewport(tester, const Size(360, 800));
        final fakeHive = _FakeHiveStorage();
        final scheduledStart =
            _kTestClockNow.add(const Duration(days: 20)).toIso8601String();
        final tournament = <String, dynamic>{
          'id': 'evt_paf_2026',
          'name': 'PAF National Armwrestling Open',
          'status': 'REGISTRATION_OPEN',
          'startDate': scheduledStart,
          'city': 'Islamabad',
          'province': 'Islamabad Capital Territory',
          'divisions': <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'div_sr_85_r',
              'division': 'SENIOR',
              'weightClass': '85kg',
              'arm': 'RIGHT',
              'entryFee': 2500,
              'currency': 'PKR',
            },
          ],
        };

        // Step A: Tier 1 (phone verified, identity unverified) is gated honestly.
        final tier1TournamentNotifier = _FakeTournamentNotifier([tournament]);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              hiveStorageProvider.overrideWithValue(fakeHive),
              mythicSwrStoreProvider.overrideWithValue(MythicSwrStore(hiveStorage: fakeHive)),
              authProvider.overrideWith(
                (ref) => _TestAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    userProfile: <String, dynamic>{
                      'id': 'user_tier1_a',
                      'displayName': _kLongAthleteNameA,
                      'role': 'ATHLETE',
                    },
                  ),
                ),
              ),
              athleteProfileProvider.overrideWith(
                () => _FakeAthleteProfileNotifier(<String, dynamic>{
                  'id': 'ath_row_tier1_a',
                  'userId': 'user_tier1_a',
                  'displayName': _kLongAthleteNameA,
                  'weightClass': '85kg',
                }),
              ),
              tournamentProvider.overrideWith(() => tier1TournamentNotifier),
              verificationStatusProvider.overrideWith(
                (ref) async => const VerificationStatusSummary(
                  phoneVerificationStatus: PhoneVerificationStatus.verified,
                  identityVerificationStatus:
                      IdentityVerificationStatus.unverified,
                  officialEventEligible: false,
                ),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
              home: const EventRegistrationScreen(tournamentId: 'evt_paf_2026'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(tier1TournamentNotifier.lastRegistrationPayload, isNull);

        // Step B: Official QR Pass uses canonical users.id (never athlete_profiles.id),
        // enforces 24h stale / 14d expiry under controlled clock, and blocks cross-account reads.
        const tier2Badge = AthleteVerificationBadgeInfo(
          label: 'TIER 2 SANCTIONED',
          semanticLabel: 'Tier 2 Sanctioned Athlete',
          color: AppTheme.emerald,
          icon: Icons.verified_rounded,
          isTier2Sanctioned: true,
          requiresAction: false,
        );
        final resolved = resolveOfficialQrPassCredential(
          authUserProfile: const <String, dynamic>{
            'id': 'user_tier2_canonical',
            'displayName': _kLongAthleteNameA,
          },
          athleteProfile: const <String, dynamic>{
            'id': 'athlete_profile_row_888',
            'userId': 'user_tier2_canonical',
          },
          badge: tier2Badge,
          registrations: <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'reg_active_1',
              'eventId': 'evt_paf_2026',
              'status': 'CONFIRMED',
              'division': 'SENIOR',
              'weightClass': '85kg',
              'arm': 'RIGHT',
            },
          ],
          tournaments: <Map<String, dynamic>>[tournament],
          hasLiveServerData: true,
          now: _kTestClockNow,
        );

        expect(resolved.payload.userId, equals('user_tier2_canonical'));
        expect(
          resolved.payload.qrPayload,
          equals('ARMSPHERE-ATHLETE-QR:user_tier2_canonical'),
        );
        expect(
          TournamentOfflineStore.buildSettingsIdentityQr(
            const <String, dynamic>{'id': 'user_tier2_canonical'},
          ),
          equals('ARMSPHERE-ATHLETE-QR:user_tier2_canonical'),
        );

        await OfflineQrPassCache.save(fakeHive, resolved.payload);
        final loadedA = OfflineQrPassCache.load(
          fakeHive,
          expectedUserId: 'user_tier2_canonical',
        );
        expect(loadedA, isNotNull);
        expect(
          loadedA!.isUsableOffline(
            now: _kTestClockNow.add(const Duration(hours: 12)),
          ),
          isTrue,
        );
        expect(
          loadedA.isStale(now: _kTestClockNow.add(const Duration(hours: 25))),
          isTrue,
        );
        expect(
          loadedA.isExpired(now: _kTestClockNow.add(const Duration(days: 15))),
          isTrue,
        );

        // Cross-account read isolation
        expect(
          OfflineQrPassCache.load(fakeHive, expectedUserId: 'user_other_b'),
          isNull,
        );

        // Logout revocation clears cached credential completely
        await OfflineQrPassCache.revokeAndClear(fakeHive);
        expect(
          OfflineQrPassCache.load(
            fakeHive,
            expectedUserId: 'user_tier2_canonical',
          ),
          isNull,
        );
      },
    );
  });

  // ===========================================================================
  // JOURNEY 2 — Tale of the Tape -> Official Bout Dossier -> Result Semantics
  // ===========================================================================
  group('MYTH-08 Journey 2: Tale of the Tape, Bout Dossier & Result Integrity', () {
    test('never synthesizes pin dominance from scoreline and never rewrites conflicting historical scores', () {
      final cleanMatch = MatchResultSemanticsHelper.evaluate(<String, dynamic>{
        'score': '3-1',
        'challengerId': 'ath_a',
        'opponentId': 'ath_b',
        'winnerId': 'ath_a',
        'pinDominanceAvailable': false,
      });
      expect(cleanMatch.hasConsistentNumericScore, isTrue);
      expect(cleanMatch.pinDominanceAvailable, isFalse);
      expect(cleanMatch.parsedScoreA, equals(3));
      expect(cleanMatch.parsedScoreB, equals(1));

      // Historical conflict: scoreline says 1-3 while winnerId says ath_a.
      // MUST preserve raw scores verbatim and flag scoreWinnerMismatch instead of reversing!
      final conflictedMatch = MatchResultSemanticsHelper.evaluate(<String, dynamic>{
        'score': '1-3',
        'challengerId': 'ath_a',
        'opponentId': 'ath_b',
        'winnerId': 'ath_a',
      });
      expect(conflictedMatch.parsedScoreA, equals(1));
      expect(conflictedMatch.parsedScoreB, equals(3));
      expect(conflictedMatch.hasScoreConflict, isTrue);
      expect(conflictedMatch.hasConsistentNumericScore, isFalse);
      expect(conflictedMatch.pinDominanceAvailable, isFalse);

      // Shareable Official Result Card suppresses winner crown and pin telemetry on conflicts
      final safeCardData = ShareableOfficialResultCardData.fromMatch(
        matchId: 'match_conflict_01',
        matchData: <String, dynamic>{
          'status': 'DISPUTED',
          'arm': 'RIGHT',
          'score': '1-3',
          'challengerId': 'ath_a',
          'opponentId': 'ath_b',
          'winnerId': 'ath_a',
          'scoreWinnerMismatch': true,
          'scoreOrientationStatus': 'CONFLICT',
          'pinDominanceAvailable': false,
          'challenger': <String, dynamic>{'displayName': _kLongAthleteNameA},
          'opponent': <String, dynamic>{'displayName': _kLongAthleteNameB},
        },
      );
      expect(safeCardData.canShareVerifiedResult, isFalse);
      expect(safeCardData.winnerDisplayName, isNull);
      expect(safeCardData.showPinTelemetry, isFalse);
    });

    testWidgets(
      'Tale of the Tape equal-ELO symmetry & Bout Dossier blocks official result share on unverified/conflicted bouts',
      (WidgetTester tester) async {
        await _setViewport(tester, const Size(412, 915));
        final fakeHive = _FakeHiveStorage();

        final comparisonData = <String, dynamic>{
          'athlete1': <String, dynamic>{
            'id': 'ath_a',
            'userId': 'usr_a',
            'displayName': _kLongAthleteNameA,
            'rightArmElo': 1420,
            'leftArmElo': 1380,
            'eloRating': 1420,
            'weightClass': '95kg',
            'winRate': 62.5,
            'winRateRight': 62.5,
            'winRateLeft': 60.0,
          },
          'athlete2': <String, dynamic>{
            'id': 'ath_b',
            'userId': 'usr_b',
            'displayName': _kLongAthleteNameB,
            'rightArmElo': 1420,
            'leftArmElo': 1380,
            'eloRating': 1420,
            'weightClass': '95kg',
            'winRate': 62.5,
            'winRateRight': 62.5,
            'winRateLeft': 60.0,
          },
          'winProbability': <String, dynamic>{
            'athlete1': 50.0,
            'athlete2': 50.0,
          },
          'headToHead': <String, dynamic>{
            'totalMatches': 0,
            'athlete1Wins': 0,
            'athlete2Wins': 0,
            'rightArm': <String, dynamic>{'athlete1Wins': 0, 'athlete2Wins': 0},
            'leftArm': <String, dynamic>{'athlete1Wins': 0, 'athlete2Wins': 0},
            'matches': const <Map<String, dynamic>>[],
          },
        };

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              hiveStorageProvider.overrideWithValue(fakeHive),
              mythicSwrStoreProvider.overrideWithValue(MythicSwrStore(hiveStorage: fakeHive)),
              athleteComparisonProvider.overrideWith(
                () => _FakeAthleteComparisonNotifier(comparisonData),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(1.25),
                  disableAnimations: true,
                ),
                child: child!,
              ),
              home: const HeadToHeadScreen(
                athleteId1: 'ath_a',
                athleteId2: 'ath_b',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.textContaining('50%'), findsWidgets);

        // Fully unmount the HeadToHead scope before pumping the MatchDetail
        // scope: riverpod rejects ProviderScope updates whose override set
        // changes origins (athleteComparisonProvider -> matchDetailProvider).
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        final conflictedBout = <String, dynamic>{
          'id': 'match_conflict_01',
          'status': 'DISPUTED',
          'arm': 'RIGHT',
          'score': '1-3',
          'winnerId': 'ath_a',
          'scoreWinnerMismatch': true,
          'scoreOrientationStatus': 'CONFLICT',
          'pinDominanceAvailable': false,
          'challengerId': 'ath_a',
          'opponentId': 'ath_b',
          'challenger': <String, dynamic>{
            'id': 'ath_a',
            'displayName': _kLongAthleteNameA,
          },
          'opponent': <String, dynamic>{
            'id': 'ath_b',
            'displayName': _kLongAthleteNameB,
          },
        };

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              hiveStorageProvider.overrideWithValue(fakeHive),
              mythicSwrStoreProvider.overrideWithValue(MythicSwrStore(hiveStorage: fakeHive)),
              matchDetailProvider.overrideWith(
                () => _FakeMatchDetailNotifier(conflictedBout),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
              home: const MatchDetailScreen(matchId: 'match_conflict_01'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.textContaining('Share Official Result'), findsNothing);
      },
    );
  });

  // ===========================================================================
  // JOURNEY 3 — Discover Filters, Public QR Isolation & Canonical Routes
  // ===========================================================================
  group('MYTH-08 Journey 3: Discover Filters, Public QR Guardrails & Routes', () {
    test('DiscoverFilterState keeps weightClass scoped to athletes and never applies to venues', () {
      const state = DiscoverFilterState(
        region: 'Punjab',
        weightClass: '85kg',
        verifiedOnly: true,
      );
      expect(state.hasRegion, isTrue);
      expect(state.hasWeightClass, isTrue);
      expect(state.hasAnyAthleteFilter, isTrue);
      expect(state.hasAnyVenueFilter, isTrue);

      const weightOnly = DiscoverFilterState(weightClass: '85kg');
      expect(weightOnly.hasAnyAthleteFilter, isTrue);
      expect(weightOnly.hasAnyVenueFilter, isFalse);

      final cleared = state.copyWith(weightClass: '');
      expect(cleared.hasWeightClass, isFalse);
      expect(cleared.region, equals('Punjab'));
    });

    test('Public share QR strictly enforces Path A vs Path B and rejects official check-in payloads', () {
      // Path B (unconfigured public web domain) -> omits QR & never fabricates armsphere.app
      final pathBConfig = PublicShareLinkConfig(configuredBaseUrl: '');
      expect(pathBConfig.isPathBFallback, isTrue);
      expect(pathBConfig.isPathAConfigured, isFalse);
      expect(pathBConfig.buildAthleteProfileUrl('ath_777'), isNull);
      expect(pathBConfig.buildOfficialResultUrl('match_99'), isNull);

      // Path A (explicitly configured HTTPS domain) -> encodes ONLY public route
      final pathAConfig = PublicShareLinkConfig(
        configuredBaseUrl: 'https://verified.example.org',
      );
      expect(pathAConfig.isPathAConfigured, isTrue);
      expect(
        pathAConfig.buildAthleteProfileUrl('ath_777'),
        equals('https://verified.example.org/athlete/ath_777'),
      );
      expect(
        pathAConfig.buildOfficialResultUrl('match_99'),
        equals('https://verified.example.org/matches/match_99'),
      );

      // Official QR payload MUST NEVER pass public share QR validation
      expect(
        () => PublicShareLinkConfig.assertSafePublicSharePayload(
          'ARMSPHERE-ATHLETE-QR:user_777',
        ),
        throwsStateError,
      );
      expect(
        pathAConfig.buildAthleteProfileUrl('ARMSPHERE-ATHLETE-QR:user_777'),
        isNull,
      );

      // Canonical routes including fixed /session route resolve cleanly in routerProvider
      final container = ProviderContainer(
        overrides: <Override>[
          authProvider.overrideWith(
            (_) => _TestAuthNotifier(
              AuthState(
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

      final config = container.read(routerProvider).configuration;
      for (final route in const <String>[
        '/tournaments',
        '/tournament/evt_1/register',
        '/athlete/profile',
        '/radar',
        '/community/feed',
        '/notifications',
        '/matches/match_99',
        '/matches/head-to-head?athleteId1=ath_a&athleteId2=ath_b',
        '/messages',
        '/session',
        '/athlete/ath_777',
      ]) {
        expect(
          config.findMatch(route).isNotEmpty,
          isTrue,
          reason: 'Expected canonical route $route to resolve in routerProvider',
        );
      }
    });
  });

  // ===========================================================================
  // JOURNEY 4 — Regional Landmarks, WCAG-AA Contrast & LIVE Dual-Theme QA
  // ===========================================================================
  group('MYTH-08 Journey 4: Regional Landmarks, WCAG-AA Contrast & Live Dual-Theme QA', () {
    test('all 6 regional landmarks map accurately with safe obsidian fallback for unknown/conflicting regions', () {
      expect(
        resolveRegionalLandmark(city: 'Islamabad', province: 'ICT').assetPath,
        equals(RegionalLandmarkAssets.islamabadFaisal),
      );
      expect(
        resolveRegionalLandmark(city: 'Lahore', province: 'Punjab').assetPath,
        equals(RegionalLandmarkAssets.lahoreMinar),
      );
      expect(
        resolveRegionalLandmark(
          city: 'Peshawar',
          province: 'Khyber Pakhtunkhwa',
        ).assetPath,
        equals(RegionalLandmarkAssets.kpkKhyber),
      );
      expect(
        resolveRegionalLandmark(city: 'Karachi', province: 'Sindh').assetPath,
        equals(RegionalLandmarkAssets.karachiQuaid),
      );
      expect(
        resolveRegionalLandmark(city: 'Quetta', province: 'Balochistan')
            .assetPath,
        equals(RegionalLandmarkAssets.balochistanPass),
      );
      expect(
        resolveRegionalLandmark(city: 'Skardu', province: 'Gilgit-Baltistan')
            .assetPath,
        equals(RegionalLandmarkAssets.northPeaks),
      );

      final unknown = resolveRegionalLandmark(city: 'UnknownCity', province: '');
      expect(unknown.usesObsidianFallback, isTrue);
      expect(unknown.assetPath, isNull);

      final conflict = resolveRegionalLandmark(
        city: 'Karachi',
        province: 'Balochistan',
      );
      expect(conflict.hadCityRegionMismatch, isTrue);
      expect(conflict.usesObsidianFallback, isTrue);
    });

    test('WCAG-AA >= 4.5:1 text contrast holds across canvas, cardSurface, modalSurface, and appBarSurface in BOTH themes', () {
      for (final tokens in <ArmSphereThemeTokens>[
        ArmSphereThemeTokens.classicArena(),
        ArmSphereThemeTokens.forgedMythic(),
      ]) {
        final surfaces = <Color>[
          tokens.canvas,
          tokens.cardSurface,
          tokens.modalSurface,
          tokens.appBarSurface,
        ];
        final bodyTextColors = <Color>[
          tokens.textPure,
          tokens.textPrimary,
          tokens.textSecondary,
          tokens.textMuted,
          tokens.primaryAccent,
          tokens.semanticEmerald,
          tokens.semanticAmber,
          tokens.combatSteelBlue,
        ];
        for (final surface in surfaces) {
          for (final fg in bodyTextColors) {
            expect(
              AppTheme.contrastRatio(fg, surface),
              greaterThanOrEqualTo(4.5),
              reason:
                  'Theme ${tokens.visualTheme.name}: fg=$fg on bg=$surface must meet WCAG-AA 4.5:1',
            );
          }
        }
        expect(tokens.modalSurface.a, greaterThanOrEqualTo(0.94));
      }
    });

    for (final viewport in const <Size>[Size(360, 800), Size(412, 915)]) {
      testWidgets(
        'LIVE theme switch (Forged Mythic <-> Classic Arena) at ${viewport.width.toInt()}x${viewport.height.toInt()} & 1.25x text scale preserves GoRouter route, OfflineQrPassCache, and renders Shareable Cards without overflow',
        (WidgetTester tester) async {
          await _setViewport(tester, viewport);

          final memoryStore = MemoryVisualThemeStore(
            initial: ArmSphereVisualTheme.forgedMythic,
          );
          final fakeHive = _FakeHiveStorage();
          await OfflineQrPassCache.save(
            fakeHive,
            OfflineQrPassPayload(
              userId: 'user_dual_theme',
              displayName: _kLongAthleteNameA,
              qrPayload: 'ARMSPHERE-ATHLETE-QR:user_dual_theme',
              verificationLabel: 'TIER 2 SANCTIONED',
              officialEventEligible: true,
              cachedAt: _kTestClockNow,
              expiresAt: _kTestClockNow.add(const Duration(days: 14)),
            ),
          );

          final fighterData = ShareableFighterCardData.fromProfile(
            const <String, dynamic>{
              'id': 'ath_777',
              'displayName': _kLongAthleteNameA,
              'username': 'abdulrahman_pk',
              'city': 'Peshawar',
              'province': 'Khyber Pakhtunkhwa',
              'weightClass': '85kg',
              'rightArmElo': 1580,
              'leftArmElo': 1490,
              'wins': 18,
              'losses': 3,
              'identityVerificationStatus': 'VERIFIED',
            },
          );

          final resultData = ShareableOfficialResultCardData.fromMatch(
            matchId: 'match_verified_99',
            matchData: const <String, dynamic>{
              'status': 'VERIFIED',
              'arm': 'RIGHT',
              'score': '3-1',
              'resultMethod': 'SCORE_LINE',
              'challengerId': 'ath_a',
              'opponentId': 'ath_b',
              'winnerId': 'ath_a',
              'pinDominanceAvailable': false,
              'eventName': 'PAF National Open 2026',
              'verifiedAt': '2026-06-15T10:00:00.000Z',
              'challenger': <String, dynamic>{
                'id': 'ath_a',
                'displayName': _kLongAthleteNameA,
              },
              'opponent': <String, dynamic>{
                'id': 'ath_b',
                'displayName': _kLongAthleteNameB,
              },
            },
          );

          final pathBConfig = PublicShareLinkConfig(configuredBaseUrl: '');

          final router = GoRouter(
            initialLocation: '/settings/dual-theme-audit',
            routes: <RouteBase>[
              GoRoute(
                path: '/settings/dual-theme-audit',
                builder: (context, state) => Consumer(
                  builder: (context, ref, _) {
                    final activeTheme = ref.watch(visualThemeProvider);
                    final tokens = ArmSphereThemeTokens.of(context);
                    return MythicBackdropScaffold(
                      visualSlot: ArmSphereVisualSlot.passportSanctum,
                      body: SafeArea(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'THEME:${activeTheme.name}',
                                style: TextStyle(color: tokens.textPrimary),
                              ),
                              const SizedBox(height: 12),
                              const ArenaThemeSwitcherCard(),
                              const SizedBox(height: 16),
                              const MythicAssetImage(
                                visualSlot: ArmSphereVisualSlot.roleHeroGrip,
                                height: 80,
                              ),
                              const SizedBox(height: 16),
                              ShareableFighterCardWidget(
                                data: fighterData,
                                style: ShareCardVisualStyle.forgedGold,
                                linkConfig: pathBConfig,
                              ),
                              const SizedBox(height: 16),
                              ShareableOfficialResultCardWidget(
                                data: resultData,
                                style: ShareCardVisualStyle.noirAura,
                                linkConfig: pathBConfig,
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                visualThemeStoreProvider.overrideWithValue(memoryStore),
                hiveStorageProvider.overrideWithValue(fakeHive),
                themeEntitlementsProvider.overrideWith(
                  (ref) => ThemeEntitlementsNotifier.fixed(
                    ref: ref,
                    initialState: ThemeEntitlementsState.forTesting(
                      hasForgedMythic: true,
                      cohort: 'launch_wave',
                    ),
                  ),
                ),
              ],
              child: Consumer(
                builder: (context, ref, _) {
                  final activeTheme = ref.watch(visualThemeProvider);
                  return MaterialApp.router(
                    theme: AppTheme.themeFor(activeTheme),
                    routerConfig: router,
                    builder: (context, child) => MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                        textScaler: const TextScaler.linear(1.25),
                        disableAnimations: true,
                      ),
                      child: child!,
                    ),
                  );
                },
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Starts in Forged Mythic; Path B omits QR matrix and never leaks official QR or fake domains
          expect(tester.takeException(), isNull);
          expect(find.text('THEME:forgedMythic'), findsOneWidget);
          expect(find.byType(PublicShareQrMatrixView), findsNothing);
          expect(find.textContaining('ARMSPHERE-ATHLETE-QR:'), findsNothing);
          expect(find.textContaining('armsphere.app'), findsNothing);

          // Live switch to Classic Arena
          await tester.tap(
            find.byKey(const ValueKey<String>('theme_option_classicArena')),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.text('THEME:classicArena'), findsOneWidget);
          expect(
            router.routeInformationProvider.value.uri.toString(),
            equals('/settings/dual-theme-audit'),
          );

          // Classic Arena resolves original bundled assets untouched
          // (target the hero grip image specifically: the scaffold's
          // passport-sanctum backdrop is also a MythicAssetImage and appears
          // earlier in the tree).
          final heroFinder = find.byWidgetPredicate(
            (w) =>
                w is MythicAssetImage &&
                w.visualSlot == ArmSphereVisualSlot.roleHeroGrip,
          );
          final heroWidget = tester.widget<MythicAssetImage>(heroFinder);
          expect(
            heroWidget.resolvedAssetPath(tester.element(heroFinder)),
            equals(ArmSphereAssets.heroWelcomeGrip),
          );

          // OfflineQrPassCache untouched across live theme switch
          final qrStillPresent = OfflineQrPassCache.load(
            fakeHive,
            expectedUserId: 'user_dual_theme',
          );
          expect(qrStillPresent, isNotNull);
          expect(
            qrStillPresent!.qrPayload,
            equals('ARMSPHERE-ATHLETE-QR:user_dual_theme'),
          );

          // Live switch back to Forged Mythic (degrades cleanly when mythic .webp absent)
          await tester.tap(
            find.byKey(const ValueKey<String>('theme_option_forgedMythic')),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.text('THEME:forgedMythic'), findsOneWidget);
          expect(
            router.routeInformationProvider.value.uri.toString(),
            equals('/settings/dual-theme-audit'),
          );
        },
      );
    }
  });
}
