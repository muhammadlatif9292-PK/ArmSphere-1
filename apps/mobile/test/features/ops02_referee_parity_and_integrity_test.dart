import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/core/api/repositories.dart';
import 'package:mobile/core/providers/biometric_provider.dart';
import 'package:mobile/core/providers/referee_provider.dart';
import 'package:mobile/core/providers/social_provider.dart';
import 'package:mobile/core/providers/state_providers.dart';
import 'package:mobile/core/providers/tournament_provider.dart';
import 'package:mobile/core/widgets/crystal_glass_nav_controls.dart';
import 'package:mobile/core/widgets/mythic_fighter_avatar.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/referee/screens/referee_screens.dart';
import 'package:mobile/features/settings/screens/account_roles_screen.dart';
import 'package:mobile/features/tournament/services/tournament_offline_store.dart';

class _TestAuthNotifier extends StateNotifier<AuthState> implements AuthNotifier {
  final ValueChanged<String>? onSwitchActiveRole;

  _TestAuthNotifier(super.state, {this.onSwitchActiveRole});

  @override
  Future<void> refreshUserRoles() async {}

  @override
  Future<void> switchActiveRole(String newRole) async {
    onSwitchActiveRole?.call(newRole);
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

class _UnsupportedBiometricService extends Fake implements BiometricService {
  @override
  Future<BiometricCapability> getCapability() async =>
      BiometricCapability.unsupported;
}

class _FakeAthleteRepository extends Fake implements AthleteRepository {
  final List<Map<String, dynamic>> results;

  _FakeAthleteRepository(this.results);

  @override
  Future<List<Map<String, dynamic>>> searchAthletes(
    String query, {
    String? province,
    String? weightClass,
    String? verificationStatus,
    int? limit,
    int? offset,
    CancelToken? cancelToken,
  }) async =>
      results;
}

class _RecordingTournamentRepository extends Fake implements TournamentRepository {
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
    };
  }
}

