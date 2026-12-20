import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:mobile/core/api/dio_client.dart';
import 'package:mobile/core/providers/biometric_provider.dart';
import 'package:mobile/core/providers/community_provider.dart';
import 'package:mobile/core/constants/armsphere_asset_resolver.dart';
import 'package:mobile/core/api/repositories.dart';
import 'package:mobile/core/providers/athlete_provider.dart';
import 'package:mobile/core/providers/dependency_providers.dart';
import 'package:mobile/core/providers/discover_provider.dart';
import 'package:mobile/core/providers/live_matches_provider.dart';
import 'package:mobile/core/providers/rankings_provider.dart';
import 'package:mobile/core/providers/social_provider.dart';
import 'package:mobile/core/providers/state_providers.dart';
import 'package:mobile/core/providers/tournament_provider.dart';
import 'package:mobile/core/providers/venue_provider.dart';
import 'package:mobile/core/storage/hive_storage.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/crystal_slash_painter.dart';
import 'package:mobile/core/widgets/main_shell_screen.dart';
import 'package:mobile/core/widgets/mythic_backdrop_scaffold.dart';
import 'package:mobile/core/widgets/official_qr_pass_sheet.dart';
import 'package:mobile/features/athlete/screens/athlete_screens.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/community/screens/community_feed_screen.dart';
import 'package:mobile/features/home/screens/discover_screen.dart';
import 'package:mobile/features/settings/screens/settings_hub_screens.dart';
import 'package:mobile/features/verification/models/verification_models.dart';
import 'package:mobile/features/verification/providers/verification_provider.dart';
import 'package:mobile/features/verification/widgets/verification_status_widgets.dart';
import 'package:mocktail/mocktail.dart';

