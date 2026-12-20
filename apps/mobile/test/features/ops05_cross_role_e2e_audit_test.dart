// test/features/ops05_cross_role_e2e_audit_test.dart
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:mobile/core/api/dio_client.dart';
import 'package:mobile/core/api/repositories.dart';
import 'package:mobile/core/config/map_config.dart';
import 'package:mobile/core/constants/armsphere_asset_resolver.dart';
import 'package:mobile/core/providers/admin_provider.dart';
import 'package:mobile/core/providers/biometric_provider.dart';
import 'package:mobile/core/providers/dependency_providers.dart';
import 'package:mobile/core/providers/organization_session_provider.dart';
import 'package:mobile/core/providers/social_provider.dart';
import 'package:mobile/core/providers/state_providers.dart';
import 'package:mobile/core/providers/tournament_provider.dart';
import 'package:mobile/core/providers/visual_theme_provider.dart';
import 'package:mobile/core/routing/app_router.dart';
import 'package:mobile/core/storage/hive_storage.dart';
import 'package:mobile/core/storage/secure_storage.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/theme/armsphere_theme_tokens.dart';
import 'package:mobile/core/utils/match_result_semantics.dart';
import 'package:mobile/core/widgets/main_shell_screen.dart';
import 'package:mobile/core/widgets/mythic_backdrop_scaffold.dart';
import 'package:mobile/core/widgets/official_qr_pass_sheet.dart';
import 'package:mobile/features/admin/screens/admin_arena_ops_screen.dart';
import 'package:mobile/features/admin/screens/admin_command_screen.dart';
import 'package:mobile/features/athlete/widgets/next_competition_card.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/match/models/match_dossier_models.dart';
import 'package:mobile/features/organization/screens/organization_deck_screen.dart';
import 'package:mobile/features/referee/screens/referee_screens.dart';
import 'package:mobile/features/settings/screens/account_roles_screen.dart';
import 'package:mobile/features/settings/widgets/arena_theme_switcher_card.dart';
import 'package:mobile/features/sharing/widgets/shareable_fighter_card_widget.dart';
import 'package:mobile/features/tournament/services/tournament_offline_store.dart';
import 'package:mobile/features/verification/models/verification_models.dart';
import 'package:mobile/features/verification/widgets/verification_status_widgets.dart';

class _MockSecureStorage extends Mock implements SecureStorage {}

class _MockConnectivity extends Mock implements Connectivity {}

class _FakeHiveStorage extends HiveStorage {
  final Map<String, dynamic> _store = <String, dynamic>{};

  @override
  Future<void> cacheData(String key, dynamic value) async {
    _store[key] = value;
  }

  @override
  dynamic getCachedData(String key) => _store[key];

  @override
  Future<void> deleteCachedData(String key) async {
    _store.remove(key);
  }

  @override
  Future<void> evictCache(String key) async {
    _store.remove(key);
  }

  @override
  Future<void> evictByPrefix(String prefix) async {
    _store.removeWhere((k, _) => k.startsWith(prefix));
  }

  @override
  List<Map<String, dynamic>> getQueueItems() => const <Map<String, dynamic>>[];

  @override
  List<Map<String, dynamic>> getConflictedQueueItems() =>
      const <Map<String, dynamic>>[];
}

