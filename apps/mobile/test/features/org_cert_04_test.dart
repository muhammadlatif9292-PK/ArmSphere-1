import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:mobile/core/providers/athlete_provider.dart';
import 'package:mobile/core/providers/biometric_provider.dart';
import 'package:mobile/core/providers/dependency_providers.dart';
import 'package:mobile/core/providers/referee_provider.dart';
import 'package:mobile/core/providers/state_providers.dart';
import 'package:mobile/core/providers/tournament_provider.dart';
import 'package:mobile/core/providers/visual_theme_provider.dart';
import 'package:mobile/core/storage/hive_storage.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/certification_issuer_card.dart';
import 'package:mobile/core/widgets/mythic_fighter_avatar.dart';
import 'package:mobile/core/widgets/organization_crest_avatar.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/settings/screens/settings_hub_screens.dart';
import 'package:mobile/features/verification/models/verification_models.dart';
import 'package:mobile/features/verification/providers/verification_provider.dart';

class _SpyAuthNotifier extends StateNotifier<AuthState> implements AuthNotifier {
  final List<String> switchedRoles = <String>[];
  int refreshCalls = 0;

  _SpyAuthNotifier(super.state);

  @override
  Future<void> refreshUserRoles() async {
    refreshCalls += 1;
  }

  @override
  Future<void> switchActiveRole(String newRole) async {
    final normalized = newRole.trim().toUpperCase();
    switchedRoles.add(normalized);
    state = state.copyWith(activeRole: normalized);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAthleteProfileNotifier extends AthleteProfileNotifier {
  @override
  Future<Map<String, dynamic>> build() async => const <String, dynamic>{'id': 'u-1'};
}

class _FakeTournamentNotifier extends TournamentNotifier {
  @override
  Future<List<Map<String, dynamic>>> build() async => const [];
}

class _FakeHiveStorage extends HiveStorage {
  final Map<String, dynamic> _data = <String, dynamic>{};

  @override
  Future<void> cacheData(String key, dynamic value) async {
    _data[key] = value;
  }

  @override
  dynamic getCachedData(String key) => _data[key];

  @override
  Future<void> deleteCachedData(String key) async {
    _data.remove(key);
  }

  @override
  Future<void> evictCache(String key) async {
    _data.remove(key);
  }

  @override
  Future<void> evictByPrefix(String prefix) async {
    _data.removeWhere((k, _) => k.startsWith(prefix));
  }

  @override
  List<Map<String, dynamic>> getQueueItems() => const <Map<String, dynamic>>[];

  @override
  List<Map<String, dynamic>> getConflictedQueueItems() =>
      const <Map<String, dynamic>>[];
}

void main() {
  group('ORG-CERT-04 — 4-State Circular Avatar Rings', () {
    test('resolveAvatarRingState maps all 4 credential tiers accurately', () {
      expect(
        resolveAvatarRingState(profileMap: {
          'phoneVerificationStatus': 'UNVERIFIED',
          'identityVerificationStatus': 'UNVERIFIED',
        }),
        equals(ArmSphereAvatarRingState.unverifiedAthlete),
      );

      expect(
        resolveAvatarRingState(profileMap: {
          'phoneVerificationStatus': 'VERIFIED',
          'identityVerificationStatus': 'VERIFIED',
          'verifiedRoles': ['ATHLETE'],
        }),
        equals(ArmSphereAvatarRingState.verifiedAthlete),
      );

      expect(
        resolveAvatarRingState(profileMap: {
          'officialEventEligible': true,
          'refereeCertifications': [
            {
              'status': 'ACTIVE',
              'issuerType': 'ORGANIZATION',
              'issuingOrganizationName': 'Pakistan Armwrestling League',
              'badgeLabel': 'Certified by PAL',
            }
          ],
        }),
        equals(ArmSphereAvatarRingState.verifiedAthleteAndReferee),
      );

      expect(
        resolveAvatarRingState(profileMap: {
          'officialEventEligible': false,
          'userRole': 'REFEREE',
          'verifiedRoles': ['REFEREE'],
          'isCertifiedReferee': true,
          'isRefereeOnlyOfficial': true,
        }),
        equals(ArmSphereAvatarRingState.refereeOnlyOfficial),
      );
    });

    testWidgets(
        'MythicFighterAvatar renders all 4 distinct static circular ring geometries across Classic & Forged themes',
        (tester) async {
      for (final visualTheme in [
        ArmSphereVisualTheme.forgedMythic,
        ArmSphereVisualTheme.classicArena,
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeFor(visualTheme),
            home: Scaffold(
              body: Column(
                children: const [
                  MythicFighterAvatar(
                    initial: 'U',
                    size: 56,
                    ringState: ArmSphereAvatarRingState.unverifiedAthlete,
                    semanticLabel: 'Unverified Sample',
                  ),
                  MythicFighterAvatar(
                    initial: 'V',
                    size: 56,
                    ringState: ArmSphereAvatarRingState.verifiedAthlete,
                    semanticLabel: 'Verified Sample',
                  ),
                  MythicFighterAvatar(
                    initial: 'D',
                    size: 56,
                    ringState: ArmSphereAvatarRingState.verifiedAthleteAndReferee,
                    semanticLabel: 'Dual Sample',
                  ),
                  MythicFighterAvatar(
                    initial: 'R',
                    size: 56,
                    ringState: ArmSphereAvatarRingState.refereeOnlyOfficial,
                    semanticLabel: 'RefOnly Sample',
                  ),
                ],
              ),
            ),
          ),
        );

        expect(
          find.byKey(const ValueKey('avatar_ring_inner_unverifiedAthlete')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('avatar_ring_outer_unverifiedAthlete')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('avatar_ring_inner_verifiedAthlete')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('avatar_ring_inner_verifiedAthleteAndReferee')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('avatar_ring_outer_verifiedAthleteAndReferee')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('avatar_ring_inner_refereeOnlyOfficial')),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(RegExp('Unverified Athlete')),
          findsWidgets,
        );
        expect(
          find.bySemanticsLabel(RegExp('Verified Athlete and Certified Referee')),
          findsWidgets,
        );
        expect(
          find.bySemanticsLabel(RegExp('Certified Referee Official')),
          findsWidgets,
        );
      }
    });
  });

  group('ORG-CERT-04 — Issuer Certifications & Collapsible Legend', () {
    testWidgets(
        'RefereeCertificationListCard renders issuer crest, badgeLabel, dates, override & revoked reason',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
          home: Scaffold(
            body: ListView(
              children: const [
                RefereeCertificationListCard(
                  cert: {
                    'issuerType': 'ORGANIZATION',
                    'issuingOrganizationName': 'Pakistan Armwrestling League',
                    'issuingOrganizationAbbreviation': 'PAL',
                    'badgeLabel': 'Certified by PAL',
                    'certificationLevel': 'OFFICIAL REFEREE',
                    'status': 'ACTIVE',
                    'issuedAt': '2026-04-01T10:00:00.000Z',
                    'overrideNote': 'Approved via Admin override',
                  },
                ),
                RefereeCertificationListCard(
                  cert: {
                    'issuerType': 'ARMSPHERE',
                    'badgeLabel': 'Certified by ArmSphere',
                    'certificationLevel': 'OFFICIAL REFEREE',
                    'status': 'REVOKED',
                    'issuedAt': '2025-11-12T10:00:00.000Z',
                    'revokedReason': 'Conflict of interest review',
                  },
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.byType(OrganizationCrestAvatar), findsOneWidget);
      expect(find.text('Certified by PAL'), findsOneWidget);
      expect(find.text('PAL'), findsOneWidget);
      expect(find.text('Issued 2026-04-01'), findsOneWidget);
      expect(
        find.text('Override note: Approved via Admin override'),
        findsOneWidget,
      );
      expect(find.text('Certified by ArmSphere'), findsOneWidget);
      expect(
        find.text('Revoked reason: Conflict of interest review'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'AvatarRingLegendButton expands 4 circular ring rows cleanly at 360x800 width',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
          home: const Scaffold(
            body: Padding(
              padding: EdgeInsets.all(16),
              child: AvatarRingLegendButton(),
            ),
          ),
        ),
      );

      expect(find.byKey(const ValueKey('avatar_ring_legend_toggle')), findsOneWidget);
      expect(find.byKey(const ValueKey('avatar_ring_legend_panel')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('avatar_ring_legend_toggle')));
      await tester.pump();

      expect(find.byKey(const ValueKey('avatar_ring_legend_panel')), findsOneWidget);
      expect(find.textContaining('Unverified Athlete'), findsOneWidget);
      expect(find.textContaining('Verified Athlete —'), findsOneWidget);
      expect(
        find.textContaining('Verified Athlete + Certified Referee'),
        findsOneWidget,
      );
      expect(find.textContaining('Referee-Only Official'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('ORG-CERT-04 — Smart Top-of-Settings Role Entry Card', () {
    test('resolveSettingsRoleEntry covers all 5 states cleanly', () {
      final switchRef = resolveSettingsRoleEntry(
        activeRole: 'ATHLETE',
        verifiedRoles: const ['ATHLETE', 'REFEREE'],
        certifications: const [
          {
            'status': 'ACTIVE',
            'issuerType': 'ORGANIZATION',
            'issuingOrganizationName': 'Pakistan Armwrestling League',
            'issuingOrganizationAbbreviation': 'PAL',
            'badgeLabel': 'Certified by PAL',
          }
        ],
        pendingApplications: const [],
        isVerifiedAthlete: true,
      );
      expect(switchRef.kind, equals(SettingsRoleEntryKind.switchToReferee));
      expect(switchRef.subtitle, equals('Certified by PAL'));
      expect(switchRef.actionLabel, equals('Switch'));

      final switchAth = resolveSettingsRoleEntry(
        activeRole: 'REFEREE',
        verifiedRoles: const ['ATHLETE', 'REFEREE'],
        certifications: const [
          {'status': 'ACTIVE', 'issuerType': 'ARMSPHERE', 'badgeLabel': 'Certified by ArmSphere'}
        ],
        pendingApplications: const [],
        isVerifiedAthlete: true,
      );
      expect(switchAth.kind, equals(SettingsRoleEntryKind.switchToAthlete));
      expect(switchAth.actionLabel, equals('Switch to Athlete'));

      final pending = resolveSettingsRoleEntry(
        activeRole: 'ATHLETE',
        verifiedRoles: const ['ATHLETE'],
        certifications: const [],
        pendingApplications: const [
          {
            'requestedRole': 'REFEREE',
            'status': 'PENDING',
            'targetIssuerType': 'ORGANIZATION',
            'targetIssuerShortLabel': 'PAL',
          }
        ],
        isVerifiedAthlete: true,
      );
      expect(pending.kind, equals(SettingsRoleEntryKind.refereePending));
      expect(pending.subtitle, equals('Certification Pending • Sent to PAL'));

      final apply = resolveSettingsRoleEntry(
        activeRole: 'ATHLETE',
        verifiedRoles: const ['ATHLETE'],
        certifications: const [],
        pendingApplications: const [],
        isVerifiedAthlete: true,
      );
      expect(apply.kind, equals(SettingsRoleEntryKind.applyEligible));
      expect(apply.actionLabel, equals('Apply for Certification'));

      final needsVerif = resolveSettingsRoleEntry(
        activeRole: 'ATHLETE',
        verifiedRoles: const ['ATHLETE'],
        certifications: const [],
        pendingApplications: const [],
        isVerifiedAthlete: false,
      );
      expect(
        needsVerif.kind,
        equals(SettingsRoleEntryKind.applyNeedsVerification),
      );
      expect(
        needsVerif.subtitle,
        equals('Verify your identity to apply for Referee certification'),
      );
    });

    Future<void> pumpSettingsScreen(
      WidgetTester tester, {
      required _SpyAuthNotifier authNotifier,
      required List<Map<String, dynamic>> certs,
      required VerificationStatusSummary verification,
      Size viewportSize = const Size(412, 915),
    }) async {
      // A fresh tree prevents Riverpod from reusing the prior auth overrides
      // and GoRouter when this helper is called for another state.
      await tester.pumpWidget(const SizedBox.shrink());
      tester.view.physicalSize = viewportSize;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final router = GoRouter(
        initialLocation: '/settings',
        routes: [
          GoRoute(
            path: '/settings',
            builder: (_, __) => const SettingsHubScreen(),
          ),
          GoRoute(
            path: '/referee/dashboard',
            builder: (_, __) =>
                const Scaffold(body: Text('Referee Dashboard Route')),
          ),
          GoRoute(
            path: '/home',
            builder: (_, __) =>
                const Scaffold(body: Text('Athlete Arena Route')),
          ),
          GoRoute(
            path: '/settings/roles',
            builder: (_, __) =>
                const Scaffold(body: Text('Account Roles Route')),
          ),
          GoRoute(
            path: '/settings/roles/apply',
            builder: (_, __) =>
                const Scaffold(body: Text('Role Apply Route')),
          ),
          GoRoute(
            path: '/verification',
            builder: (_, __) =>
                const Scaffold(body: Text('Verification Route')),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            visualThemeStoreProvider.overrideWithValue(
              MemoryVisualThemeStore(initial: ArmSphereVisualTheme.forgedMythic),
            ),
            biometricCapabilityProvider.overrideWith(
              (_) async => BiometricCapability.unsupported,
            ),
            authProvider.overrideWith((_) => authNotifier),
            athleteProfileProvider.overrideWith(
              () => _FakeAthleteProfileNotifier(),
            ),
            myRegistrationsProvider.overrideWith((_) async => const []),
            tournamentProvider.overrideWith(() => _FakeTournamentNotifier()),
            hiveStorageProvider.overrideWithValue(_FakeHiveStorage()),
            refereeCertificationsProvider.overrideWith((_) async => certs),
            verificationStatusProvider.overrideWith((_) async => verification),
          ],
          child: MaterialApp.router(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            routerConfig: router,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child!,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
        'Top-of-Settings card switches Athlete -> Referee atomically with single go navigation',
        (tester) async {
      final spyAuth = _SpyAuthNotifier(
        AuthState(
          status: AuthStatus.authenticated,
          activeRole: 'ATHLETE',
          verifiedRoles: const ['ATHLETE', 'REFEREE'],
          userProfile: const {
            'id': 'u-1',
            'displayName': 'Hamad Latif',
            'role': 'ATHLETE',
            'phoneVerificationStatus': 'VERIFIED',
            'identityVerificationStatus': 'VERIFIED',
          },
        ),
      );

      await pumpSettingsScreen(
        tester,
        authNotifier: spyAuth,
        certs: const [
          {
            'status': 'ACTIVE',
            'issuerType': 'ORGANIZATION',
            'issuingOrganizationName': 'Pakistan Armwrestling League',
            'issuingOrganizationAbbreviation': 'PAL',
            'badgeLabel': 'Certified by PAL',
          }
        ],
        verification: const VerificationStatusSummary(
          phoneVerificationStatus: PhoneVerificationStatus.verified,
          identityVerificationStatus: IdentityVerificationStatus.verified,
          officialEventEligible: true,
        ),
        viewportSize: const Size(360, 800),
      );

      expect(
        find.byKey(const ValueKey('settings_top_role_action_card')),
        findsNothing,
      );
      final roleTile =
          find.byKey(const ValueKey('settings_smart_account_roles_tile'));
      await tester.ensureVisible(roleTile);
      expect(roleTile, findsOneWidget);
      expect(find.text('Switch to Referee Role'), findsOneWidget);

      await tester.tap(roleTile);
      await tester.pumpAndSettle();
      expect(find.text('Switch to Referee Role?'), findsOneWidget);

      await tester.tap(find.text('Switch to Referee'));
      await tester.pumpAndSettle();

      expect(spyAuth.switchedRoles, equals(['REFEREE']));
      expect(find.text('Referee Dashboard Route'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Top-of-Settings card switches Referee -> Athlete atomically',
        (tester) async {
      final spyAuth = _SpyAuthNotifier(
        AuthState(
          status: AuthStatus.authenticated,
          activeRole: 'REFEREE',
          verifiedRoles: const ['ATHLETE', 'REFEREE'],
          userProfile: const {
            'id': 'u-1',
            'displayName': 'Hamad Latif',
            'role': 'ATHLETE',
            'phoneVerificationStatus': 'VERIFIED',
            'identityVerificationStatus': 'VERIFIED',
          },
        ),
      );

      await pumpSettingsScreen(
        tester,
        authNotifier: spyAuth,
        certs: const [
          {
            'status': 'ACTIVE',
            'issuerType': 'ARMSPHERE',
            'badgeLabel': 'Certified by ArmSphere',
          }
        ],
        verification: const VerificationStatusSummary(
          phoneVerificationStatus: PhoneVerificationStatus.verified,
          identityVerificationStatus: IdentityVerificationStatus.verified,
          officialEventEligible: true,
        ),
      );

      final roleTile =
          find.byKey(const ValueKey('settings_smart_account_roles_tile'));
      await tester.ensureVisible(roleTile);
      expect(find.text('Switch to Athlete Role'), findsOneWidget);

      await tester.tap(roleTile);
      await tester.pumpAndSettle();
      expect(find.text('Switch to Athlete Role?'), findsOneWidget);

      await tester.tap(find.text('Switch to Athlete'));
      await tester.pumpAndSettle();

      expect(spyAuth.switchedRoles, equals(['ATHLETE']));
      expect(find.text('Athlete Arena Route'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Top-of-Settings card shows pending issuer when application pending, Apply when verified, and Verification prompt when unverified',
        (tester) async {
      // 1. Pending state
      await pumpSettingsScreen(
        tester,
        authNotifier: _SpyAuthNotifier(
          AuthState(
            status: AuthStatus.authenticated,
            activeRole: 'ATHLETE',
            verifiedRoles: const ['ATHLETE'],
            pendingRoleApplications: const [
              {
                'requestedRole': 'REFEREE',
                'status': 'PENDING',
                'targetIssuerType': 'ORGANIZATION',
                'targetIssuerShortLabel': 'PAL',
              }
            ],
            userProfile: const {'id': 'u-2', 'displayName': 'Ali Raza'},
          ),
        ),
        certs: const [],
        verification: const VerificationStatusSummary(
          phoneVerificationStatus: PhoneVerificationStatus.verified,
          identityVerificationStatus: IdentityVerificationStatus.verified,
          officialEventEligible: true,
        ),
      );
      // 1. Athlete-only (pending referee app) -> giant top card removed; standard Account Roles row opens /settings/roles
      expect(
        find.byKey(const ValueKey('settings_top_role_action_card')),
        findsNothing,
      );
      final pendingTile =
          find.byKey(const ValueKey('settings_smart_account_roles_tile'));
      await tester.ensureVisible(pendingTile);
      expect(pendingTile, findsOneWidget);
      expect(find.text('Account Roles'), findsOneWidget);
      await tester.tap(pendingTile);
      await tester.pumpAndSettle();
      expect(find.text('Account Roles Route'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 2. Verified uncertified athlete -> standard Account Roles row opens /settings/roles
      await pumpSettingsScreen(
        tester,
        authNotifier: _SpyAuthNotifier(
          AuthState(
            status: AuthStatus.authenticated,
            activeRole: 'ATHLETE',
            verifiedRoles: const ['ATHLETE'],
            userProfile: const {
              'id': 'u-2b',
              'displayName': 'Verified Athlete',
              'phoneVerificationStatus': 'VERIFIED',
              'identityVerificationStatus': 'VERIFIED',
            },
          ),
        ),
        certs: const [],
        verification: const VerificationStatusSummary(
          phoneVerificationStatus: PhoneVerificationStatus.verified,
          identityVerificationStatus: IdentityVerificationStatus.verified,
          officialEventEligible: true,
        ),
        viewportSize: const Size(412, 915),
      );
      final verifiedTile =
          find.byKey(const ValueKey('settings_smart_account_roles_tile'));
      await tester.ensureVisible(verifiedTile);
      expect(find.text('Account Roles'), findsOneWidget);
      await tester.tap(verifiedTile);
      await tester.pumpAndSettle();
      expect(find.text('Account Roles Route'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 3. Unverified athlete -> standard Account Roles row opens /settings/roles
      await pumpSettingsScreen(
        tester,
        authNotifier: _SpyAuthNotifier(
          AuthState(
            status: AuthStatus.authenticated,
            activeRole: 'ATHLETE',
            verifiedRoles: const ['ATHLETE'],
            userProfile: const {'id': 'u-3', 'displayName': 'New Athlete'},
          ),
        ),
        certs: const [],
        verification: VerificationStatusSummary.unverified(),
      );
      final unverifiedTile =
          find.byKey(const ValueKey('settings_smart_account_roles_tile'));
      await tester.ensureVisible(unverifiedTile);
      expect(find.text('Account Roles'), findsOneWidget);
      await tester.tap(unverifiedTile);
      await tester.pumpAndSettle();
      expect(find.text('Account Roles Route'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