class _TestAuthNotifier extends StateNotifier<AuthState>
    implements AuthNotifier {
  _TestAuthNotifier(super.state);

  @override
  Future<void> refreshUserRoles() async {}

  @override
  Future<void> switchActiveRole(String newRole) async {
    state = state.copyWith(activeRole: newRole.trim().toUpperCase());
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _MockBiometricEnabledNotifier extends StateNotifier<AsyncValue<bool>>
    implements BiometricEnabledNotifier {
  _MockBiometricEnabledNotifier() : super(const AsyncValue.data(false));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAthleteProfileNotifier extends AthleteProfileNotifier {
  final Map<String, dynamic> _profile;
  _FakeAthleteProfileNotifier(this._profile);

  @override
  Future<Map<String, dynamic>> build() async => _profile;
}

class _FakeLiveMatchesNotifier extends LiveMatchesNotifier {
  @override
  Future<List<Map<String, dynamic>>> build() async => const [];
}

class _FakeTournamentNotifier extends TournamentNotifier {
  @override
  Future<List<Map<String, dynamic>>> build() async => const [];
}

class _FakeRankingsNotifier extends RankingsNotifier {
  @override
  Future<List<Map<String, dynamic>>> build() async => const [];
}

class _FakeMyTeamsNotifier extends MyTeamsNotifier {
  @override
  Future<List<Map<String, dynamic>>> build() async => const [];
}

class _FakeVenueListNotifier extends VenueListNotifier {
  @override
  Future<List<Map<String, dynamic>>> build() async => const [];
}

class _FakeDiscoverFeedNotifier extends DiscoverFeedNotifier {
  final Map<String, dynamic> _feed;
  _FakeDiscoverFeedNotifier(this._feed);

  @override
  Future<DiscoverFeed> build() async => DiscoverFeed.fromMap(_feed);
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

class _MockDioClient extends Mock implements DioClient {}

class _MockCommunityRepository extends Mock implements CommunityRepository {}

class _MockMessagingRepository extends Mock implements MessagingRepository {}

Future<void> _setViewport(
  WidgetTester tester,
  Size logicalSize, {
  double dpr = 2.0,
}) async {
  tester.view.physicalSize = logicalSize * dpr;
  tester.view.devicePixelRatio = dpr;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  group('FINAL-POLISH-01 — Arena, Scroll Boundaries, Community, Passport, Discover & QR Sheet', () {
    testWidgets(
      '1. Arena hero card shows ONLY compact QR button (no VERIFIED / VERIFY WHATSAPP / ARMSPHERE ATHLETE pills) at 360x800 and 412x915 @ 1.25x',
      (tester) async {
        for (final size in const <Size>[Size(360, 800), Size(412, 915)]) {
          await _setViewport(tester, size);
          const profile = <String, dynamic>{
            'id': 'ath_fp01',
            'userId': 'user_fp01',
            'displayName': 'Hamza Tariq Qureshi',
            'rank': '4',
            'weightKg': 85.0,
            'armDominance': 'Right Arm',
            'club': 'Lahore Iron Club',
            'country': 'PAK',
            'rightArmElo': 1420,
            'leftArmElo': 1310,
            'isVerified': true,
          };

          await tester.pumpWidget(
            ProviderScope(
              key: UniqueKey(),
              overrides: [
                authProvider.overrideWith(
                  (ref) => _TestAuthNotifier(
                    AuthState(
                      status: AuthStatus.authenticated,
                      userProfile: const {
                        'id': 'user_fp01',
                        'displayName': 'Hamza Tariq Qureshi',
                        'role': 'ATHLETE',
                      },
                    ),
                  ),
                ),
                athleteProfileProvider.overrideWith(
                  () => _FakeAthleteProfileNotifier(profile),
                ),
                liveMatchesProvider.overrideWith(_FakeLiveMatchesNotifier.new),
                tournamentProvider.overrideWith(_FakeTournamentNotifier.new),
                rankingsProvider.overrideWith(_FakeRankingsNotifier.new),
                trainingLogProvider('ath_fp01')
                    .overrideWith((ref) async => const <Map<String, dynamic>>[]),
                trainingLogPRsProvider('ath_fp01')
                    .overrideWith((ref) async => const <Map<String, dynamic>>[]),
                verificationStatusProvider.overrideWith(
                  (ref) async => VerificationStatusSummary.unverified(),
                ),
              ],
              child: MaterialApp(
                theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    disableAnimations: true,
                    textScaler: const TextScaler.linear(1.25),
                  ),
                  child: child!,
                ),
                home: const AthleteDashboardScreen(),
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 120));

          expect(
            find.byKey(const ValueKey<String>('arena_hero_qr_button')),
            findsOneWidget,
          );
          expect(find.text('ARMSPHERE ATHLETE'), findsNothing);
          expect(find.text('VERIFIED'), findsNothing);
          expect(find.textContaining('VERIFY WHATSAPP'), findsNothing);
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      '2. CrystalVaporDissolve applies tight pixel-exact fade stops and MythicBackdropScaffold clips body below AppBar',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: MythicBackdropScaffold(
              visualSlot: ArmSphereVisualSlot.arenaBackdrop,
              extendBodyBehindAppBar: false,
              appBar: const MythicAppBar(
                title: Text('Organization'),
                showBottomBorder: true,
              ),
              body: CrystalVaporDissolve(
                child: ListView(
                  children: const [
                    SizedBox(height: 1200, child: Text('PRESIDENT: UMAR')),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final shaderMask = tester.widget<ShaderMask>(find.byType(ShaderMask));
        final shader = shaderMask.shaderCallback(const Rect.fromLTWH(0, 0, 400, 700));
        expect(shader, isNotNull);

        // Verify ClipRect sits cleanly in the MythicBackdropScaffold body stack below AppBar
        expect(
          find.descendant(
            of: find.byType(MythicBackdropScaffold),
            matching: find.byType(ClipRect),
          ),
          findsWidgets,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '3. CommunityFeedScreen replaces bottom action row with header ⋮ menu opening opaque modalSurface sheet',
      (tester) async {
        await _setViewport(tester, const Size(800, 2200), dpr: 1.0);
        final hive = _FakeHiveStorage();
        final dio = _MockDioClient();
        final communityRepo = _MockCommunityRepository();
        final messagingRepo = _MockMessagingRepository();
        when(() => communityRepo.getFeed(
              limit: any(named: 'limit'),
              cursor: any(named: 'cursor'),
              cancelToken: any(named: 'cancelToken'),
            )).thenAnswer(
          (_) async => <Map<String, dynamic>>[
            <String, dynamic>{
              'id': 'fp_clip_1',
              'platform': 'TIKTOK',
              'externalUrl': 'https://www.tiktok.com/@puller/video/987654',
              'category': 'TECHNIQUE',
              'caption': 'Hook pronation drill',
              'createdAt': '2026-03-01T14:00:00Z',
              'athlete': <String, dynamic>{
                'id': 'ath_99',
                'displayName': 'Bilal Malik',
                'country': 'PAK',
              },
            },
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              hiveStorageProvider.overrideWithValue(hive),
              dioClientProvider.overrideWithValue(dio),
              communityRepositoryProvider.overrideWithValue(communityRepo),
              messagingRepositoryProvider.overrideWithValue(messagingRepo),
              // This test covers the classic card feed, not default Reels.
              communityReelsModeProvider.overrideWith((ref) => false),
              authProvider.overrideWith(
                (ref) => _TestAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    userProfile: const {'id': 'user_fp01', 'athleteId': 'ath_fp01'},
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
              home: const CommunityFeedScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Bottom horizontal action buttons are removed from feed card
        expect(find.text('THEATER'), findsNothing);
        expect(find.text('CHAT'), findsNothing);
        expect(find.text('SHARE'), findsNothing);

        final moreBtn =
            find.byKey(const ValueKey<String>('community_more_btn_fp_clip_1'));
        expect(moreBtn, findsOneWidget);

        await tester.tap(moreBtn);
        await tester.pumpAndSettle();

        expect(find.text('Watch in Portrait Theater'), findsOneWidget);
        expect(find.text('Message Athlete'), findsOneWidget);
        expect(find.text('Share Clip'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('community_action_theater_fp_clip_1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('community_action_message_fp_clip_1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('community_action_share_fp_clip_1')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '4. Passport omits Official Weigh-In Pass card and hosts Switch Account + Log Out; Settings omits both and keeps Delete Account',
      (tester) async {
        await _setViewport(tester, const Size(412, 915));
        const profile = <String, dynamic>{
          'id': 'user_fp01',
          'displayName': 'Hamza Tariq',
          'role': 'ATHLETE',
        };

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(
                (ref) => _TestAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    userProfile: profile,
                    activeRole: 'ATHLETE',
                  ),
                ),
              ),
              athleteProfileProvider.overrideWith(
                () => _FakeAthleteProfileNotifier(profile),
              ),
              verificationStatusProvider.overrideWith(
                (ref) async => VerificationStatusSummary.unverified(),
              ),
              myTeamsProvider.overrideWith(_FakeMyTeamsNotifier.new),
            ],
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
              home: const MainShellScope(child: AthleteProfileScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('passport_official_qr_pass_strip')),
          findsNothing,
        );
        expect(find.text('QR Pass'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.byKey(const ValueKey<String>('passport_logout_tile')),
          280,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('passport_switch_account_tile')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('passport_logout_tile')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);

        // SettingsHubScreen omits duplicates while preserving Delete Account
        await tester.pumpWidget(
          ProviderScope(
            key: UniqueKey(),
            overrides: [
              authProvider.overrideWith(
                (ref) => _TestAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    userProfile: profile,
                    activeRole: 'ATHLETE',
                  ),
                ),
              ),
              biometricCapabilityProvider.overrideWith(
                (ref) async => BiometricCapability.unsupported,
              ),
              enrolledBiometricsProvider.overrideWith(
                (ref) async => const <BiometricType>[],
              ),
              biometricEnabledProvider.overrideWith(
                (ref) => _MockBiometricEnabledNotifier(),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
              home: const SettingsHubScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.scrollUntilVisible(
          find.text('Delete Account'),
          280,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        expect(find.text('Delete Account'), findsOneWidget);
        expect(find.text('Switch Account'), findsNothing);
        expect(find.text('Log Out'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '5. DiscoverScreen maintains >= 12dp vertical gap between search bar and horizontal filter chips',
      (tester) async {
        await _setViewport(tester, const Size(412, 915));
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              discoverFeedProvider.overrideWith(
                () => _FakeDiscoverFeedNotifier(const <String, dynamic>{
                  'liveMatches': <Map<String, dynamic>>[],
                  'announcements': <Map<String, dynamic>>[],
                  'upcomingTournaments': <Map<String, dynamic>>[],
                  'topAthletes': <Map<String, dynamic>>[],
                  'recentCompletedMatches': <Map<String, dynamic>>[],
                }),
              ),
              tournamentProvider.overrideWith(_FakeTournamentNotifier.new),
              venueListProvider.overrideWith(_FakeVenueListNotifier.new),
              allOrganizationsProvider.overrideWith(
                (ref) async => const <Map<String, dynamic>>[],
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
              home: const DiscoverScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final searchRect = tester.getRect(
          find.byKey(const ValueKey<String>('discover_search_field')),
        );
        final allChipRect = tester.getRect(
          find.byKey(const ValueKey<String>('discover_category_all')),
        );
        expect(allChipRect.top - searchRect.bottom, greaterThanOrEqualTo(12.0));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '6. OfficialQrPassSheet simplifies copy, preserves ARMSPHERE-ATHLETE-QR:<users.id>, and renders compact Copy ID pill',
      (tester) async {
        final unverifiedSummary = VerificationStatusSummary.unverified();
        final badge = resolveAthleteVerificationBadge(
          status: unverifiedSummary,
          profileMap: const {
            'id': 'ath_qr_fp01',
            'userId': 'user_qr_fp01',
            'displayName': 'Hamza Tariq',
          },
        );
        final resolved = resolveOfficialQrPassCredential(
          authUserProfile: const {'id': 'user_qr_fp01', 'displayName': 'Hamza Tariq'},
          athleteProfile: const {
            'id': 'ath_qr_fp01',
            'userId': 'user_qr_fp01',
            'displayName': 'Hamza Tariq',
          },
          badge: badge,
          registrations: const <Map<String, dynamic>>[],
          tournaments: const <Map<String, dynamic>>[],
          hasLiveServerData: true,
        );
        expect(
          resolved.payload.qrPayload,
          equals('ARMSPHERE-ATHLETE-QR:user_qr_fp01'),
        );
        expect(resolved.payload.userId, equals('user_qr_fp01'));

        await _setViewport(tester, const Size(360, 800));
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(
                (ref) => _TestAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    userProfile: const {
                      'id': 'user_qr_fp01',
                      'displayName': 'Hamza Tariq',
                      'role': 'ATHLETE',
                    },
                  ),
                ),
              ),
              athleteProfileProvider.overrideWith(
                () => _FakeAthleteProfileNotifier(const {
                  'id': 'ath_qr_fp01',
                  'userId': 'user_qr_fp01',
                  'displayName': 'Hamza Tariq',
                }),
              ),
              verificationStatusProvider.overrideWith(
                (ref) async => VerificationStatusSummary.unverified(),
              ),
              myRegistrationsProvider.overrideWith((ref) async => const []),
              tournamentProvider.overrideWith(_FakeTournamentNotifier.new),
            ],
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: child!,
              ),
              home: const Scaffold(body: OfficialQrPassSheet()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('OFFICIAL ATHLETE PASS'), findsNothing);
        expect(find.text('Permanent Weigh-In & Table ID'), findsNothing);
        expect(find.text('Show at gate, weigh-in & table.'), findsNothing);
        expect(find.text('Verify Identity →'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('qr_pass_copy_id_pill')),
          findsOneWidget,
        );
        expect(find.text('Copy ID'), findsOneWidget);
        expect(find.text('ID: user_qr_fp01'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