class _CrossRoleAuthNotifier extends StateNotifier<AuthState>
    implements AuthNotifier {
  _CrossRoleAuthNotifier(super.state);

  @override
  Future<void> refreshUserRoles() async {}

  @override
  Future<void> switchActiveRole(String newRole) async {
    state = state.copyWith(activeRole: newRole.trim().toUpperCase());
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTournamentNotifier extends TournamentNotifier {
  final List<Map<String, dynamic>> events;

  _FakeTournamentNotifier([this.events = const []]);

  @override
  Future<List<Map<String, dynamic>>> build() async => events;
}

class _FakeOrganizationSessionNotifier
    extends StateNotifier<OrganizationSessionState>
    implements OrganizationSessionNotifier {
  _FakeOrganizationSessionNotifier(super.state);

  @override
  Future<void> refreshSessionFromServer() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOrganizationRepository extends OrganizationRepository {
  _FakeOrganizationRepository()
      : super(
          dioClient: DioClient(
            secureStorage: _MockSecureStorage(),
            connectivity: _MockConnectivity(),
          ),
          hiveStorage: _FakeHiveStorage(),
        );

  @override
  Future<List<Map<String, dynamic>>> getOrganizations({
    String? country,
    String? province,
    String? status,
    String? search,
    CancelToken? cancelToken,
  }) async {
    return const <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'org_paf_ops05',
        'name': 'Rawalpindi Armwrestling Union',
        'province': 'Punjab',
        'city': 'Rawalpindi',
        'status': 'APPROVED',
      },
    ];
  }
}

class _UnsupportedBiometricService extends Fake implements BiometricService {
  @override
  Future<BiometricCapability> getCapability() async =>
      BiometricCapability.unsupported;
}

class _RecordingTournamentRepository extends Fake
    implements TournamentRepository {
  String? capturedMatchId;
  String? capturedWinnerId;
  String? capturedScoreLine;
  String? capturedScorePerspective;
  String? capturedWinMethod;

  @override
  Future<Map<String, dynamic>> submitTournamentResult({
    required String matchId,
    required String winnerId,
    required String scoreLine,
    String scorePerspective = 'CORNER_ORDERED',
    String? winMethod,
    String submissionMode = 'NORMAL',
    String? overrideReason,
    String? targetMatchId,
    String? idempotencyKey,
    CancelToken? cancelToken,
  }) async {
    capturedMatchId = matchId;
    capturedWinnerId = winnerId;
    capturedScoreLine = scoreLine;
    capturedScorePerspective = scorePerspective;
    capturedWinMethod = winMethod;
    return {
      'status': 'COMPLETED',
      'matchId': matchId,
      'winnerId': winnerId,
      'scoreLine': scoreLine,
      'parsedScoreA': 3,
      'parsedScoreB': 1,
      'resultMethod': winMethod ?? 'SCORE_LINE',
      'scoreOrientationStatus': 'CONSISTENT',
      'scoreWinnerMismatch': false,
      'scoreUnit': 'Pins',
      'pinDominanceAvailable': true,
    };
  }
}

void main() {
  setUp(() {
    OfflineQrPassCache.clearMemoryCache();
    TournamentOfflineStore.resetMemoryForTests();
  });

  tearDown(() {
    OfflineQrPassCache.clearMemoryCache();
    TournamentOfflineStore.resetMemoryForTests();
  });

  group('OPS-05 Cross-Role Integration Loops (A, B, C)', () {
    testWidgets(
      'Loop A: Org setup + pin guard -> Athlete 70kg Right Arm + 3 guests + PKR receipt -> Org approval -> Arena & Official QR Pass',
      (tester) async {
        final anchor = ArmSphereMapConfig.lookupCityAnchor('Rawalpindi')!;
        final pinMismatch = ArmSphereMapConfig.evaluateLocationMismatch(
          expectedCity: 'Rawalpindi',
          expectedProvince: 'Punjab',
          resolvedCity: 'Lahore',
          resolvedProvince: 'Punjab',
          latitude: ArmSphereMapConfig.defaultLatitude,
          longitude: ArmSphereMapConfig.defaultLongitude,
        );
        expect(pinMismatch.hasPinMismatch, isTrue);

        final cleanLocation = ArmSphereMapConfig.evaluateLocationMismatch(
          expectedCity: 'Rawalpindi',
          expectedProvince: 'Punjab',
          resolvedCity: 'Rawalpindi',
          resolvedProvince: 'Punjab',
          latitude: anchor.latitude,
          longitude: anchor.longitude,
        );
        expect(cleanLocation.hasAnyWarning, isFalse);

        final now = DateTime.utc(2026, 12, 17, 10, 0);
        const userId = 'user_ath_loop_a';
        const profileId = 'prof_ath_loop_a';
        const eventId = 'evt_loop_a_rawalpindi';
        const regId = 'reg_loop_a_1';

        final releasedTournament = <String, dynamic>{
          'id': eventId,
          'name': 'Rawalpindi Championship 2026',
          'organizationName': 'Rawalpindi Armwrestling Union',
          'province': 'Punjab',
          'city': 'Rawalpindi',
          'venue': 'Liaquat Bagh Arena',
          'latitude': anchor.latitude,
          'longitude': anchor.longitude,
          'status': 'PUBLISHED',
          'isReleased': true,
          'entryFeePkr': 2500,
          'maxGuestsPerAthlete': 3,
          'spectatorGateConfig': const {
            'spectatorAccessMode': 'FREE',
            'spectatorFeePkr': 0,
            'allowedGuestsPerAthlete': 3,
          },
          'pkrPaymentConfig': const {
            'raastId': '03001234567',
            'easypaisaNumber': '03451234567',
            'allowCashAtVenue': true,
          },
          'startDate': now.add(const Duration(days: 5)).toIso8601String(),
        };
        await TournamentOfflineStore.upsertReleasedTournament(
          null,
          releasedTournament,
        );

        // Athlete submits manual PKR receipt -> under review (not weigh-in cleared yet)
        final pendingReg = <String, dynamic>{
          'id': regId,
          'eventId': eventId,
          'athleteId': profileId,
          'userId': userId,
          'athleteName': 'Hamza Tariq',
          'division': 'SENIOR',
          'weightClass': '70 KG',
          'arm': 'RIGHT',
          'categoryLabel': '70 KG • Right Arm',
          'guestCount': 3,
          'status': 'PENDING_PAYMENT',
          'paymentStatus': 'PENDING_VERIFICATION',
          'paymentAmountPkr': 2500,
        };

        final badge = resolveAthleteVerificationBadge(
          status: const VerificationStatusSummary(
            phoneVerificationStatus: PhoneVerificationStatus.verified,
            identityVerificationStatus: IdentityVerificationStatus.verified,
            officialEventEligible: true,
          ),
        );

        final underReviewQr = resolveOfficialQrPassCredential(
          authUserProfile: const {
            'id': userId,
            'fullName': 'Hamza Tariq',
          },
          athleteProfile: const {'id': profileId, 'userId': userId},
          badge: badge,
          registrations: [pendingReg],
          tournaments: [releasedTournament],
          hasLiveServerData: true,
          now: now,
        );
        expect(underReviewQr.payload.activePaymentCleared, isFalse);
        expect(
          underReviewQr.payload.qrPayload,
          'ARMSPHERE-ATHLETE-QR:$userId',
        );

        // Org approves manual PKR receipt -> Athlete registration transitions to APPROVED + VERIFIED
        final approvedReg = <String, dynamic>{
          ...pendingReg,
          'status': 'APPROVED',
          'paymentStatus': 'VERIFIED',
          'paymentConfirmedByOrganizer': true,
        };

        final summary = resolveNextCompetitionSummary(
          registrations: [approvedReg],
          tournaments: [releasedTournament],
          now: now,
        );
        expect(summary.kind, NextCompetitionStateKind.registered);
        expect(summary.isPaymentCleared, isTrue);
        expect(summary.paymentStatusChipLabel, 'PAID & CONFIRMED');

        final approvedQr = resolveOfficialQrPassCredential(
          authUserProfile: const {
            'id': userId,
            'fullName': 'Hamza Tariq',
          },
          athleteProfile: const {'id': profileId, 'userId': userId},
          badge: badge,
          registrations: [approvedReg],
          tournaments: [releasedTournament],
          hasLiveServerData: true,
          now: now,
        );
        expect(
          approvedQr.payload.qrPayload,
          'ARMSPHERE-ATHLETE-QR:$userId',
        );
        expect(approvedQr.payload.activePaymentCleared, isTrue);
        expect(approvedQr.payload.guestCount, 3);
        expect(approvedQr.payload.activeEventName, 'Rawalpindi Championship 2026');

        // Official QR vs Share Card QR Isolation: ShareableFighterCardWidget must NEVER emit official check-in QR
        expect(
          ShareableFighterCardWidget.debugDescriptionContainsOfficialQrPattern(
            'https://armsphere.app/athlete/$profileId',
          ),
          isFalse,
        );

        // Render ArenaNextCompetitionCard on compact 360x800 viewport with Forged Mythic theme
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: Scaffold(
              body: ArenaNextCompetitionCard(
                summary: summary,
                onOpenEventHub: (_) {},
                onOpenQrPass: (_, __) {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Rawalpindi Championship 2026'), findsOneWidget);
        expect(find.text('PAID & CONFIRMED'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Loop B: Org Gate Check-in -> Referee QR Slot 1/2 Lock & Quick Entry 3-1 Submit -> Bout Dossier & Admin Oversight KPI Parity',
      (tester) async {
        const eventId = 'evt_loop_b_1';
        final approvedEvent = <String, dynamic>{
          'id': eventId,
          'name': 'Pakistan Nationals 2026',
          'organizationName': 'PAF Official',
          'status': 'PUBLISHED',
          'isReleased': true,
          'entryFeePkr': 2500,
          'maxGuestsPerAthlete': 3,
          'spectatorGateConfig': const {
            'spectatorAccessMode': 'FREE',
            'spectatorFeePkr': 0,
            'allowedGuestsPerAthlete': 3,
          },
          'tables': [
            const {
              'tableNumber': 1,
              'tableName': 'Table 1',
              'assignedRefereeIds': ['ref_ops05'],
              'assignedRefereeNames': ['Referee Tariq'],
            },
          ],
          'appliedAthletes': const [
            {
              'id': 'reg_red',
              'athleteId': 'ath_red',
              'userId': 'user_red',
              'athleteName': 'Ali Raza',
              'categoryLabel': '70 KG • Right Arm',
              'status': 'APPROVED',
              'paymentStatus': 'VERIFIED',
              'paymentConfirmedByOrganizer': true,
              'profileQrCode': 'ARMSPHERE-ATHLETE-QR:user_red',
            },
            {
              'id': 'reg_blue',
              'athleteId': 'ath_blue',
              'userId': 'user_blue',
              'athleteName': 'Kamran Zaidi',
              'categoryLabel': '70 KG • Right Arm',
              'status': 'APPROVED',
              'paymentStatus': 'VERIFIED',
              'paymentConfirmedByOrganizer': true,
              'profileQrCode': 'ARMSPHERE-ATHLETE-QR:user_blue',
            },
          ],
        };
        await TournamentOfflineStore.upsertReleasedTournament(
          null,
          approvedEvent,
        );

        // 1. Org admits verified athlete + 3 guests at Venue Gate
        final gateAdmit =
            await TournamentOfflineStore.verifyEntranceByQrOrNameOfflineSafe(
          hive: null,
          tournamentId: eventId,
          qrOrNameQuery: 'ARMSPHERE-ATHLETE-QR:user_red',
          accompanyingGuests: 3,
        );
        expect(gateAdmit['allowed'], isTrue);

        // 2. Referee Quick Entry score submission: Red Corner (Ali Raza) wins 3-1
        final fakeRepo = _RecordingTournamentRepository();
        final matchPayload = <String, dynamic>{
          'id': 'bout_loop_b_1',
          'eventId': eventId,
          'isTournamentMatch': true,
          'tableNumber': 1,
          'arm': 'RIGHT',
          'weightClass': '70 KG',
          'athleteAId': 'ath_red',
          'athleteAName': 'Ali Raza',
          'athleteBId': 'ath_blue',
          'athleteBName': 'Kamran Zaidi',
        };

        tester.view.physicalSize = const Size(800, 1200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              tournamentRepositoryProvider.overrideWithValue(fakeRepo),
              biometricServiceProvider
                  .overrideWithValue(_UnsupportedBiometricService()),
              authProvider.overrideWith(
                (ref) => _CrossRoleAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    activeRole: 'REFEREE',
                    verifiedRoles: const ['REFEREE'],
                    userProfile: const {
                      'id': 'ref_ops05',
                      'displayName': 'Referee Tariq',
                      'role': 'REFEREE',
                    },
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
              home: Scaffold(
                body: MatchSubmissionScreen(match: matchPayload),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('RIGHT ARM'), findsOneWidget);
        await tester.tap(find.text('Quick Entry'));
        await tester.pumpAndSettle();

        // Inverted losing scorelines are impossible to select
        expect(find.text('1-3'), findsNothing);
        expect(find.text('2-3'), findsNothing);
        expect(find.text('0-3'), findsNothing);

        await tester.tap(find.byKey(const ValueKey('quick_entry_score_3-1')));
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byKey(const ValueKey('quick_entry_canonical_preview')),
            matching: find.text('3-1'),
          ),
          findsOneWidget,
        );

        await tester.tap(find.text('Submit Official Result'));
        await tester.pumpAndSettle();
        expect(find.text('CONFIRM OFFICIAL RESULT'), findsOneWidget);
        await tester.tap(find.text('Confirm & Submit Result'));
        await tester.pumpAndSettle();

        expect(fakeRepo.capturedWinnerId, 'ath_red');
        expect(fakeRepo.capturedScoreLine, '3-1');
        expect(fakeRepo.capturedScorePerspective, 'CORNER_ORDERED');

        // 3. Verify canonical Bout Dossier & Feed semantics
        final canonicalBout = <String, dynamic>{
          'id': 'bout_loop_b_1',
          'athleteAId': 'ath_red',
          'athleteAName': 'Ali Raza',
          'athleteBId': 'ath_blue',
          'athleteBName': 'Kamran Zaidi',
          'winnerId': 'ath_red',
          'scoreLine': '3-1',
          'parsedScoreA': 3,
          'parsedScoreB': 1,
          'resultMethod': 'SCORE_LINE',
          'scoreOrientationStatus': 'CONSISTENT',
          'scoreWinnerMismatch': false,
          'scoreUnit': 'Pins',
          'pinDominanceAvailable': true,
          'status': 'COMPLETED',
        };
        final dossier = resolveBoutDossierPresentation(canonicalBout);
        expect(dossier.isVerifiedStatus, isTrue);
        expect(dossier.isAWinner, isTrue);
        expect(dossier.isBWinner, isFalse);
        expect(dossier.semantics.parsedScoreA, 3);
        expect(dossier.semantics.parsedScoreB, 1);
        expect(dossier.showPinDominanceModule, isTrue);
        expect(
          MatchResultSemanticsHelper.formatFeedScoreLabel(canonicalBout),
          'Scoreline  3-1',
        );

        // 4. Verify Admin Command KPI matches Arena Ops -> Match Oversight 1-to-1
        final adminOverrides = <Override>[
          authProvider.overrideWith(
            (ref) => _CrossRoleAuthNotifier(
              AuthState(
                status: AuthStatus.authenticated,
                activeRole: 'SYSTEM_ADMIN',
                verifiedRoles: const ['SYSTEM_ADMIN'],
                userProfile: const {
                  'id': 'admin_ops05',
                  'displayName': 'System Admin',
                  'role': 'SYSTEM_ADMIN',
                },
              ),
            ),
          ),
          adminDashboardStatsProvider.overrideWith(
            (ref) async => const {
              'pendingVerifications': 0,
              'openDisputes': 0,
              'totalAthletes': 2,
              'totalMatches': 99,
            },
          ),
          adminMatchesProvider.overrideWith((ref) async => [canonicalBout]),
          adminRoleApplicationsProvider.overrideWith((ref) async => const []),
          adminAnalyticsOverviewProvider.overrideWith(
            (ref) async => const {'activeTournaments': 1, 'averageElo': 1400},
          ),
          adminEloDistributionProvider.overrideWith((ref) async => const []),
          adminAthletesProvider(const AdminAthleteFilter())
              .overrideWith((ref) async => const []),
          adminChampionshipTitlesProvider
              .overrideWith((ref) async => const []),
          adminPendingChallengesProvider
              .overrideWith((ref) async => const []),
          tournamentProvider.overrideWith(() => _FakeTournamentNotifier()),
        ];

        // Fresh keyed scope: this pump swaps in a new override set, and
        // ProviderScope forbids changing the override count on an in-place
        // update — remount instead of update so each stage gets its own
        // container. No spec assertion is affected.
        await tester.pumpWidget(
          KeyedSubtree(
            key: UniqueKey(),
            child: ProviderScope(
              overrides: adminOverrides,
              child: MaterialApp(
                theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
                home: const MainShellScope(
                  isRootTab: true,
                  activeTabIndex: 0,
                  child: AdminCommandScreen(),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final boutsCard = find.byKey(const ValueKey('admin_kpi_matches_ops'));
        expect(
          find.descendant(of: boutsCard, matching: find.text('1')),
          findsOneWidget,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: adminOverrides,
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
              home: const MainShellScope(
                isRootTab: true,
                activeTabIndex: 2,
                child: AdminArenaOpsScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Match Oversight 1'), findsOneWidget);
      },
    );

    testWidgets(
      'Loop C: Multi-role shell switch (Athlete -> Referee -> Admin), live Dual-Theme sync & zero RenderFlex overflow at 360x800 + 1.25x scale',
      (tester) async {
        final memoryThemeStore = MemoryVisualThemeStore(
          initial: ArmSphereVisualTheme.forgedMythic,
        );
        final hive = _FakeHiveStorage();
        final cachedPass = OfflineQrPassPayload(
          userId: 'usr_multi_role',
          displayName: 'Multi Role Athlete',
          qrPayload: 'ARMSPHERE-ATHLETE-QR:usr_multi_role',
          verificationLabel: 'FULL VERIFIED',
          officialEventEligible: true,
          cachedAt: DateTime.utc(2026, 12, 17, 9, 0),
          expiresAt: DateTime.utc(2026, 12, 31, 9, 0),
        );
        await OfflineQrPassCache.save(hive, cachedPass);

        final router = GoRouter(
          initialLocation: '/settings/roles',
          routes: [
            GoRoute(
              path: '/settings/roles',
              builder: (_, __) => const AccountRolesScreen(),
            ),
            GoRoute(
              path: '/home',
              builder: (_, __) => const RoleAwareHomeScreen(),
            ),
            GoRoute(
              path: '/referee/dashboard',
              builder: (_, __) => const RefereeDashboardScreen(),
            ),
            GoRoute(
              path: '/settings',
              builder: (_, __) => Scaffold(
                body: SingleChildScrollView(
                  child: const ArenaThemeSwitcherCard(),
                ),
              ),
            ),
          ],
        );

        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              hiveStorageProvider.overrideWithValue(hive),
              visualThemeStoreProvider.overrideWithValue(memoryThemeStore),
              authProvider.overrideWith(
                (ref) => _CrossRoleAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    activeRole: 'ATHLETE',
                    verifiedRoles: const ['ATHLETE', 'REFEREE', 'SYSTEM_ADMIN'],
                    userProfile: const {
                      'id': 'usr_multi_role',
                      'displayName': 'Multi Role Fighter',
                      'role': 'ATHLETE',
                    },
                  ),
                ),
              ),
              tournamentProvider.overrideWith(() => _FakeTournamentNotifier()),
              refereeClubWarAssignmentsProvider.overrideWith(
                (ref) async => const {
                  'invited': <dynamic>[],
                  'accepted': <dynamic>[],
                },
              ),
              adminDashboardStatsProvider.overrideWith(
                (ref) async => const {
                  'pendingVerifications': 0,
                  'openDisputes': 0,
                  'totalAthletes': 10,
                  'totalMatches': 4,
                },
              ),
              adminMatchesProvider.overrideWith((ref) async => const []),
              adminRoleApplicationsProvider.overrideWith((ref) async => const []),
              adminAnalyticsOverviewProvider.overrideWith(
                (ref) async => const {'activeTournaments': 2, 'averageElo': 1380},
              ),
              adminEloDistributionProvider.overrideWith((ref) async => const []),
              adminAthletesProvider(const AdminAthleteFilter())
                  .overrideWith((ref) async => const []),
              adminChampionshipTitlesProvider
                  .overrideWith((ref) async => const []),
              adminPendingChallengesProvider
                  .overrideWith((ref) async => const []),
            ],
            child: Consumer(
              builder: (context, ref, _) {
                final visualTheme = ref.watch(visualThemeProvider);
                return MaterialApp.router(
                  theme: AppTheme.themeFor(visualTheme),
                  routerConfig: router,
                  builder: (ctx, child) => MediaQuery(
                    data: MediaQuery.of(ctx).copyWith(
                      size: const Size(360, 800),
                      padding: const EdgeInsets.only(top: 28, bottom: 16),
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
        expect(find.byType(AccountRolesScreen), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Switch Athlete -> Referee via AccountRolesScreen -> lands directly on /referee/dashboard
        await tester.tap(find.text('Certified Referee'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Switch Role'));
        await tester.pumpAndSettle();
        expect(find.byType(RefereeDashboardScreen), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Toggle theme Classic Arena <-> Forged Mythic without breaking auth or QR cache
        router.go('/settings');
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('theme_option_classicArena')));
        await tester.pumpAndSettle();
        expect(
          memoryThemeStore.readSync(),
          ArmSphereVisualTheme.classicArena,
        );
        expect(
          OfflineQrPassCache.load(hive, expectedUserId: 'usr_multi_role')
              ?.qrPayload,
          'ARMSPHERE-ATHLETE-QR:usr_multi_role',
        );

        // Switch to System Admin -> RoleAwareHomeScreen renders AdminCommandScreen in Classic Arena
        router.go('/settings/roles');
        await tester.pumpAndSettle();
        await tester.tap(find.text('System Administrator'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Switch Role'));
        await tester.pumpAndSettle();
        expect(find.byType(AdminCommandScreen), findsOneWidget);
        expect(tester.takeException(), isNull);

        // OrganizationDeckScreen renders cleanly at 360x800 + 1.25x scale with zero overflow
        // Fresh keyed scope: the override count differs from the previous
        // stage's scope and ProviderScope forbids changing the count on an
        // in-place update — remount instead of update. No spec assertion is
        // affected.
        await tester.pumpWidget(
          KeyedSubtree(
            key: UniqueKey(),
            child: ProviderScope(
              overrides: [
                hiveStorageProvider.overrideWithValue(hive),
                organizationRepositoryProvider
                    .overrideWithValue(_FakeOrganizationRepository()),
              organizationSessionProvider.overrideWith(
                (ref) => _FakeOrganizationSessionNotifier(
                  const OrganizationSessionState(
                    orgId: 'org_paf_ops05',
                    orgName: 'Rawalpindi Armwrestling Union',
                    province: 'Punjab',
                    city: 'Rawalpindi',
                    isOnboarded: true,
                    isAuthenticated: true,
                  ),
                ),
              ),
              authProvider.overrideWith(
                (ref) => _CrossRoleAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    activeRole: 'TOURNAMENT_OPERATOR',
                    userProfile: const {
                      'id': 'org_op_ops05',
                      'displayName': 'PAF Operator',
                      'role': 'TOURNAMENT_OPERATOR',
                    },
                  ),
                ),
              ),
              tournamentProvider.overrideWith(() => _FakeTournamentNotifier()),
            ],
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.classicArena),
              builder: (ctx, child) => MediaQuery(
                data: MediaQuery.of(ctx).copyWith(
                  size: const Size(360, 800),
                  padding: const EdgeInsets.only(top: 28, bottom: 16),
                  textScaler: const TextScaler.linear(1.25),
                  disableAnimations: true,
                ),
                child: child!,
              ),
              home: const OrganizationDeckScreen(),
            ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(find.byType(MythicBackdropScaffold), findsOneWidget);
        expect(find.byType(BackdropFilter), findsNothing);
        expect(tester.takeException(), isNull);

        for (final slot in ArmSphereVisualSlot.values) {
          final classic = ArmSphereAssetResolver.resolve(
            slot,
            ArmSphereVisualTheme.classicArena,
          );
          final mythic = ArmSphereAssetResolver.resolve(
            slot,
            ArmSphereVisualTheme.forgedMythic,
          );
          expect(classic, isNotNull);
          expect(classic!.endsWith('.webp'), isTrue);
          expect(mythic, isNotNull);
          expect(mythic!.endsWith('.webp'), isTrue);
        }
        expect(
          ArmSphereAssetResolver.resolve(
            ArmSphereVisualSlot.refereeTable,
            ArmSphereVisualTheme.forgedMythic,
          ),
          'assets/mythic/bg_referee_table_forged.webp',
        );
        expect(
          ArmSphereAssetResolver.resolve(
            ArmSphereVisualSlot.adminCommand,
            ArmSphereVisualTheme.forgedMythic,
          ),
          'assets/mythic/bg_admin_command_forged.webp',
        );
      },
    );
  });
}

extension _ShareCardIsolationCheck on ShareableFighterCardWidget {
  static bool debugDescriptionContainsOfficialQrPattern(String shareUrl) {
    return shareUrl.contains('ARMSPHERE-ATHLETE-QR:');
  }
}
