import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:mobile/core/api/dio_client.dart';
import 'package:mobile/core/api/repositories.dart';
import 'package:mobile/core/constants/armsphere_asset_resolver.dart';
import 'package:mobile/core/constants/asset_paths.dart';
import 'package:mobile/core/providers/admin_provider.dart';
import 'package:mobile/core/providers/dependency_providers.dart';
import 'package:mobile/core/providers/organization_session_provider.dart';
import 'package:mobile/core/providers/social_provider.dart';
import 'package:mobile/core/providers/state_providers.dart';
import 'package:mobile/core/providers/tournament_provider.dart';
import 'package:mobile/core/security/audit_chain_verifier.dart';
import 'package:mobile/core/storage/hive_storage.dart';
import 'package:mobile/core/storage/secure_storage.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/main_shell_screen.dart';
import 'package:mobile/core/widgets/mythic_backdrop_scaffold.dart';
import 'package:mobile/features/admin/screens/admin_command_screen.dart';
import 'package:mobile/features/admin/screens/admin_dossier_screen.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/organization/screens/organization_deck_screen.dart';
import 'package:mobile/features/organization/screens/organization_portal_entry_screen.dart';
import 'package:mobile/features/referee/screens/referee_screens.dart';
import 'package:mobile/features/tournament/screens/tournament_operator_dashboard_screen.dart';
import 'package:mobile/features/tournament/screens/tournament_weigh_in_screen.dart';

class _MockSecureStorage extends Mock implements SecureStorage {}

class _MockConnectivity extends Mock implements Connectivity {}

class _FakeAuthNotifier extends StateNotifier<AuthState>
    implements AuthNotifier {
  _FakeAuthNotifier(super.state);

  @override
  Future<void> refreshUserRoles() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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

class _FakeTournamentNotifier extends TournamentNotifier {
  final List<Map<String, dynamic>> _items;
  _FakeTournamentNotifier([this._items = const <Map<String, dynamic>>[]]);

  @override
  Future<List<Map<String, dynamic>>> build() async => _items;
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
        'id': 'org_paf_1',
        'name': 'Pakistan Armwrestling Federation',
        'province': 'Punjab',
        'city': 'Lahore',
        'status': 'APPROVED',
      },
    ];
  }
}

