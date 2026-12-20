import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mobile/core/providers/athlete_provider.dart';
import 'package:mobile/core/providers/dependency_providers.dart';
import 'package:mobile/core/providers/social_provider.dart';
import 'package:mobile/core/storage/device_account_store.dart';
import 'package:mobile/core/storage/secure_storage.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/theme/armsphere_theme_tokens.dart';
import 'package:mobile/core/widgets/main_shell_screen.dart';
import 'package:mobile/core/widgets/official_qr_pass_sheet.dart';
import 'package:mobile/features/athlete/screens/athlete_screens.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/auth/screens/login_screen.dart';
import 'package:mobile/features/auth/screens/register_screen.dart';
import 'package:mobile/features/auth/screens/welcome_screen.dart';
import 'package:mobile/features/auth/widgets/account_switcher_sheet.dart';
import 'package:mobile/features/settings/screens/settings_hub_screens.dart';
import 'package:mobile/features/verification/models/verification_models.dart';
import 'package:mobile/features/verification/providers/verification_provider.dart';

/// In-memory [FlutterSecureStorage] fake for isolated unit & widget testing
/// without platform channels.
class _InMemoryFlutterSecureStorage extends FlutterSecureStorage {
  final Map<String, String> values = <String, String>{};

  _InMemoryFlutterSecureStorage() : super();

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    return values[key];
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    values.remove(key);
  }

  @override
  Future<void> deleteAll({
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    values.clear();
  }
}

