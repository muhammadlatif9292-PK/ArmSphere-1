import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/api/repositories.dart';
import 'package:mobile/core/constants/armsphere_asset_resolver.dart';
import 'package:mobile/core/constants/asset_paths.dart';
import 'package:mobile/core/providers/athlete_provider.dart';
import 'package:mobile/core/providers/biometric_provider.dart';
import 'package:mobile/core/providers/dependency_providers.dart';
import 'package:mobile/core/providers/social_provider.dart';
import 'package:mobile/core/providers/state_providers.dart';
import 'package:mobile/core/providers/tournament_provider.dart';
import 'package:mobile/core/providers/visual_theme_provider.dart';
import 'package:mobile/core/storage/hive_storage.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/armsphere_image.dart';
import 'package:mobile/core/widgets/championship_name_marquee.dart';
import 'package:mobile/core/widgets/main_shell_screen.dart';
import 'package:mobile/core/widgets/mythic_backdrop_scaffold.dart';
import 'package:mobile/core/widgets/mythic_fighter_avatar.dart';
import 'package:mobile/core/widgets/mythic_typography.dart';
import 'package:mobile/core/widgets/official_qr_pass_sheet.dart';
import 'package:mobile/core/widgets/profile_qr_matrix_view.dart';
import 'package:mobile/features/athlete/models/physical_biometrics.dart';
import 'package:mobile/features/athlete/screens/athlete_screens.dart';
import 'package:mobile/features/athlete/screens/public_profile_screen.dart';
import 'package:mobile/features/athlete/screens/rankings_screen.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/settings/screens/settings_hub_screens.dart';
import 'package:mobile/features/settings/screens/settings_screens.dart';
import 'package:mobile/features/settings/widgets/arena_theme_switcher_card.dart';
import 'package:mobile/features/verification/models/verification_models.dart';
import 'package:mobile/features/verification/providers/verification_provider.dart';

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

class _FakeMyTeamsNotifier extends MyTeamsNotifier {
  final List<Map<String, dynamic>> _teams;
  _FakeMyTeamsNotifier(this._teams);

  @override
  Future<List<Map<String, dynamic>>> build() async => _teams;
}

class _FakeTournamentNotifier extends TournamentNotifier {
  final List<Map<String, dynamic>> _events;
  _FakeTournamentNotifier(this._events);

  @override
  Future<List<Map<String, dynamic>>> build() async => _events;
}

class _FakeBlockedUsersNotifier extends BlockedUsersNotifier {
  final List<Map<String, dynamic>> _items;
  _FakeBlockedUsersNotifier(this._items);

  @override
  Future<List<Map<String, dynamic>>> build() async => _items;
}

class _FakeFollowStatusNotifier extends FollowStatusNotifier {
  @override
  Future<bool> build(String arg) async => false;
}

class _FakeFollowersNotifier extends FollowersNotifier {
  @override
  Future<List<Map<String, dynamic>>> build(String arg) async => [];
}

class _FakeFollowingNotifier extends FollowingNotifier {
  @override
  Future<List<Map<String, dynamic>>> build(String arg) async => [];
}

class _FakeRankingsRepository implements RankingsRepository {
  int fetchCount = 0;
  final List<Map<String, dynamic>> rightArmRows;
  final List<Map<String, dynamic>> leftArmRows;

  _FakeRankingsRepository({
    required this.rightArmRows,
    required this.leftArmRows,
  });

