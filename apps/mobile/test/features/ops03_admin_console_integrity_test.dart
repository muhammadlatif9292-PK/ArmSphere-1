// test/features/ops03_admin_console_integrity_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/providers/admin_provider.dart';
import 'package:mobile/core/providers/tournament_provider.dart';
import 'package:mobile/core/security/audit_chain_verifier.dart';
import 'package:mobile/core/widgets/main_shell_screen.dart';
import 'package:mobile/features/admin/screens/admin_arena_ops_screen.dart';
import 'package:mobile/features/admin/screens/admin_command_screen.dart';
import 'package:mobile/features/admin/screens/admin_dossier_screen.dart';
import 'package:mobile/features/admin/screens/admin_roster_screen.dart';
import 'package:mobile/features/admin/utils/admin_console_helpers.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/organization/screens/create_organization_screen.dart';

class _TestAuthNotifier extends StateNotifier<AuthState>
    implements AuthNotifier {
  _TestAuthNotifier(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestTournamentNotifier extends TournamentNotifier {
  @override
  Future<List<Map<String, dynamic>>> build() async => const [];
}

void main() {
  group('OPS-03 Pure Admin Console Helpers', () {
    test('normalizes and extracts referee tiers including multi-cert and uncertified', () {
      final multiCertRef = <String, dynamic>{
        'id': 'ref_1',
        'fullName': 'Muhammad Hamad Latif',
        'licenseClass': 'NATIONAL',
        'region': 'Punjab',
        'certifications': [
          {
            'id': 'c1',
            'certificationLevel': 'NATIONAL',
            'issuingOrganizationName': 'Pakistan Armwrestling League',
            'status': 'ACTIVE',
          },
          {
            'id': 'c2',
            'certificationLevel': 'Regional Official',
            'issuingOrganizationName': 'Lahore Armwrestling Association',
            'status': 'ACTIVE',
          },
        ],
      };
      final provincialRef = <String, dynamic>{
        'id': 'ref_2',
        'fullName': 'Usman Tariq',
        'licenseClass': 'Class II (Provincial)',
        'region': 'Sindh',
      };
      final uncertifiedRef = <String, dynamic>{
        'id': 'ref_3',
        'fullName': 'Hamad Latif',
        'licenseClass': null,
        'certifications': const [],
        'region': null,
      };

      expect(extractRefereeCertificationTiers(multiCertRef), {'NATIONAL', 'REGIONAL'});
      expect(resolveRefereePrimaryTier(multiCertRef), 'NATIONAL');
      expect(resolveRefereeCoverage(multiCertRef), 'Punjab');
      expect(resolveRefereeIssuingOrg(multiCertRef), 'Pakistan Armwrestling League');

      expect(extractRefereeCertificationTiers(provincialRef), {'PROVINCIAL'});
      expect(resolveRefereePrimaryTier(provincialRef), 'PROVINCIAL');

      expect(extractRefereeCertificationTiers(uncertifiedRef), {'NONE'});
      expect(resolveRefereePrimaryTier(uncertifiedRef), 'NONE');
      expect(resolveRefereeCoverage(uncertifiedRef), 'Unassigned');
      expect(formatRefereeFilterLabel('NONE'), 'NONE / UNCERTIFIED');
    });

    test('classifies WO-02 Athlete Tier 1+2 vs Tier 2 Approved truthfully', () {
      final fullVerified = classifyAthleteVerification({
        'verificationStatus': 'VERIFIED',
        'phoneVerified': true,
      });
      expect(fullVerified.isFullyVerified, isTrue);
      expect(fullVerified.badgeLabel, 'FULL VERIFIED (T1+2)');

      final tier2Only = classifyAthleteVerification({
        'verificationStatus': 'VERIFIED',
        'phoneVerified': false,
      });
      expect(tier2Only.isFullyVerified, isFalse);
      expect(tier2Only.isTier2Only, isTrue);
      expect(tier2Only.badgeLabel, 'TIER 2 APPROVED');
    });

    test('formats singular/plural Event labels and resolves canonical Bout KPI count', () {
      expect(formatEventCountLabel(0), '0 Events');
      expect(formatEventCountLabel(1), '1 Event');
      expect(formatEventCountLabel(3), '3 Events');

      expect(
        resolveCanonicalSanctionedBoutsCount(
          matchesList: const [{'id': 'm1'}, {'id': 'm2'}],
          fallbackStatsTotal: 9,
        ),
        2,
      );
      expect(
        resolveCanonicalSanctionedBoutsCount(
          matchesList: null,
          fallbackStatsTotal: 4,
        ),
        4,
      );
    });

    test('filters athletes by name or email for Direct Federation Role Grant and formats audit actor', () {
      final athletes = [
        {
          'id': 'prof_1',
          'userId': 'usr_alpha',
          'displayName': 'Bilal Khan',
          'email': 'bilal@armsphere.pk',
          'province': 'Punjab',
        },
        {
          'id': 'prof_2',
          'userId': 'usr_beta',
          'displayName': 'Zainab Raza',
          'email': 'zainab@armsphere.pk',
          'province': 'Sindh',
        },
      ];

      final byEmail = filterAthletesForRoleGrant(athletes, 'zainab@');
      expect(byEmail.length, 1);
      expect(byEmail.first['userId'], 'usr_beta');

      expect(
        formatAuditActorLabel({
          'actorId': '11111111-2222-3333-4444-555555555555',
          'actorName': 'Commissioner Tariq',
        }),
        'Commissioner Tariq (11111111…)',
      );
      expect(
        formatAuditActorLabel({
          'actorId': '11111111-2222-3333-4444-555555555555',
        }),
        'ID 11111111…',
      );
    });
  });

  group('OPS-03 Admin Console Screens & Create Organization Integrity', () {
    testWidgets(
      'AdminRosterScreen shows Roster title, truthful Referee tiers/filters, and Athlete Tier 1+2 vs Tier 2 differentiation',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(
                (ref) => _TestAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    activeRole: 'SYSTEM_ADMIN',
                    verifiedRoles: const ['SYSTEM_ADMIN'],
                    userProfile: const {
                      'id': 'admin_1',
                      'displayName': 'Admin Root',
                      'role': 'SYSTEM_ADMIN',
                    },
                  ),
                ),
              ),
              adminRosterSegmentProvider.overrideWith((ref) => 1),
              adminAthletesProvider(const AdminAthleteFilter()).overrideWith(
                (ref) async => const [
                  {
                    'id': 'ath_1',
                    'userId': 'u1',
                    'displayName': 'Full Tier Athlete',
                    'province': 'Punjab',
                    'weightClass': '95kg',
                    'rightArmElo': 1520,
                    'leftArmElo': 1480,
                    'verificationStatus': 'VERIFIED',
                    'phoneVerified': true,
                    'isFullyVerified': true,
                  },
                  {
                    'id': 'ath_2',
                    'userId': 'u2',
                    'displayName': 'Tier2 Only Athlete',
                    'province': 'Sindh',
                    'weightClass': '85kg',
                    'rightArmElo': 1340,
                    'leftArmElo': 1300,
                    'verificationStatus': 'VERIFIED',
                    'phoneVerified': false,
                    'isFullyVerified': false,
                  },
                ],
              ),
              adminRefereesProvider.overrideWith(
                (ref) async => const [
                  {
                    'id': 'ref_nat',
                    'fullName': 'Muhammad Hamad Latif',
                    'licenseClass': 'NATIONAL',
                    'issuingOrganizationName': 'PASF',
                    'region': 'Punjab',
                    'certifications': [
                      {
                        'id': 'c1',
                        'certificationLevel': 'NATIONAL',
                        'issuingOrganizationName': 'PASF',
                        'status': 'ACTIVE',
                      },
                      {
                        'id': 'c2',
                        'certificationLevel': 'REGIONAL',
                        'issuingOrganizationName': 'Lahore League',
                        'status': 'ACTIVE',
                      },
                    ],
                  },
                  {
                    'id': 'ref_prov',
                    'fullName': 'Imran Provincial',
                    'licenseClass': 'Class II (Provincial)',
                    'issuingOrganizationName': 'Sindh Federation',
                    'region': 'Sindh',
                  },
                  {
                    'id': 'ref_none',
                    'fullName': 'Hamad Uncertified',
                    'licenseClass': null,
                    'certifications': [],
                    'region': null,
                  },
                ],
              ),
              adminNominationsProvider.overrideWith((ref) async => const []),
            ],
            child: const MaterialApp(home: AdminRosterScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Roster'), findsOneWidget);
        expect(find.text('Roster & Reviews'), findsNothing);

        // Truthful tier badges on Referees cards
        expect(find.text('NATIONAL'), findsAtLeastNWidgets(1));
        expect(find.text('PROVINCIAL'), findsAtLeastNWidgets(1));
        expect(find.text('UNCERTIFIED'), findsOneWidget);

        // Filter by PROVINCIAL -> shows Imran Provincial only
        await tester.tap(find.text('PROVINCIAL').first);
        await tester.pumpAndSettle();
        expect(find.text('Imran Provincial'), findsOneWidget);
        expect(find.text('Muhammad Hamad Latif'), findsNothing);
        expect(find.text('Hamad Uncertified'), findsNothing);

        // Filter by NONE / UNCERTIFIED -> shows Hamad Uncertified only
        await tester.tap(find.text('NONE / UNCERTIFIED'));
        await tester.pumpAndSettle();
        expect(find.text('Hamad Uncertified'), findsOneWidget);
        expect(find.text('Imran Provincial'), findsNothing);

        // Switch to Athletes segment -> verifies Tier 1+2 vs Tier 2 differentiation
        await tester.tap(find.text('Athletes'));
        await tester.pumpAndSettle();
        expect(find.text('FULL VERIFIED (T1+2)'), findsOneWidget);
        expect(find.text('TIER 2 APPROVED'), findsOneWidget);
      },
    );

    testWidgets(
      'AdminCommandScreen syncs Sanctioned Bouts KPI with Arena Ops Match Oversight, fixes 1 Event grammar, and provides athlete Name/Email search in Grant Role',
      (tester) async {
        final canonicalMatches = [
          {
            'id': 'm_sync_1',
            'athleteAId': 'a1',
            'athleteAName': 'Arsalan Kazmi',
            'athleteBId': 'a2',
            'athleteBName': 'Faisal Malik',
            'scoreA': 3,
            'scoreB': 0,
            'winnerId': 'a1',
            'arm': 'RIGHT',
            'weightClass': '95kg',
            'status': 'COMPLETED',
          },
          {
            'id': 'm_sync_2',
            'athleteAId': 'a3',
            'athleteAName': 'Sarmad Iqbal',
            'athleteBId': 'a4',
            'athleteBName': 'Umer Farooq',
            'scoreA': 3,
            'scoreB': 2,
            'winnerId': 'a3',
            'arm': 'LEFT',
            'weightClass': '85kg',
            'status': 'COMPLETED',
          },
        ];

        final overrides = [
          authProvider.overrideWith(
            (ref) => _TestAuthNotifier(
              AuthState(
                status: AuthStatus.authenticated,
                activeRole: 'SYSTEM_ADMIN',
                verifiedRoles: const ['SYSTEM_ADMIN'],
                userProfile: const {
                  'id': 'admin_1',
                  'displayName': 'Admin Root',
                  'role': 'SYSTEM_ADMIN',
                },
              ),
            ),
          ),
          adminDashboardStatsProvider.overrideWith(
            (ref) async => const {
              'pendingVerifications': 0,
              'openDisputes': 1,
              'totalAthletes': 1,
              'totalMatches': 99,
            },
          ),
          adminMatchesProvider.overrideWith((ref) async => canonicalMatches),
          adminRoleApplicationsProvider.overrideWith((ref) async => const []),
          adminAnalyticsOverviewProvider.overrideWith(
            (ref) async => const {
              'activeTournaments': 1,
              'averageElo': 1425,
            },
          ),
          adminEloDistributionProvider.overrideWith((ref) async => const []),
          adminAthletesProvider(const AdminAthleteFilter()).overrideWith(
            (ref) async => const [
              {
                'id': 'prof_bilal',
                'userId': 'usr_bilal_991',
                'displayName': 'Bilal Armfighter',
                'email': 'bilal.arm@armsphere.pk',
                'province': 'Punjab',
                'weightClass': '90kg',
                'rightArmElo': 1425,
                'leftArmElo': 1410,
                'verificationStatus': 'VERIFIED',
              },
            ],
          ),
          adminChampionshipTitlesProvider.overrideWith((ref) async => const []),
          adminPendingChallengesProvider.overrideWith((ref) async => const []),
          tournamentProvider.overrideWith(() => _TestTournamentNotifier()),
        ];

        await tester.pumpWidget(
          ProviderScope(
            overrides: overrides,
            child: const MaterialApp(home: AdminCommandScreen()),
          ),
        );
        await tester.pumpAndSettle();

        // Sanctioned Bouts KPI uses canonical 2 matches, NOT stale 99
        final boutsCard = find.byKey(const ValueKey('admin_kpi_matches_ops'));
        expect(boutsCard, findsOneWidget);
        expect(
          find.descendant(of: boutsCard, matching: find.text('2')),
          findsOneWidget,
        );
        expect(find.text('99'), findsNothing);

        // Grammar: 1 Event (singular), never "1 Events"
        await tester.scrollUntilVisible(
          find.textContaining('Avg ELO 1425'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(find.text('Avg ELO 1425 • 1 Event'), findsOneWidget);
        expect(find.textContaining('1 Events'), findsNothing);

        // Open Direct Federation Role Grant sheet -> Search athlete by email & select
        await tester.scrollUntilVisible(
          find.text('GRANT ROLE'),
          -250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('GRANT ROLE'));
        await tester.pumpAndSettle();

        expect(find.text('DIRECT FEDERATION ROLE GRANT'), findsOneWidget);
        final searchField =
            find.byKey(const ValueKey('admin_grant_athlete_search_field'));
        expect(searchField, findsOneWidget);
        await tester.enterText(searchField, 'bilal.arm@');
        await tester.pumpAndSettle();

        final suggestionItem =
            find.byKey(const ValueKey('grant_picker_item_usr_bilal_991'));
        expect(suggestionItem, findsOneWidget);
        await tester.tap(suggestionItem);
        await tester.pumpAndSettle();

        final uidField = tester.widget<TextField>(
          find.byKey(const ValueKey('admin_grant_userid_field')),
        );
        expect(uidField.controller?.text, 'usr_bilal_991');

        // Confirm Arena Ops -> Match Oversight renders the exact same 2 bouts
        await tester.pumpWidget(
          ProviderScope(
            overrides: overrides,
            child: const MaterialApp(home: AdminArenaOpsScreen()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Arena Ops'), findsOneWidget);
        // The segmented deck renders 'Match Oversight' + a separate count
        // badge; assert the count inside that segment, not a merged string.
        final oversightLabel = find.text('Match Oversight');
        expect(oversightLabel, findsOneWidget);
        final oversightSegment = find
            .ancestor(of: oversightLabel, matching: find.byType(AnimatedContainer))
            .first;
        expect(
          find.descendant(of: oversightSegment, matching: find.text('2')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'CreateOrganizationScreen renders sticky SafeArea footer, Generate button, and opaque Province bottom sheet',
      (tester) async {
        await tester.pumpWidget(
          const ProviderScope(
            child: MaterialApp(home: CreateOrganizationScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('create_org_sticky_footer')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('create_org_submit_btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('create_org_generate_code_btn')),
          findsOneWidget,
        );

        final selector =
            find.byKey(const ValueKey('create_org_province_selector'));
        await tester.ensureVisible(selector);
        await tester.pumpAndSettle();
        await tester.tap(selector);
        await tester.pumpAndSettle();

        // Opaque bottom-sheet Province picker opens
        final punjabOption = find.byKey(const ValueKey('province_option_Punjab'));
        expect(punjabOption, findsOneWidget);
        await tester.tap(punjabOption);
        await tester.pumpAndSettle();

        expect(find.text('Punjab'), findsOneWidget);
      },
    );

    testWidgets(
      'AdminDossierScreen uses Audit Dossier title, readable actor name, and preserves SHA-256 verification card',
      (tester) async {
        const filter = AdminAuditFilter();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(
                (ref) => _TestAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    activeRole: 'SYSTEM_ADMIN',
                    verifiedRoles: const ['SYSTEM_ADMIN'],
                    userProfile: const {
                      'id': 'admin_1',
                      'displayName': 'System Commissioner',
                      'email': 'admin@armsphere.org',
                      'role': 'SYSTEM_ADMIN',
                    },
                  ),
                ),
              ),
              adminFullAuditReportProvider.overrideWith(
                (ref) async => AuditChainVerificationReport(
                  isValid: true,
                  clientChainValid: true,
                  serverChainValid: true,
                  totalEventsVerified: 12,
                  corruptedEventIds: const [],
                  verifiedAt: DateTime(2026, 12, 17),
                ),
              ),
              adminAuditVerificationProvider.overrideWith(
                (ref) async => const {
                  'valid': true,
                  'isValid': true,
                  'checkedCount': 12,
                },
              ),
              adminAuditEventsProvider(filter).overrideWith(
                (ref) async => const [
                  {
                    'id': 'evt_ops03_1',
                    'actionType': 'ROLE_GRANTED',
                    'actorId': '11111111-2222-3333-4444-555555555555',
                    'actorName': 'System Commissioner',
                    'currentHash': 'f00dbeef98765432',
                  },
                ],
              ),
            ],
            child: const MaterialApp(
              home: MainShellScope(
                isRootTab: true,
                activeTabIndex: 4,
                child: AdminDossierScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Audit Dossier'), findsOneWidget);
        expect(find.text('Official Dossier'), findsNothing);
        expect(find.text('CRYPTOGRAPHIC SHA-256 AUDIT'), findsOneWidget);
        expect(find.text('VERIFY CHAIN'), findsOneWidget);

        final eventFinder = find.text('Federation Role Credential Granted');
        await tester.scrollUntilVisible(
          eventFinder,
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(eventFinder, findsOneWidget);
        expect(
          find.textContaining('Actor: System Commissioner (11111111…)'),
          findsOneWidget,
        );
      },
    );
  });
}