/// Extends [StateNotifier] (NOT [AuthNotifier]) so the real
/// `AuthNotifier._init()` side effects (Hive/path-provider/secure-storage
/// reads plus differential/offline/push sync-manager bootstrapping with
/// periodic timers) never run inside widget tests — that bootstrap loop is
/// what made `pumpAndSettle` time out.
class _FakeAuthNotifier extends StateNotifier<AuthState>
    implements AuthNotifier {
  int logoutCalls = 0;
  int switchAccountCalls = 0;

  _FakeAuthNotifier(super.initial);

  @override
  Future<void> checkInitialSession() async {}

  @override
  Future<void> refreshUserRoles() async {}

  @override
  Future<void> switchActiveRole(String newRole) async {
    state = state.copyWith(activeRole: newRole.trim().toUpperCase());
  }

  @override
  Future<void> logout() async {
    logoutCalls++;
    state = AuthState(status: AuthStatus.unauthenticated);
  }

  @override
  Future<void> switchAccount() async {
    switchAccountCalls++;
    await logout();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAthleteProfileNotifier extends AthleteProfileNotifier {
  final Map<String, dynamic> _profile;
  _FakeAthleteProfileNotifier(this._profile);

  @override
  Future<Map<String, dynamic>> build() async => _profile;
}

class _FakeMyTeamsNotifier extends MyTeamsNotifier {
  @override
  Future<List<Map<String, dynamic>>> build() async => const [];
}

/// Collects every visible (non-offstage) [Text] datum on the current surface —
/// surfaced in assertion `reason:` strings so CI failures show what rendered.
Set<String> _visibleTexts(WidgetTester tester) {
  return tester
      .widgetList<Text>(find.byType(Text))
      .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
      .where((s) => s.trim().isNotEmpty)
      .toSet();
}

/// Bounds frame settling to a fixed pump budget: advances fake time in 100ms
/// steps (plenty for sheet/dialog transitions) without the open-ended
/// `pumpAndSettle` frame-wait, which can never converge if any background
/// component schedules recurring frames. Assertions below still verify every
/// behavioural requirement.
Future<void> _boundedSettle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  group('POLISH-02 — DeviceAccountStore & Multi-Account Security', () {    test(
      'stores saved account metadata + encrypted per-user tokens without plaintext passwords and survives clearSession()',
      () async {
        final backing = _InMemoryFlutterSecureStorage();
        final secureStorage = SecureStorage(storage: backing);
        final store = DeviceAccountStore(secureStorage);

        await secureStorage.setAccessToken('active_access_a');
        await secureStorage.setRefreshToken('active_refresh_a');

        await store.saveAccountSession(
          profile: {
            'id': 'user_a',
            'displayName': 'Hamza Khan',
            'email': 'hamza@armsphere.pk',
            'password': 'SHOULD_NEVER_BE_STORED',
            'passwordHash': 'HASH_NEVER_STORED',
            'role': 'ATHLETE',
          },
          accessToken: 'access_a',
          refreshToken: 'refresh_a',
          activeRole: 'ATHLETE',
          now: DateTime.utc(2026, 12, 15, 10, 0),
        );

        await store.saveAccountSession(
          profile: {
            'id': 'user_b',
            'displayName': 'Bilal Malik',
            'email': 'bilal@armsphere.pk',
            'role': 'REFEREE',
          },
          accessToken: 'access_b',
          refreshToken: 'refresh_b',
          activeRole: 'REFEREE',
          now: DateTime.utc(2026, 12, 15, 11, 0),
        );

        // Active session clear must NEVER wipe saved device accounts or vaults.
        await secureStorage.clearSession();
        expect(await secureStorage.getAccessToken(), isNull);
        expect(await secureStorage.getRefreshToken(), isNull);

        // Verify ZERO plaintext password or passwordHash leaked into storage.
        final allStoredPayload = backing.values.values.join('\n');
        expect(allStoredPayload.contains('SHOULD_NEVER_BE_STORED'), isFalse);
        expect(allStoredPayload.contains('HASH_NEVER_STORED'), isFalse);

        // Most recently used account sorts first.
        final accounts = await store.loadAccounts();
        expect(accounts.length, 2);
        expect(accounts.first.userId, 'user_b');
        expect(accounts.last.userId, 'user_a');
        expect(accounts.first.hasSavedSession, isTrue);

        // Clearing token on logout keeps metadata card but revokes vault bundle.
        final afterLogout = await store.clearSessionTokenForAccount('user_b');
        expect(afterLogout.length, 2);
        expect(
          afterLogout.firstWhere((a) => a.userId == 'user_b').hasSavedSession,
          isFalse,
        );
        expect(await store.readAccountSession('user_b'), isNull);
        expect((await store.readAccountSession('user_a'))?.refreshToken, 'refresh_a');

        // Removing an account removes both metadata card and encrypted vault.
        final afterRemove = await store.removeAccount('user_a');
        expect(afterRemove.length, 1);
        expect(afterRemove.single.userId, 'user_b');
        expect(await store.readAccountSession('user_a'), isNull);
      },
    );

    test(
      'OfflineQrPassCache isolates credentials per userId and purges cleanly on switch/logout',
      () async {
        OfflineQrPassCache.clearMemoryCache();
        final payloadA = OfflineQrPassPayload(
          userId: 'user_a',
          displayName: 'Athlete A',
          qrPayload: 'ARMSPHERE-ATHLETE-QR:user_a',
          verificationLabel: 'VERIFIED ATHLETE',
          officialEventEligible: true,
          cachedAt: DateTime.now().toUtc(),
          expiresAt: DateTime.now().toUtc().add(const Duration(days: 14)),
        );
        await OfflineQrPassCache.save(null, payloadA);
        expect(
          OfflineQrPassCache.load(null, expectedUserId: 'user_a')?.qrPayload,
          'ARMSPHERE-ATHLETE-QR:user_a',
        );
        // Must NEVER leak User A's QR pass when User B is active.
        expect(
          OfflineQrPassCache.load(null, expectedUserId: 'user_b'),
          isNull,
        );
        await OfflineQrPassCache.revokeAndClear(null);
        expect(
          OfflineQrPassCache.load(null, expectedUserId: 'user_a'),
          isNull,
        );
      },
    );
  });

  group('POLISH-02 — Safe Logout Confirmation & Lit Delete Account Button', () {
    testWidgets(
      'AccountDeletionScreen button is muted/disabled when unchecked and vibrant lit crimson when checked',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
              home: const AccountDeletionScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final btnFinder = find.byKey(
          const ValueKey<String>('delete_account_submit_btn'),
        );
        final containerFinder = find.byKey(
          const ValueKey<String>('delete_account_cta_container'),
        );

        expect(btnFinder, findsOneWidget);
        expect(containerFinder, findsOneWidget);

        // Disabled state: onPressed is null and no solid crimson gradient yet.
        final disabledBtn = tester.widget<ElevatedButton>(btnFinder);
        expect(disabledBtn.onPressed, isNull);
        final disabledContainer = tester.widget<AnimatedContainer>(containerFinder);
        final disabledDecoration = disabledContainer.decoration as BoxDecoration;
        expect(disabledDecoration.gradient, isNull);

        // Check confirmation box.
        await tester.tap(find.byType(CheckboxListTile));
        await tester.pumpAndSettle();

        // Enabled state: onPressed is non-null and unmistakable crimson gradient.
        final enabledBtn = tester.widget<ElevatedButton>(btnFinder);
        expect(enabledBtn.onPressed, isNotNull);
        final enabledContainer = tester.widget<AnimatedContainer>(containerFinder);
        final enabledDecoration = enabledContainer.decoration as BoxDecoration;
        expect(enabledDecoration.gradient, isA<LinearGradient>());
        final gradient = enabledDecoration.gradient! as LinearGradient;
        expect(gradient.colors.first, const Color(0xFFC81E1E));
        expect(gradient.colors.last, const Color(0xFF991B1B));
      },
    );

    testWidgets(
      'Passport (AthleteProfileScreen) Log Out requires confirmation (Cancel preserves session), Switch Account opens switcher sheet, and SettingsHubScreen omits both',
      (tester) async {
        final backing = _InMemoryFlutterSecureStorage();
        final secureStorage = SecureStorage(storage: backing);
        final store = DeviceAccountStore(secureStorage);
        const profile = <String, dynamic>{
          'id': 'user_a',
          'displayName': 'Hamza Khan',
          'email': 'hamza@armsphere.pk',
          'role': 'ATHLETE',
        };
        await store.saveAccountSession(
          profile: profile,
          accessToken: 'tok_a',
          refreshToken: 'ref_a',
        );

        late _FakeAuthNotifier fakeAuth;
        final router = GoRouter(
          initialLocation: '/passport',
          routes: [
            GoRoute(
              path: '/passport',
              builder: (_, __) => const MainShellScope(
                child: AthleteProfileScreen(),
              ),
            ),
            GoRoute(
              path: '/settings',
              builder: (_, __) => const SettingsHubScreen(),
            ),
            GoRoute(
              path: '/welcome',
              builder: (_, __) => const Scaffold(body: Text('Welcome Route')),
            ),
            GoRoute(
              path: '/login',
              builder: (_, __) => const Scaffold(body: Text('Login Route')),
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              secureStorageProvider.overrideWithValue(secureStorage),
              athleteProfileProvider.overrideWith(
                () => _FakeAthleteProfileNotifier(profile),
              ),
              verificationStatusProvider.overrideWith(
                (ref) async => VerificationStatusSummary.unverified(),
              ),
              myTeamsProvider.overrideWith(_FakeMyTeamsNotifier.new),
              authProvider.overrideWith((ref) {
                fakeAuth = _FakeAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    userProfile: profile,
                    activeRole: 'ATHLETE',
                  ),
                );
                return fakeAuth;
              }),
            ],
            child: MaterialApp.router(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
              routerConfig: router,
            ),
          ),
        );
        await _boundedSettle(tester);

        // Scroll down to Account & Federation Workspaces bottom actions.
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey<String>('passport_logout_tile')),
          280,
          scrollable: find.byType(Scrollable).first,
        );
        await _boundedSettle(tester);

        // Tap Switch Account -> opens AccountSwitcherSheet (does NOT log out).
        await tester.tap(
          find.byKey(const ValueKey<String>('passport_switch_account_tile')),
        );
        await _boundedSettle(tester);
        expect(find.byType(AccountSwitcherSheet), findsOneWidget);
        expect(fakeAuth.logoutCalls, 0);
        expect(fakeAuth.switchAccountCalls, 0);

        // Close switcher sheet.
        await tester.tap(find.byTooltip('Close account switcher'));
        await _boundedSettle(tester);

        // Tap Log Out -> shows confirmation dialog.
        await tester.tap(
          find.byKey(const ValueKey<String>('passport_logout_tile')),
        );
        await _boundedSettle(tester);
        expect(find.text('Log Out of ArmSphere?'), findsOneWidget);
        expect(fakeAuth.logoutCalls, 0);

        // Tap Cancel -> stays signed in.
        await tester.tap(
          find.byKey(const ValueKey<String>('logout_dialog_cancel_btn')),
        );
        await _boundedSettle(tester);
        expect(fakeAuth.logoutCalls, 0);

        // Verify SettingsHubScreen omits duplicate Switch Account / Log Out.
        router.go('/settings');
        await _boundedSettle(tester);
        expect(find.text('Switch Account'), findsNothing);
        expect(find.text('Log Out'), findsNothing);

        // Return to Passport and confirm Log Out -> calls logout() and routes to /welcome.
        router.go('/passport');
        await _boundedSettle(tester);
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey<String>('passport_logout_tile')),
          280,
          scrollable: find.byType(Scrollable).first,
        );
        await _boundedSettle(tester);
        await tester.tap(
          find.byKey(const ValueKey<String>('passport_logout_tile')),
        );
        await _boundedSettle(tester);
        await tester.tap(
          find.byKey(const ValueKey<String>('logout_dialog_confirm_btn')),
        );
        await _boundedSettle(tester);
        expect(fakeAuth.logoutCalls, 1);
        expect(find.text('Welcome Route'), findsOneWidget);
      },
    );
  });

  group('POLISH-02 — Bulletproof Android Back & Login Email Prefill', () {
    testWidgets(
      'LoginScreen pre-fills initialEmail and pressing Back returns cleanly to WelcomeScreen',
      (tester) async {
        final backing = _InMemoryFlutterSecureStorage();
        final secureStorage = SecureStorage(storage: backing);
        final router = GoRouter(
          initialLocation: '/login?email=hamza%40armsphere.pk',
          routes: [
            GoRoute(
              path: '/welcome',
              builder: (_, __) => const WelcomeScreen(),
            ),
            GoRoute(
              path: '/login',
              builder: (_, state) => LoginScreen(
                initialEmail: state.uri.queryParameters['email'],
              ),
            ),
            GoRoute(
              path: '/register',
              builder: (_, __) => const RegisterScreen(),
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              secureStorageProvider.overrideWithValue(secureStorage),
            ],
            child: MaterialApp.router(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Verify email is pre-filled cleanly.
        expect(
          find.text('hamza@armsphere.pk'),
          findsOneWidget,
          reason:
              'visible texts: ${_visibleTexts(tester)}',
        );

        // Simulate the Android system back gesture: this dispatches through
        // the router's back handling (PopScope on LoginScreen) exactly like
        // the hardware back button, without depending on where the PopScope
        // widget sits in the element tree.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        // Must land cleanly on WelcomeScreen instead of exiting the app.
        expect(find.byType(WelcomeScreen), findsOneWidget);

        // First Back on WelcomeScreen root shows double-back snackbar (no exit).
        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(
          find.text('Press back again to exit ArmSphere'),
          findsOneWidget,
        );
      },
    );
  });

  group('POLISH-02 — Independent Per-Tab Scroll Memory (Zero Reset & Zero Bleed)', () {
    testWidgets(
      'Dedicated per-tab ScrollControllers isolate offsets across tabs and re-tapping active tab scrolls only that tab to top',
      (tester) async {
        final router = GoRouter(
          initialLocation: '/home',
          routes: [
            StatefulShellRoute.indexedStack(
              builder: (context, state, shell) => MainShellScreen(
                navigationShell: shell,
                isAdminModeOverride: false,
                activeRole: 'ATHLETE',
              ),
              branches: [
                StatefulShellBranch(
                  routes: [
                    GoRoute(
                      path: '/home',
                      builder: (context, _) => _TestTabScrollPage(
                        tabIndex: 0,
                        storageKey: 'arena_tab_scroll',
                        prefix: 'Arena Item',
                      ),
                    ),
                  ],
                ),
                StatefulShellBranch(
                  routes: [
                    GoRoute(
                      path: '/discover',
                      builder: (context, _) => _TestTabScrollPage(
                        tabIndex: 1,
                        storageKey: 'discover_tab_scroll',
                        prefix: 'Discover Item',
                      ),
                    ),
                  ],
                ),
                StatefulShellBranch(
                  routes: [
                    GoRoute(
                      path: '/tournaments',
                      builder: (context, _) => _TestTabScrollPage(
                        tabIndex: 2,
                        storageKey: 'events_tab_scroll',
                        prefix: 'Event Item',
                      ),
                    ),
                  ],
                ),
                StatefulShellBranch(
                  routes: [
                    GoRoute(
                      path: '/community/feed',
                      builder: (context, _) => _TestTabScrollPage(
                        tabIndex: 3,
                        storageKey: 'community_tab_scroll',
                        prefix: 'Community Item',
                      ),
                    ),
                  ],
                ),
                StatefulShellBranch(
                  routes: [
                    GoRoute(
                      path: '/athlete/profile',
                      builder: (context, _) => _TestTabScrollPage(
                        tabIndex: 4,
                        storageKey: 'passport_tab_scroll',
                        prefix: 'Passport Item',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp.router(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
              routerConfig: router,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Scroll Arena (Tab 0) down to 300px.
        final arenaCtx = tester.element(find.text('Arena Item 0'));
        final arenaController = MainShellScope.scrollControllerForTab(arenaCtx, 0)!;
        arenaController.jumpTo(300.0);
        await tester.pumpAndSettle();
        expect(arenaController.offset, 300.0);

        // 2. Switch to Events (Tab 2) -> Events must start at 0.0 (ZERO bleed!).
        await tester.tap(find.text('Events'));
        await tester.pumpAndSettle();
        final eventsCtx = tester.element(find.text('Event Item 0'));
        final eventsController = MainShellScope.scrollControllerForTab(eventsCtx, 2)!;
        expect(eventsController.offset, 0.0);
        expect(arenaController.offset, 300.0);

        // 3. Scroll Events (Tab 2) to 220px.
        eventsController.jumpTo(220.0);
        await tester.pumpAndSettle();
        expect(eventsController.offset, 220.0);

        // 4. Press Android Back on Events tab root -> switches to Arena (Tab 0)
        //    preserving BOTH Arena's 300px AND Events' 220px!
        //    (System back is dispatched through the router's back handling —
        //    the shell's PopScope — exactly like the hardware back button.)
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(arenaController.offset, 300.0);
        expect(eventsController.offset, 220.0);

        // 5. Re-tap ALREADY-ACTIVE Arena tab -> scrolls ONLY Arena smoothly to 0.0,
        //    while Events stays untouched at 220.0!
        await tester.tap(find.text('Arena'));
        await tester.pumpAndSettle();
        expect(arenaController.offset, 0.0);
        expect(eventsController.offset, 220.0);

        // 6. First Back press at Arena root -> shows double-back toast, does NOT exit.
        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(
          find.text('Press back again to exit ArmSphere'),
          findsOneWidget,
        );
      },
    );
  });
}

class _TestTabScrollPage extends StatelessWidget {
  final int tabIndex;
  final String storageKey;
  final String prefix;

  const _TestTabScrollPage({
    required this.tabIndex,
    required this.storageKey,
    required this.prefix,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: ListView.builder(
        key: PageStorageKey<String>(storageKey),
        controller: MainShellScope.scrollControllerForTab(context, tabIndex),
        itemCount: 40,
        itemBuilder: (_, index) => SizedBox(
          height: 60,
          child: Center(child: Text('$prefix $index')),
        ),
      ),
    );
  }
}