/// Bounded frame pump for screens hosting [ArmSphereQrScannerScreen]: the
/// scanner keeps a repeating scan-line animation alive under `flutter_test`,
/// so `pumpAndSettle` never returns while the modal route is on top.
Future<void> pumpScannerFrames(WidgetTester tester, [int frames = 40]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUp(() {
    TournamentOfflineStore.resetMemoryForTests();
  });

  tearDown(() {
    TournamentOfflineStore.resetMemoryForTests();
  });

  group('OPS-02 Certified Referee Parity & Score Integrity Tests', () {
    Widget buildRefereeTestApp({
      String initialLocation = '/referee/dashboard',
      List<Map<String, dynamic>> events = const [],
      List<Map<String, dynamic>> athleteSearchResults = const [],
    }) {
      final router = GoRouter(
        initialLocation: initialLocation,
        routes: [
          GoRoute(
            path: '/referee/dashboard',
            builder: (context, state) => const RefereeDashboardScreen(),
          ),
          GoRoute(
            path: '/referee/submit-scorepad',
            builder: (context, state) => MatchSubmissionScreen(
              match: state.extra as Map<String, dynamic>?,
            ),
          ),
          GoRoute(
            path: '/referee/certifications',
            builder: (context, state) =>
                const Scaffold(body: Text('TARGET: Certifications')),
          ),
          GoRoute(
            path: '/referee/search-athletes',
            builder: (context, state) => const AthleteSearchScreen(),
          ),
          GoRoute(
            path: '/referee/upload-evidence',
            builder: (context, state) => const EvidenceUploadScreen(),
          ),
          GoRoute(
            path: '/athlete/:id',
            builder: (context, state) => Scaffold(
              body: Text('TARGET: Athlete ${state.pathParameters['id']}'),
            ),
          ),
          GoRoute(
            path: '/settings',
            builder: (context, state) =>
                const Scaffold(body: Text('TARGET: Settings')),
          ),
          GoRoute(
            path: '/settings/roles',
            builder: (context, state) => const AccountRolesScreen(),
          ),
          GoRoute(
            path: '/home',
            builder: (context, state) =>
                const Scaffold(body: Text('TARGET: Athlete Home')),
          ),
        ],
      );

      return ProviderScope(
        overrides: [
          authProvider.overrideWith(
            (ref) => _TestAuthNotifier(
              AuthState(
                status: AuthStatus.authenticated,
                activeRole: 'REFEREE',
                verifiedRoles: const ['ATHLETE', 'REFEREE'],
                userProfile: {
                  'id': 'ref_1',
                  'displayName': 'Chief Ref Marcus',
                  'role': 'REFEREE',
                },
              ),
            ),
          ),
          tournamentProvider.overrideWith(() => _FakeTournamentNotifier(events)),
          athleteRepositoryProvider
              .overrideWithValue(_FakeAthleteRepository(athleteSearchResults)),
          refereeCertificationsProvider
              .overrideWith((ref) async => <Map<String, dynamic>>[]),
          refereeClubWarAssignmentsProvider.overrideWith(
            (ref) async =>
                const <String, dynamic>{'invited': <dynamic>[], 'accepted': <dynamic>[]},
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
        ),
      );
    }

    testWidgets(
      '1. Standalone RefereeDashboardScreen root shows Switch Role & Settings without phantom back/home pills',
      (tester) async {
        await tester.pumpWidget(buildRefereeTestApp());
        await tester.pumpAndSettle();

        expect(find.text('Referee Panel'), findsOneWidget);
        expect(find.byIcon(Icons.swap_horiz_rounded), findsOneWidget);
        expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
        expect(find.byType(CrystalBackButton), findsNothing);
        expect(find.byType(CrystalHomeButton), findsNothing);

        await tester.tap(find.byIcon(Icons.swap_horiz_rounded));
        await tester.pumpAndSettle();
        expect(find.byType(AccountRolesScreen), findsOneWidget);
      },
    );

    testWidgets(
      '2. Switching active role to REFEREE in AccountRolesScreen navigates directly to /referee/dashboard',
      (tester) async {
        String? switchedRole;
        final router = GoRouter(
          initialLocation: '/settings/roles',
          routes: [
            GoRoute(
              path: '/settings/roles',
              builder: (context, state) => const AccountRolesScreen(),
            ),
            GoRoute(
              path: '/referee/dashboard',
              builder: (context, state) =>
                  const Scaffold(body: Text('TARGET: Referee Workspace')),
            ),
            GoRoute(
              path: '/home',
              builder: (context, state) =>
                  const Scaffold(body: Text('TARGET: Athlete Home')),
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(
                (ref) => _TestAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    activeRole: 'ATHLETE',
                    verifiedRoles: const ['ATHLETE', 'REFEREE'],
                    userProfile: {
                      'id': 'ref_1',
                      'displayName': 'Chief Ref Marcus',
                      'role': 'ATHLETE',
                      'isOnboarded': true,
                    },
                  ),
                  onSwitchActiveRole: (r) => switchedRole = r,
                ),
              ),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Certified Referee'));
        await tester.pumpAndSettle();
        expect(find.text('Switch Role'), findsOneWidget);

        await tester.tap(find.text('Switch Role'));
        await tester.pumpAndSettle();

        expect(switchedRole, 'REFEREE');
        expect(find.text('TARGET: Referee Workspace'), findsOneWidget);
        expect(find.text('TARGET: Athlete Home'), findsNothing);
      },
    );

    testWidgets(
      '3. Referee Panel 3-tile row stays aligned without overflow at 320px width and opens Search Athletes',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(buildRefereeTestApp());
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Certifications'), findsOneWidget);
        expect(find.text('Search Athletes'), findsOneWidget);
        expect(find.text('Upload Evidence'), findsOneWidget);

        await tester.tap(find.text('Search Athletes'));
        await tester.pumpAndSettle();
        expect(find.text('Enter Ring / Real Name'), findsOneWidget);
      },
    );

    testWidgets(
      '4. Search Athletes renders MythicFighterAvatar and opens ELIGIBILITY DOSSIER modal on tap',
      (tester) async {
        await tester.pumpWidget(
          buildRefereeTestApp(
            initialLocation: '/referee/search-athletes',
            athleteSearchResults: const [
              {
                'id': 'ath_marcus',
                'displayName': 'Marcus Vance',
                'weightClass': '95kg',
                'province': 'Punjab',
                'rightArmElo': 1420,
                'leftArmElo': 1310,
                'isVerified': true,
              },
            ],
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'Marcus');
        await tester.tap(find.byIcon(Icons.search));
        await tester.pumpAndSettle();

        expect(find.text('Marcus Vance'), findsOneWidget);
        expect(find.byType(MythicFighterAvatar), findsOneWidget);

        await tester.tap(find.text('Marcus Vance'));
        await tester.pumpAndSettle();

        expect(find.text('ELIGIBILITY DOSSIER'), findsOneWidget);
        expect(find.text('VERIFIED'), findsOneWidget);
        expect(find.text('View Athlete Profile'), findsOneWidget);
      },
    );

    testWidgets(
      '5. EvidenceUploadScreen opens opaque Direct Evidence Protocol sheet with concise policy copy',
      (tester) async {
        await tester.pumpWidget(
          buildRefereeTestApp(initialLocation: '/referee/upload-evidence'),
        );
        await tester.pumpAndSettle();

        expect(find.text('Storage Policy & Protocol'), findsOneWidget);
        await tester.tap(find.text('Storage Policy & Protocol'));
        await tester.pumpAndSettle();

        expect(find.text('Direct Evidence Protocol'), findsOneWidget);
        expect(find.text('Supported: Scorepad & Document Proof'), findsOneWidget);
        expect(find.text('Restricted: Match Video Ingest'), findsOneWidget);
      },
    );

    testWidgets(
      '6. Standardizes Red vs Blue corners across Live Scorepad, Reset Dialog, and Quick Entry',
      (tester) async {
        final testMatch = {
          'id': 'match_blue_01',
          'athleteAId': 'ath_red',
          'athleteAName': 'Red Puller',
          'athleteBId': 'ath_blue',
          'athleteBName': 'Blue Puller',
          'arm': 'RIGHT',
        };

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: MatchSubmissionScreen(match: testMatch),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('CORNER RED'), findsOneWidget);
        expect(find.text('CORNER BLUE'), findsOneWidget);
        expect(find.text('CORNER WHITE'), findsNothing);
        expect(find.text('White Corner'), findsNothing);

        final resetBtn = find.widgetWithText(TextButton, 'Reset Score');
        await tester.ensureVisible(resetBtn);
        await tester.tap(resetBtn);
        await tester.pumpAndSettle();
        expect(find.textContaining('Red 0 — Blue 0'), findsOneWidget);
        await tester.tap(find.text('Cancel (Keep Score)'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Quick Entry'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Quick Entry'));
        await tester.pumpAndSettle();
        expect(find.text('Challenger (Red Corner)'), findsOneWidget);
        expect(find.text('Opponent (Blue Corner)'), findsOneWidget);
        expect(find.text('Opponent (White Corner)'), findsNothing);
      },
    );

    testWidgets(
      '7. Table pre-format screen displays Right Arm / Left Arm toggle and updates scorepad arm badge',
      (tester) async {
        final testMatch = {
          'id': 'match_arm_01',
          'athleteAId': 'ath_red',
          'athleteAName': 'Red Puller',
          'athleteBId': 'ath_blue',
          'athleteBName': 'Blue Puller',
          'arm': 'RIGHT',
        };

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: MatchSubmissionScreen(match: testMatch),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('PRE-BOUT FORMAT & ARM CONFIGURATION'), findsOneWidget);
        expect(find.text('Right Arm'), findsOneWidget);
        expect(find.text('Left Arm'), findsOneWidget);
        expect(find.text('RIGHT ARM'), findsOneWidget);

        await tester.tap(find.text('Left Arm'));
        await tester.pumpAndSettle();
        expect(find.text('LEFT ARM'), findsOneWidget);
      },
    );

    testWidgets(
      '8. Quick Entry eliminates inverted 2-3 option, converts Opponent wins + 3-1 to canonical 1-3 via confirmation sheet',
      (tester) async {
        final fakeRepo = _RecordingTournamentRepository();
        final testMatch = {
          'id': 'tourney_match_08',
          'tournamentId': 'tourney_08',
          'bracketId': 'bracket_08',
          'athleteAId': 'ath_red',
          'athleteAName': 'Red Puller',
          'athleteBId': 'ath_blue',
          'athleteBName': 'Blue Puller',
          'arm': 'RIGHT',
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
                (ref) => _TestAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    activeRole: 'REFEREE',
                    userProfile: {'id': 'ref_other', 'role': 'REFEREE'},
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: MatchSubmissionScreen(match: testMatch),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Quick Entry'));
        await tester.pumpAndSettle();

        // Inverted losing score presets are completely absent
        expect(find.text('2-3'), findsNothing);
        expect(find.text('1-3'), findsNothing);
        expect(find.text('0-3'), findsNothing);

        // Select Opponent (Blue Puller) as Winner and '3-1' winner score
        await tester.tap(find.text('Blue Puller').last);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('quick_entry_score_3-1')));
        await tester.pumpAndSettle();

        // Canonical preview converts Opponent wins 3-1 -> Red-Blue 1-3
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('quick_entry_canonical_preview')),
            matching: find.text('1-3'),
          ),
          findsOneWidget,
        );

        await tester.tap(find.text('Submit Official Result'));
        await tester.pumpAndSettle();

        expect(find.text('CONFIRM OFFICIAL RESULT'), findsOneWidget);
        expect(
          find.textContaining('Corner score 1-3'),
          findsOneWidget,
        );

        await tester.tap(find.text('Confirm & Submit Result'));
        await tester.pumpAndSettle();

        expect(fakeRepo.capturedMatchId, 'tourney_match_08');
        expect(fakeRepo.capturedWinnerId, 'ath_blue');
        expect(fakeRepo.capturedScoreLine, '1-3');
        expect(fakeRepo.capturedScorePerspective, 'CORNER_ORDERED');
        expect(fakeRepo.capturedWinMethod, 'SCORE_LINE');
      },
    );

    testWidgets(
      '9. QR Slot 2 disables Slot 1 fallback chip and rejects duplicate Slot 1 QR scan',
      (tester) async {
        final mockEvent = <String, dynamic>{
          'id': 'tourney_ops02_qr',
          'name': 'Pakistan Open',
          'organizationName': 'Punjab Armwrestling',
          'status': 'PUBLISHED',
          'isReleased': true,
          'tableCount': 1,
          'tables': [
            {
              'tableNumber': 1,
              'tableName': 'Table 1',
              'assignedRefereeIds': ['ref_1'],
              'assignedRefereeNames': ['Chief Ref Marcus'],
            },
          ],
          'appliedAthletes': [
            {
              'id': 'reg_1',
              'athleteId': 'ath_1',
              'userId': 'user_1',
              'athleteName': 'Ali Raza',
              'profileQrCode': 'ARMSPHERE-ATHLETE-QR:user_1',
            },
            {
              'id': 'reg_2',
              'athleteId': 'ath_2',
              'userId': 'user_2',
              'athleteName': 'Kamran Zaidi',
              'profileQrCode': 'ARMSPHERE-ATHLETE-QR:user_2',
            },
          ],
          'brackets': [
            {
              'id': 'bracket_1',
              'arm': 'RIGHT',
              'division': 'SENIOR',
              'weightClass': '95kg',
              'matches': [
                {
                  'id': 'bout_1',
                  'athleteAId': 'reg_1',
                  'athleteAName': 'Ali Raza',
                  'athleteBId': 'reg_2',
                  'athleteBName': 'Kamran Zaidi',
                  'status': 'PENDING',
                  'tableNumber': 1,
                  'assignedTable': 'Table 1',
                },
              ],
            },
          ],
        };

        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(buildRefereeTestApp(events: [mockEvent]));
        await tester.pumpAndSettle();

        // Enter assigned table console
        await tester.tap(find.text('Pakistan Open'));
        await tester.pumpAndSettle();

        expect(find.text('SCAN 1ST ATHLETE QR CODE'), findsOneWidget);
        await tester.tap(find.text('SCAN 1ST ATHLETE QR CODE'));
        await pumpScannerFrames(tester);

        // The quick-picker chips live inside the manual-entry accordion. If
        // the camera-permission probe has not resolved under flutter_test the
        // accordion stays collapsed — expand it before looking for chips.
        final slot1ManualInput =
            find.byKey(const ValueKey('armsphere_qr_manual_input'));
        if (slot1ManualInput.evaluate().isEmpty) {
          await tester.tap(
            find.text('Enter Profile QR or Athlete ID Manually'),
          );
          await pumpScannerFrames(tester);
        }

        // Pick Ali Raza in Slot 1
        final slot1Chip = find.widgetWithText(ActionChip, 'Ali Raza');
        await tester.ensureVisible(slot1Chip);
        await tester.tap(slot1Chip);
        await pumpScannerFrames(tester);

        // Open Slot 2 scanner
        expect(find.text('SCAN 2ND ATHLETE QR CODE'), findsOneWidget);
        await tester.tap(find.text('SCAN 2ND ATHLETE QR CODE'));
        await pumpScannerFrames(tester);

        // Camera permission plugins are absent under flutter_test, so expand
        // the manual-entry accordion if the scanner did not auto-expand it.
        final manualInput =
            find.byKey(const ValueKey('armsphere_qr_manual_input'));
        if (manualInput.evaluate().isEmpty) {
          await tester.tap(
            find.text('Enter Profile QR or Athlete ID Manually'),
          );
          await pumpScannerFrames(tester);
        }
        expect(manualInput, findsOneWidget);

        // Slot 1 athlete chip must be disabled & clearly labeled
        final lockedChipFinder =
            find.widgetWithText(ActionChip, 'Ali Raza (1st Slot)');
        expect(lockedChipFinder, findsOneWidget);
        final lockedChip = tester.widget<ActionChip>(lockedChipFinder);
        expect(lockedChip.onPressed, isNull);
        expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);

        // Entering Slot 1 QR payload manually in Slot 2 must be rejected
        await tester.enterText(
          manualInput,
          'ARMSPHERE-ATHLETE-QR:user_1',
        );
        await tester.tap(find.text('Verify Athlete QR'));
        await pumpScannerFrames(tester);

        expect(
          find.text('Slot 1 athlete cannot be scanned again for Slot 2.'),
          findsOneWidget,
        );
      },
    );
  });
}