  @override
  Future<List<Map<String, dynamic>>> getLeaderboards({
    String arm = 'RIGHT',
    String rankingScope = 'official',
    String? division,
    String? weightClass,
    String? country,
    String? province,
    String? search,
    String? cursor,
    int limit = 50,
    CancelToken? cancelToken,
  }) async {
    fetchCount++;
    final source = arm.toUpperCase() == 'LEFT' ? leftArmRows : rightArmRows;
    return source
        .where((row) {
          if (province != null &&
              province.isNotEmpty &&
              row['province']?.toString() != province) {
            return false;
          }
          if (search != null &&
              search.isNotEmpty &&
              !(row['displayName']?.toString() ?? '')
                  .toLowerCase()
                  .contains(search.toLowerCase())) {
            return false;
          }
          return true;
        })
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    OfflineQrPassCache.clearMemoryCache();
  });

  group('MYTH-05 MythicFighterAvatar Dual-Theme Portrait & Fallback', () {
    for (final visualTheme in ArmSphereVisualTheme.values) {
      testWidgets(
        'renders dual-theme default silhouette in ${visualTheme.name} while preserving avatarNeutralDark Level 2 fallback',
        (WidgetTester tester) async {
          final expectedDefaultAsset = ArmSphereAssetResolver.resolve(
            ArmSphereVisualSlot.defaultFighterAvatar,
            visualTheme,
          );

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.themeFor(visualTheme),
              home: const Scaffold(
                body: Center(
                  child: MythicFighterAvatar(
                    imageUrl: null,
                    initial: 'Haider Ali',
                    size: 96,
                    semanticLabel: 'Fighter Portrait for Haider Ali',
                  ),
                ),
              ),
            ),
          );
          await tester.pump();

          expect(tester.takeException(), isNull);
          final image = tester.widget<ArmSphereImage>(find.byType(ArmSphereImage));
          expect(image.assetPath, equals(expectedDefaultAsset));
          expect(image.fallbackAsset, equals(ArmSphereAssets.avatarNeutralDark));
          expect(image.width, equals(96));
          expect(image.height, equals(96));
        },
      );
    }
  });

  group('MYTH-05 OfficialQrPassSheet Foil Frame, Verification Banner & Security', () {
    testWidgets(
      'renders static foil frame under reduced motion, shows verification prompt when unverified, and hides it when Tier 2 sanctioned',
      (WidgetTester tester) async {
        await _setViewport(tester, const Size(412, 915));

        final unverifiedSummary = VerificationStatusSummary.unverified();
        final sanctionedSummary = VerificationStatusSummary(
          phoneVerificationStatus: PhoneVerificationStatus.verified,
          identityVerificationStatus: IdentityVerificationStatus.verified,
          officialEventEligible: true,
          submittedFullName: 'Sultan Khan',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(
                (ref) => _TestAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    userProfile: {
                      'id': 'user_qr_1',
                      'displayName': 'Sultan Khan',
                      'role': 'ATHLETE',
                    },
                  ),
                ),
              ),
              athleteProfileProvider.overrideWith(
                () => _FakeAthleteProfileNotifier({
                  'id': 'ath_qr_1',
                  'userId': 'user_qr_1',
                  'displayName': 'Sultan Khan',
                }),
              ),
              verificationStatusProvider.overrideWith(
                (ref) async => unverifiedSummary,
              ),
              myRegistrationsProvider.overrideWith((ref) async => const []),
              tournamentProvider.overrideWith(
                () => _FakeTournamentNotifier(const []),
              ),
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

        expect(tester.takeException(), isNull);
        expect(find.text('OFFICIAL ATHLETE PASS'), findsNothing);
        expect(find.byType(ArmSphereQrMatrixView), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('qr_foil_frame_static')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('qr_pass_verification_banner')),
          findsOneWidget,
        );
        expect(find.text('Verify Identity →'), findsOneWidget);

        // Now verify Tier-2 Sanctioned athlete hides the prompt banner and uses animated frame when animations enabled
        // Fully unmount the previous ProviderScope so the sanctioned overrides start a fresh container.
        await tester.pumpWidget(const SizedBox());
        await tester.pump();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(
                (ref) => _TestAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    userProfile: {
                      'id': 'user_qr_1',
                      'displayName': 'Sultan Khan',
                      'role': 'ATHLETE',
                    },
                  ),
                ),
              ),
              athleteProfileProvider.overrideWith(
                () => _FakeAthleteProfileNotifier({
                  'id': 'ath_qr_1',
                  'userId': 'user_qr_1',
                  'displayName': 'Sultan Khan',
                }),
              ),
              verificationStatusProvider.overrideWith(
                (ref) async => sanctionedSummary,
              ),
              myRegistrationsProvider.overrideWith((ref) async => const []),
              tournamentProvider.overrideWith(
                () => _FakeTournamentNotifier(const []),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.classicArena),
              home: const Scaffold(body: OfficialQrPassSheet()),
            ),
          ),
        );
        // First pump flushes the provider futures; the second renders with the resolved Tier 2 data.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 280));

        expect(
          find.byKey(const ValueKey<String>('qr_pass_verification_banner')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('qr_foil_frame_animated')),
          findsOneWidget,
        );
        expect(find.byType(ArmSphereQrMatrixView), findsOneWidget);

        await tester.pumpWidget(const SizedBox());
        await tester.pump();
      },
    );

    testWidgets(
      'blocks QR matrix with OFFLINE PASS EXPIRED when offline cached pass is expired',
      (WidgetTester tester) async {
        final expiredAt = DateTime.now().toUtc().subtract(const Duration(days: 2));
        await OfflineQrPassCache.save(
          null,
          OfflineQrPassPayload(
            userId: 'user_expired_1',
            displayName: 'Expired Competitor',
            qrPayload: 'ARMSPHERE-ATHLETE-QR:user_expired_1',
            verificationLabel: 'TIER 2 SANCTIONED',
            officialEventEligible: true,
            cachedAt: expiredAt.subtract(const Duration(days: 14)),
            expiresAt: expiredAt,
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(
                (ref) => _TestAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    userProfile: {
                      'id': 'user_expired_1',
                      'displayName': 'Expired Competitor',
                      'role': 'ATHLETE',
                    },
                  ),
                ),
              ),
              athleteProfileProvider.overrideWith(
                () => _FakeAthleteProfileNotifier({
                  'id': 'ath_exp_1',
                  'userId': 'user_expired_1',
                  'displayName': 'Expired Competitor',
                }),
              ),
              verificationStatusProvider.overrideWith(
                (ref) async => VerificationStatusSummary.unverified(),
              ),
              myRegistrationsProvider.overrideWith((ref) async => const []),
              tournamentProvider.overrideWith(
                () => _FakeTournamentNotifier(const []),
              ),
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

        expect(find.text('OFFLINE PASS EXPIRED'), findsOneWidget);
        expect(find.byType(ArmSphereQrMatrixView), findsNothing);
      },
    );
  });

  group('MYTH-05 Passport, Athlete Dossier & Biometrics Interactive Flows', () {
    testWidgets(
      'BiometricsHorizontalCarousel renders Tap to record when editable, Not set when read-only, and Passport taps open field-focused Edit sheet',
      (WidgetTester tester) async {
        await _setViewport(tester, const Size(412, 915));

        final baseProfile = <String, dynamic>{
          'id': 'ath_bio_1',
          'userId': 'user_bio_1',
          'displayName': 'Kamran Steel',
          'email': 'kamran@armsphere.pk',
          'role': 'ATHLETE',
          'weight': 92.0,
          'weightClass': '95kg',
          'dominantArm': 'RIGHT',
          'biometrics': <String, dynamic>{
            'forearmCircumference': 39.5,
            'bicepCircumference': null,
          },
        };

        // Read-only carousel shows "Not set"
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: Scaffold(
              body: BiometricsHorizontalCarousel(
                profile: baseProfile,
                unitSystem: MeasurementUnitSystem.metric,
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Not set'), findsWidgets);
        expect(find.text('Tap to record'), findsNothing);

        // Editable Passport screen uses passportSanctum, shows Passport title, omits duplicate Logout, and opens Edit sheet on biometric card tap
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(
                (ref) => _TestAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    userProfile: {
                      'id': 'user_bio_1',
                      'displayName': 'Kamran Steel',
                      'role': 'ATHLETE',
                    },
                  ),
                ),
              ),
              athleteProfileProvider.overrideWith(
                () => _FakeAthleteProfileNotifier(baseProfile),
              ),
              verificationStatusProvider.overrideWith(
                (ref) async => VerificationStatusSummary.unverified(),
              ),
              myTeamsProvider.overrideWith(
                () => _FakeMyTeamsNotifier(const []),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
              home: const MainShellScope(
                child: AthleteProfileScreen(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Passport'), findsNothing);
        expect(find.text('QR Pass'), findsOneWidget);
        // Passport hosts an intentional Log Out workspace tile; ensure no stray
        // logout icon appears outside of it.
        final logoutIcons = find.byIcon(Icons.logout);
        expect(logoutIcons, findsOneWidget);
        expect(
          find.ancestor(
            of: logoutIcons,
            matching: find.byKey(
              const ValueKey<String>('passport_logout_tile'),
            ),
          ),
          findsOneWidget,
        );
        expect(find.byType(MythicFighterAvatar), findsOneWidget);

        final backdrop = tester.widget<MythicBackdropScaffold>(
          find.byType(MythicBackdropScaffold),
        );
        expect(backdrop.visualSlot, equals(ArmSphereVisualSlot.passportSanctum));

        await tester.ensureVisible(find.text('EDIT METRICS').first);
        // ensureVisible animates a 300ms scroll; pump it to completion before tapping.
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.text('EDIT METRICS').first);
        await tester.pumpAndSettle();

        expect(find.text('EDIT ATHLETE PROFILE'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'PublicAthleteProfileScreen uses passportSanctum and MythicFighterAvatar in both themes',
      (WidgetTester tester) async {
        await _setViewport(tester, const Size(412, 915));
        const targetId = 'ath_public_myth05';

        for (final visualTheme in ArmSphereVisualTheme.values) {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                athleteProfileProvider.overrideWith(
                  () => _FakeAthleteProfileNotifier({'id': 'viewer_self'}),
                ),
                publicAthleteProfileProvider(targetId).overrideWith(
                  (ref) async => {
                    'id': targetId,
                    'displayName': 'Zohaib Thunder Khan',
                    'city': 'Islamabad',
                    'province': 'Islamabad Capital Territory',
                    'weightClass': 'Heavyweight',
                    'dominantArm': 'RIGHT',
                    'rightArmElo': 1910,
                    'leftArmElo': 1840,
                  },
                ),
                athleteMatchesProvider(targetId).overrideWith((ref) async => []),
                followStatusProvider.overrideWith(
                  () => _FakeFollowStatusNotifier(),
                ),
                followersProvider.overrideWith(
                  () => _FakeFollowersNotifier(),
                ),
                followingProvider.overrideWith(
                  () => _FakeFollowingNotifier(),
                ),
              ],
              child: MaterialApp(
                theme: AppTheme.themeFor(visualTheme),
                home: const PublicAthleteProfileScreen(athleteId: targetId),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.text('Athlete Dossier'), findsOneWidget);
          expect(find.byType(MythicFighterAvatar), findsOneWidget);
          expect(find.byType(StaticSafeNameText), findsWidgets);

          final backdrop = tester.widget<MythicBackdropScaffold>(
            find.byType(MythicBackdropScaffold),
          );
          expect(
            backdrop.visualSlot,
            equals(ArmSphereVisualSlot.passportSanctum),
          );
        }
      },
    );
  });

  group('MYTH-05 RankingsScreen Podium, Cached Arm Toggle, 360dp Scale & Opaque Sheet', () {
    testWidgets(
      'preserves seal/avatars, renders Standing + Podium, handles 360dp 1.4x scale, switches Right<->Left cleanly from cache, and opens opaque province sheet',
      (WidgetTester tester) async {
        await _setViewport(tester, const Size(360, 800));

        final rightRows = [
          {
            'athleteId': 'ath_1',
            'displayName': 'Muhammad Aurangzeb Al-Mansoor Khan',
            'rightArmElo': 2040,
            'leftArmElo': 1910,
            'weightClass': '105kg',
            'province': 'Punjab',
          },
          {
            'athleteId': 'ath_2',
            'displayName': 'Faisalabad Iron Arm Champion',
            'rightArmElo': 1960,
            'leftArmElo': 1880,
            'weightClass': '95kg',
            'province': 'Sindh',
          },
          {
            'athleteId': 'ath_3',
            'displayName': 'Peshawar Fortress Puller',
            'rightArmElo': 1890,
            'leftArmElo': 1995,
            'weightClass': '85kg',
            'province': 'Khyber Pakhtunkhwa',
          },
        ];

        final leftRows = [
          rightRows[2],
          rightRows[0],
          rightRows[1],
        ];

        final fakeRepo = _FakeRankingsRepository(
          rightArmRows: rightRows,
          leftArmRows: leftRows,
        );
        final hive = _FakeHiveStorage();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              hiveStorageProvider.overrideWithValue(hive),
              rankingsRepositoryProvider.overrideWithValue(fakeRepo),
              athleteProfileProvider.overrideWith(
                () => _FakeAthleteProfileNotifier({
                  'id': 'ath_2',
                  'displayName': 'Faisalabad Iron Arm Champion',
                }),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(1.4),
                ),
                child: child!,
              ),
              home: const RankingsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(BackdropFilter), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('rankings_your_standing_card')),
          findsOneWidget,
        );
        expect(find.text('YOU'), findsOneWidget);
        expect(find.text('2040'), findsOneWidget);

        final backdrop = tester.widget<MythicBackdropScaffold>(
          find.byType(MythicBackdropScaffold),
        );
        expect(
          backdrop.visualSlot,
          equals(ArmSphereVisualSlot.leaderboardPodium),
        );

        // Toggle Right -> Left arm, then back Left -> Right (uses cached rows cleanly)
        await tester.tap(find.text('Left Arm'));
        await tester.pumpAndSettle();
        expect(find.text('1995'), findsOneWidget);

        await tester.tap(find.text('Right Arm'));
        await tester.pumpAndSettle();
        expect(find.text('2040'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Open Province Picker bottom sheet and verify opaque styling + zero BackdropFilter
        await tester.tap(find.text('All Provinces'));
        await tester.pumpAndSettle();

        expect(find.text('FILTER BY PROVINCE'), findsOneWidget);
        expect(find.byType(BackdropFilter), findsNothing);

        await tester.tap(find.text('Punjab').last);
        await tester.pumpAndSettle();
        expect(find.text('Punjab'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('MYTH-05 SettingsHub, BlockedUsers & MyTickets Dual-Theme Integration', () {
    testWidgets(
      'SettingsHubScreen renders arenaBackdrop + stagePassportVault9x16 classic override, ArenaThemeSwitcherCard, QR card, and opens OfficialQrPassSheet',
      (WidgetTester tester) async {
        await _setViewport(tester, const Size(412, 915));

        for (final visualTheme in ArmSphereVisualTheme.values) {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                visualThemeStoreProvider.overrideWithValue(
                  MemoryVisualThemeStore(initial: visualTheme),
                ),
                biometricCapabilityProvider.overrideWith(
                  (ref) async => BiometricCapability.unsupported,
                ),
                authProvider.overrideWith(
                  (ref) => _TestAuthNotifier(
                    AuthState(
                      status: AuthStatus.authenticated,
                      userProfile: {
                        'id': 'user_settings_1',
                        'displayName': 'Tariq Settings',
                        'role': 'ATHLETE',
                      },
                    ),
                  ),
                ),
                athleteProfileProvider.overrideWith(
                  () => _FakeAthleteProfileNotifier({
                    'id': 'ath_set_1',
                    'userId': 'user_settings_1',
                    'displayName': 'Tariq Settings',
                  }),
                ),
                verificationStatusProvider.overrideWith(
                  (ref) async => VerificationStatusSummary.unverified(),
                ),
                myRegistrationsProvider.overrideWith((ref) async => const []),
                tournamentProvider.overrideWith(
                  () => _FakeTournamentNotifier(const []),
                ),
              ],
              child: MaterialApp(
                theme: AppTheme.themeFor(visualTheme),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(disableAnimations: true),
                  child: child!,
                ),
                home: const MainShellScope(child: SettingsHubScreen()),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          // The PREFERENCES section sits far down the hub's lazy ListView; scroll until it is built.
          await tester.scrollUntilVisible(
            find.byType(ArenaThemeSwitcherCard),
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(find.byType(ArenaThemeSwitcherCard), findsOneWidget);
          // The QR identity card is the second child of the hub's lazy ListView,
          // far above the preferences section; scroll back to the top so the
          // card is built again before asserting on it.
          await tester.drag(find.byType(ListView).first, const Offset(0, 4000));
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('settings_athlete_identity_qr_card')),
            findsOneWidget,
          );

          final backdrop = tester.widget<MythicBackdropScaffold>(
            find.byType(MythicBackdropScaffold),
          );
          expect(
            backdrop.visualSlot,
            equals(ArmSphereVisualSlot.arenaBackdrop),
          );
          expect(
            backdrop.classicAssetOverride,
            equals(ArmSphereAssets.stagePassportVault9x16),
          );
          final expectedAsset = visualTheme == ArmSphereVisualTheme.classicArena
              ? ArmSphereAssets.stagePassportVault9x16
              : 'assets/mythic/bg_arena_mythic_obsidian.webp';
          expect(
            backdrop.resolvedBackgroundAsset(
              tester.element(find.byType(MythicBackdropScaffold)),
            ),
            equals(expectedAsset),
          );
        }

        // Scroll back to the top so the QR identity card is hit-testable again.
        await tester.drag(find.byType(ListView).first, const Offset(0, 4000));
        await tester.pumpAndSettle();

        // Verify tapping the QR Identity card opens OfficialQrPassSheet cleanly
        await tester.tap(
          find.byKey(const ValueKey('settings_athlete_identity_qr_card')),
        );
        await tester.pumpAndSettle();
        expect(find.text('OFFICIAL ATHLETE PASS'), findsNothing);
        expect(find.byKey(const ValueKey<String>('qr_pass_copy_id_pill')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'BlockedUsersScreen and MyTicketsScreen render with MythicBackdropScaffold and zero overflow',
      (WidgetTester tester) async {
        await _setViewport(tester, const Size(360, 800));

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              blockedUsersProvider.overrideWith(
                () => _FakeBlockedUsersNotifier([
                  {
                    'id': 'blk_1',
                    'displayName': 'Rival Competitor Name',
                    'city': 'Lahore',
                    'province': 'Punjab',
                  },
                ]),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
              home: const BlockedUsersScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Blocked Users'), findsOneWidget);
        expect(find.text('Rival Competitor Name'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Fully unmount the previous ProviderScope: riverpod does not support
        // replacing one override set with a different one on scope update.
        await tester.pumpWidget(const SizedBox());
        await tester.pump();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              myTicketsProvider.overrideWith(
                (ref) async => [
                  {
                    'event': {
                      'name': 'Pakistan National Armwrestling Open',
                      'city': 'Islamabad',
                      'province': 'ICT',
                      'startDate': '2026-12-20T09:00:00Z',
                    },
                    'ticketType': {'name': 'VIP Ringside'},
                  },
                ],
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.classicArena),
              home: const MyTicketsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('My Tickets & Passes'), findsOneWidget);
        expect(
          find.text('Pakistan National Armwrestling Open'),
          findsOneWidget,
        );
        expect(find.text('2026-12-20'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