void main() {
  final fakeHive = _FakeHiveStorage();

  Widget buildThemedViewport({
    required ArmSphereVisualTheme visualTheme,
    required Size logicalSize,
    required List<Override> overrides,
    required Widget child,
  }) {
    return ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: AppTheme.themeFor(visualTheme),
        builder: (context, inner) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            size: logicalSize,
            padding: const EdgeInsets.only(top: 28.0, bottom: 16.0),
            textScaler: const TextScaler.linear(1.25),
            disableAnimations: true,
          ),
          child: inner!,
        ),
        home: child,
      ),
    );
  }

  group('OPS-01 — Asset Resolver & Dual-Theme Token Guarantees', () {
    test('resolves refereeTable, adminCommand, and organizationArena across both themes without deletions', () {
      expect(
        ArmSphereAssetResolver.resolve(
          ArmSphereVisualSlot.refereeTable,
          ArmSphereVisualTheme.classicArena,
        ),
        ArmSphereAssets.stageReferee9x16,
      );
      expect(
        ArmSphereAssetResolver.resolve(
          ArmSphereVisualSlot.adminCommand,
          ArmSphereVisualTheme.classicArena,
        ),
        ArmSphereAssets.stageAdminGovernance9x16,
      );
      expect(
        ArmSphereAssetResolver.resolve(
          ArmSphereVisualSlot.organizationArena,
          ArmSphereVisualTheme.classicArena,
        ),
        ArmSphereAssets.stageArena9x16,
      );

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
      expect(
        ArmSphereAssetResolver.resolve(
          ArmSphereVisualSlot.organizationArena,
          ArmSphereVisualTheme.forgedMythic,
        ),
        'assets/mythic/bg_arena_mythic_obsidian.webp',
      );

      final classicMap = ArmSphereAssetResolver.classicArenaPathMap;
      final mythicMap = ArmSphereAssetResolver.forgedMythicPathMap;
      for (final slot in ArmSphereVisualSlot.values) {
        expect(classicMap[slot], isNotNull);
        expect(classicMap[slot], isNotEmpty);
        expect(mythicMap[slot], isNotNull);
        expect(mythicMap[slot], isNotEmpty);
      }
    });

    test('enforces Champagne Gold and Championship Jade tokens across classicArena, forgedMythic, and lightArena', () {
      final classic = ArmSphereThemeTokens.classicArena();
      final mythic = ArmSphereThemeTokens.forgedMythic();
      final light = ArmSphereThemeTokens.lightArena();

      expect(classic.primaryAccent, const Color(0xFFD4AF5A));
      expect(mythic.primaryAccent, const Color(0xFFD4AF5A));
      expect(classic.semanticEmerald, const Color(0xFF7CD4AE));
      expect(mythic.semanticEmerald, const Color(0xFF7CD4AE));
      expect(light.isLight, isTrue);
      expect(light.semanticEmerald, const Color(0xFF046A4D));
      expect(
        AppTheme.meetsWcagAa(light.textPrimary, light.canvas),
        isTrue,
      );
    });
  });

  group('OPS-01 — Referee, Admin, Organization & Operator Dual-Theme Rendering', () {
    const viewports = <Size>[Size(360, 800), Size(412, 915)];
    const themes = <ArmSphereVisualTheme>[
      ArmSphereVisualTheme.classicArena,
      ArmSphereVisualTheme.forgedMythic,
    ];

    testWidgets('RefereeDashboardScreen renders cleanly across themes & compact viewports with zero BackdropFilter', (tester) async {
      for (final visualTheme in themes) {
        for (final viewport in viewports) {
          tester.view.physicalSize = Size(viewport.width * 2, viewport.height * 2);
          tester.view.devicePixelRatio = 2.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          await tester.pumpWidget(
            buildThemedViewport(
              visualTheme: visualTheme,
              logicalSize: viewport,
              overrides: [
                hiveStorageProvider.overrideWithValue(fakeHive),
                authProvider.overrideWith(
                  (ref) => _FakeAuthNotifier(
                    AuthState(
                      status: AuthStatus.authenticated,
                      activeRole: 'REFEREE',
                      verifiedRoles: const ['ATHLETE', 'REFEREE'],
                      userProfile: const {
                        'id': 'ref_1',
                        'displayName': 'Usman Tariq',
                        'role': 'REFEREE',
                      },
                    ),
                  ),
                ),
                tournamentProvider.overrideWith(() => _FakeTournamentNotifier()),
                refereeClubWarAssignmentsProvider.overrideWith(
                  (ref) async => const <String, dynamic>{
                    'invited': <dynamic>[],
                    'accepted': <dynamic>[],
                  },
                ),
              ],
              child: const MainShellScope(
                isRootTab: true,
                activeTabIndex: 0,
                child: RefereeDashboardScreen(),
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 60));

          expect(find.byType(MythicBackdropScaffold), findsOneWidget);
          expect(find.byType(BackdropFilter), findsNothing);
          expect(tester.takeException(), isNull);
        }
      }
    });

    testWidgets('AdminCommandScreen and AdminDossierScreen render cleanly across themes & compact viewports with zero BackdropFilter', (tester) async {
      final sharedAdminOverrides = <Override>[
        authProvider.overrideWith(
          (ref) => _FakeAuthNotifier(
            AuthState(
              status: AuthStatus.authenticated,
              activeRole: 'FEDERATION_ADMIN',
              verifiedRoles: const ['FEDERATION_ADMIN'],
              userProfile: const {
                'id': 'admin_1',
                'displayName': 'Federation Admin',
                'role': 'FEDERATION_ADMIN',
              },
            ),
          ),
        ),
        adminDashboardStatsProvider.overrideWith(
          (ref) async => const <String, dynamic>{
            'totalAthletes': 124,
            'pendingVerifications': 3,
            'pendingMatches': 1,
            'openDisputes': 0,
            'pendingRoleApps': 2,
          },
        ),
        adminRoleApplicationsProvider.overrideWith((ref) async => const []),
        adminAnalyticsOverviewProvider.overrideWith(
          (ref) async => const <String, dynamic>{
            'activeTournaments': 2,
            'verifiedAthletes': 98,
          },
        ),
        adminEloDistributionProvider.overrideWith((ref) async => const []),
        adminAthletesProvider(const AdminAthleteFilter())
            .overrideWith((ref) async => const []),
        adminFullAuditReportProvider.overrideWith(
          (ref) async => AuditChainVerificationReport.empty(),
        ),
        adminAuditVerificationProvider.overrideWith(
          (ref) async => const <String, dynamic>{'valid': true},
        ),
        adminAuditEventsProvider(const AdminAuditFilter())
            .overrideWith((ref) async => const []),
        adminMatchesProvider.overrideWith((ref) async => const []),
      ];

      for (final visualTheme in themes) {
        for (final viewport in viewports) {
          tester.view.physicalSize = Size(viewport.width * 2, viewport.height * 2);
          tester.view.devicePixelRatio = 2.0;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });

          await tester.pumpWidget(
            buildThemedViewport(
              visualTheme: visualTheme,
              logicalSize: viewport,
              overrides: sharedAdminOverrides,
              child: const MainShellScope(
                isRootTab: true,
                activeTabIndex: 0,
                child: AdminCommandScreen(),
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 60));
          expect(find.byType(MythicBackdropScaffold), findsOneWidget);
          expect(find.byType(BackdropFilter), findsNothing);
          expect(tester.takeException(), isNull);

          await tester.pumpWidget(
            buildThemedViewport(
              visualTheme: visualTheme,
              logicalSize: viewport,
              overrides: sharedAdminOverrides,
              child: const MainShellScope(
                isRootTab: true,
                activeTabIndex: 4,
                child: AdminDossierScreen(),
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 60));
          expect(find.byType(MythicBackdropScaffold), findsOneWidget);
          expect(find.byType(BackdropFilter), findsNothing);
          expect(tester.takeException(), isNull);
        }
      }
    });

    testWidgets('OrganizationPortalEntryScreen, OrganizationDeckScreen, and TournamentWeighInScreen render cleanly across themes with zero BackdropFilter', (tester) async {
      final fakeOrgRepo = _FakeOrganizationRepository();
      final orgOverrides = <Override>[
        hiveStorageProvider.overrideWithValue(fakeHive),
        organizationRepositoryProvider.overrideWithValue(fakeOrgRepo),
        organizationSessionProvider.overrideWith(
          (ref) => _FakeOrganizationSessionNotifier(
            const OrganizationSessionState(
              orgId: 'org_paf_1',
              orgName: 'Pakistan Armwrestling Federation',
              province: 'Punjab',
              city: 'Lahore',
              isOnboarded: true,
              isAuthenticated: true,
            ),
          ),
        ),
        authProvider.overrideWith(
          (ref) => _FakeAuthNotifier(
            AuthState(
              status: AuthStatus.authenticated,
              activeRole: 'TOURNAMENT_OPERATOR',
              userProfile: const {
                'id': 'org_op_1',
                'displayName': 'PAF Operator',
                'role': 'TOURNAMENT_OPERATOR',
              },
            ),
          ),
        ),
        tournamentProvider.overrideWith(
          () => _FakeTournamentNotifier(const <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'evt_1',
              'name': 'Punjab Open Championship',
              'organizationId': 'org_paf_1',
              'organizerId': 'org_paf_1',
              'city': 'Lahore',
              'province': 'Punjab',
              'status': 'REGISTRATION_OPEN',
              'isReleased': true,
            },
          ]),
        ),
        eventDetailProvider('evt_1').overrideWith(
          (ref) async => const <String, dynamic>{
            'id': 'evt_1',
            'name': 'Punjab Open Championship',
          },
        ),
        eventRegistrationsProvider('evt_1').overrideWith((ref) async => const []),
      ];

      for (final visualTheme in themes) {
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          buildThemedViewport(
            visualTheme: visualTheme,
            logicalSize: const Size(360, 800),
            overrides: orgOverrides,
            child: const OrganizationPortalEntryScreen(),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(find.byType(MythicBackdropScaffold), findsOneWidget);
        expect(find.byType(BackdropFilter), findsNothing);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          buildThemedViewport(
            visualTheme: visualTheme,
            logicalSize: const Size(360, 800),
            overrides: orgOverrides,
            child: const OrganizationDeckScreen(),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(find.byType(TournamentOperatorDashboardScreen), findsOneWidget);
        expect(find.byType(MythicBackdropScaffold), findsOneWidget);
        expect(find.byType(BackdropFilter), findsNothing);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          buildThemedViewport(
            visualTheme: visualTheme,
            logicalSize: const Size(360, 800),
            overrides: orgOverrides,
            child: const TournamentWeighInScreen(tournamentId: 'evt_1'),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));
        expect(find.byType(MythicBackdropScaffold), findsOneWidget);
        expect(find.byType(BackdropFilter), findsNothing);
        expect(tester.takeException(), isNull);
      }
    });
  });
}
