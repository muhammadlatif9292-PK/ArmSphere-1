import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mocktail/mocktail.dart';
import 'package:go_router/go_router.dart';

import 'package:mobile/core/storage/secure_storage.dart';
import 'package:mobile/core/storage/hive_storage.dart';
import 'package:mobile/core/api/repositories.dart';
import 'package:mobile/core/notifications/push_notification_manager.dart';
import 'package:mobile/core/api/differential_sync.dart';
import 'package:mobile/core/api/offline_sync.dart';
import 'package:mobile/core/providers/athlete_provider.dart';
import 'package:mobile/core/providers/dependency_providers.dart';
import 'package:mobile/core/providers/social_provider.dart';
import 'package:mobile/core/providers/state_providers.dart';
import 'package:mobile/core/providers/biometric_provider.dart';
import 'package:mobile/core/widgets/main_shell_screen.dart';
import 'package:mobile/features/athlete/screens/athlete_screens.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/verification/models/verification_models.dart';
import 'package:mobile/features/verification/providers/verification_provider.dart';

class MockAuthRepository extends Mock implements AuthRepository {}
class MockPushNotificationManager extends Mock implements PushNotificationManager {}
class MockDifferentialSyncManager extends Mock implements DifferentialSyncManager {}
class MockOfflineSyncManager extends Mock implements OfflineSyncManager {}

class FakeSecureStorage implements SecureStorage {
  final Map<String, String> data = {};

  @override
  Future<void> setAccessToken(String token) async => data['access_token'] = token;
  @override
  Future<String?> getAccessToken() async => data['access_token'];
  @override
  Future<void> setRefreshToken(String token) async => data['refresh_token'] = token;
  @override
  Future<String?> getRefreshToken() async => data['refresh_token'];
  @override
  Future<void> setSessionUserData(String jsonStr) async => data['session_user_data'] = jsonStr;
  @override
  Future<String?> getSessionUserData() async => data['session_user_data'];
  @override
  Future<void> clearSession() async {
    data.remove('access_token');
    data.remove('refresh_token');
    data.remove('session_user_data');
  }
  @override
  Future<void> clearAll() async => data.clear();
  @override
  Future<void> clearAppLockRuntimeStateForUser(String userId) async {}
  @override
  Future<void> clearAllAppLockStateForUser(String userId) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeHiveStorage implements HiveStorage {
  final Map<String, dynamic> cache = {};
  final Map<String, dynamic> themeEntitlements = {};

  @override
  Future<void> initialize() async {}
  @override
  Future<void> cacheData(String key, dynamic value) async => cache[key] = value;
  @override
  dynamic getCachedData(String key) => cache[key];
  @override
  Future<void> evictCache(String key) async => cache.remove(key);
  @override
  Future<void> evictByPrefix(String prefix) async {
    cache.removeWhere((key, _) => key.startsWith(prefix));
  }
  @override
  Future<void> clearAllCaches() async => cache.clear();
  @override
  Future<void> cacheThemeEntitlements(String userId, dynamic value) async =>
      themeEntitlements[userId] = value;
  @override
  dynamic getCachedThemeEntitlements(String userId) => themeEntitlements[userId];
  @override
  Future<void> evictThemeEntitlements(String userId) async =>
      themeEntitlements.remove(userId);
  @override
  Future<void> clearQueue() async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class MockBiometricEnabledNotifier extends StateNotifier<AsyncValue<bool>>
    implements BiometricEnabledNotifier {
  MockBiometricEnabledNotifier() : super(const AsyncValue.data(false));
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class ControlledLogoutNotifier extends StateNotifier<AuthState> implements AuthNotifier {
  final Completer<void> logoutCompleter;
  bool logoutCalled = false;
  bool logoutFinished = false;

  ControlledLogoutNotifier({required this.logoutCompleter})
      : super(AuthState(
          status: AuthStatus.authenticated,
          userProfile: {'id': 'user_1', 'role': 'ATHLETE'},
        ));

  @override
  Future<void> logout() async {
    logoutCalled = true;
    await logoutCompleter.future;
    logoutFinished = true;
    state = AuthState(status: AuthStatus.unauthenticated);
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeSecureStorage fakeSecureStorage;
  late FakeHiveStorage fakeHiveStorage;
  late MockAuthRepository mockAuthRepository;
  late MockPushNotificationManager mockPushNotificationManager;
  late MockDifferentialSyncManager mockDifferentialSyncManager;
  late MockOfflineSyncManager mockOfflineSyncManager;

  setUp(() {
    fakeSecureStorage = FakeSecureStorage();
    fakeHiveStorage = FakeHiveStorage();
    mockAuthRepository = MockAuthRepository();
    mockPushNotificationManager = MockPushNotificationManager();
    mockDifferentialSyncManager = MockDifferentialSyncManager();
    mockOfflineSyncManager = MockOfflineSyncManager();

    // Default clean setups
    when(() => mockPushNotificationManager.deregisterCurrentDevice())
        .thenAnswer((_) async {});
    when(() => mockDifferentialSyncManager.resetCache()).thenAnswer((_) async {});
    when(() => mockDifferentialSyncManager.dispose()).thenReturn(null);
    when(() => mockOfflineSyncManager.dispose()).thenReturn(null);
    when(() => mockAuthRepository.logout()).thenAnswer((_) async {});
    when(() => mockAuthRepository.deleteAccount()).thenAnswer((_) async {});
  });

  ProviderContainer createContainer() {
    return ProviderContainer(
      overrides: [
        secureStorageProvider.overrideWithValue(fakeSecureStorage),
        hiveStorageProvider.overrideWithValue(fakeHiveStorage),
        authRepositoryProvider.overrideWithValue(mockAuthRepository),
        pushNotificationManagerProvider.overrideWithValue(mockPushNotificationManager),
        differentialSyncManagerProvider.overrideWithValue(mockDifferentialSyncManager),
        offlineSyncManagerProvider.overrideWithValue(mockOfflineSyncManager),
      ],
    );
  }

  group('Auth Session Teardown - Unit & Failure Resilience Tests', () {
    test(
      'B, C, D: Secure storage and Hive cache are cleared even when FCM, sync, and server logout throw',
      () async {
        // Populate existing session credentials
        await fakeSecureStorage.setAccessToken('jwt.access.test_token');
        await fakeSecureStorage.setRefreshToken('jwt.refresh.test_token');
        await fakeSecureStorage.setSessionUserData('{"id":"athlete_1","role":"ATHLETE"}');
        await fakeHiveStorage.cacheData('auth_session_user', {'id': 'athlete_1', 'role': 'ATHLETE'});
        await fakeHiveStorage.cacheData('auth_role_intent', {'intent': 'athlete'});

        // Make upstream services throw errors
        when(() => mockPushNotificationManager.deregisterCurrentDevice())
            .thenThrow(Exception('FCM network failure or timeout'));
        when(() => mockDifferentialSyncManager.resetCache())
            .thenThrow(Exception('Sync cache reset I/O failure'));
        when(() => mockAuthRepository.logout())
            .thenThrow(Exception('Server 500 internal error'));

        final container = createContainer();

        // Trigger logout
        await container.read(authProvider.notifier).logout();

        // B & C: Assert that local credentials cannot survive the failure path
        expect(fakeSecureStorage.data.containsKey('access_token'), isFalse);
        expect(fakeSecureStorage.data.containsKey('refresh_token'), isFalse);
        expect(fakeSecureStorage.data.containsKey('session_user_data'), isFalse);
        expect(fakeHiveStorage.cache.containsKey('auth_session_user'), isFalse);
        expect(fakeHiveStorage.cache.containsKey('auth_role_intent'), isFalse);

        // D: Assert signed-out state is reached
        expect(container.read(authProvider).status, equals(AuthStatus.unauthenticated));
      },
    );

    test('E: Clean logout path clears all credentials and reaches unauthenticated state', () async {
      await fakeSecureStorage.setAccessToken('access_token_abc');
      await fakeSecureStorage.setRefreshToken('refresh_token_xyz');
      await fakeSecureStorage.setSessionUserData('{"id":"user_normal","role":"REFEREE"}');
      await fakeHiveStorage.cacheData('auth_session_user', {'id': 'user_normal', 'role': 'REFEREE'});
      await fakeHiveStorage.cacheData('auth_role_intent', {'intent': 'referee'});

      final container = createContainer();

      await container.read(authProvider.notifier).logout();

      expect(fakeSecureStorage.data.isEmpty, isTrue);
      expect(fakeHiveStorage.cache.isEmpty, isTrue);
      expect(container.read(authProvider).status, equals(AuthStatus.unauthenticated));
    });

    test('deleteAccount clears all local credentials even if server call throws', () async {
      await fakeSecureStorage.setAccessToken('access_token_del');
      await fakeSecureStorage.setRefreshToken('refresh_token_del');
      await fakeSecureStorage.setSessionUserData('{"id":"user_del","role":"ATHLETE"}');
      await fakeHiveStorage.cacheData('auth_session_user', {'id': 'user_del'});
      await fakeHiveStorage.cacheData('auth_role_intent', {'intent': 'athlete'});

      when(() => mockAuthRepository.deleteAccount()).thenThrow(Exception('Network timeout'));

      final container = createContainer();

      await container.read(authProvider.notifier).deleteAccount();

      expect(fakeSecureStorage.data.isEmpty, isTrue);
      expect(fakeHiveStorage.cache.isEmpty, isTrue);
      expect(container.read(authProvider).status, equals(AuthStatus.unauthenticated));
    });

    test('F: Account switch clears local_created_organizations, tournaments_list, and bumps authSessionScopeProvider', () async {
      await fakeHiveStorage.cacheData('local_created_organizations', [
        {'id': 'org_prev', 'name': 'Previous Account Org', 'ownerUserId': 'user_a'},
      ]);
      await fakeHiveStorage.cacheData('tournaments_list', [
        {'id': 'evt_prev', 'name': 'Previous Account Event', 'organizerId': 'user_a'},
      ]);
      await fakeHiveStorage.cacheData('local_my_registrations', [
        {'id': 'reg_prev', 'athleteId': 'user_a'},
      ]);
      await fakeHiveStorage.cacheData('event_detail_evt_prev', {'id': 'evt_prev'});

      final container = createContainer();
      final initialScope = container.read(authSessionScopeProvider);

      await container.read(authProvider.notifier).logout();

      expect(fakeHiveStorage.cache.containsKey('local_created_organizations'), isFalse);
      expect(fakeHiveStorage.cache.containsKey('tournaments_list'), isFalse);
      expect(fakeHiveStorage.cache.containsKey('local_my_registrations'), isFalse);
      expect(fakeHiveStorage.cache.containsKey('event_detail_evt_prev'), isFalse);
      expect(container.read(authSessionScopeProvider), isNot(equals(initialScope)));
    });
  });

  group('Auth Session Teardown - Navigation & Widget Awaiting Tests', () {
    testWidgets('A: Logout shows confirmation dialog and is awaited before navigation to /welcome occurs', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final completer = Completer<void>();
      final controlledNotifier = ControlledLogoutNotifier(logoutCompleter: completer);
      final navigatedRoutes = <String>[];

      const profile = <String, dynamic>{
        'id': 'user_1',
        'displayName': 'Athlete One',
        'role': 'ATHLETE',
      };
      final testRouter = GoRouter(
        initialLocation: '/passport',
        routes: [
          GoRoute(
            path: '/passport',
            builder: (context, state) => const MainShellScope(
              child: AthleteProfileScreen(),
            ),
          ),
          GoRoute(
            path: '/login',
            builder: (context, state) {
              navigatedRoutes.add('/login');
              return const Scaffold(body: Text('Login Screen'));
            },
          ),
          GoRoute(
            path: '/welcome',
            builder: (context, state) {
              navigatedRoutes.add('/welcome');
              return const Scaffold(body: Text('Welcome Screen'));
            },
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith((ref) => controlledNotifier),
            athleteProfileProvider.overrideWith(
              () => _FakeAthleteProfileNotifier(profile),
            ),
            verificationStatusProvider.overrideWith(
              (ref) async => VerificationStatusSummary.unverified(),
            ),
            myTeamsProvider.overrideWith(_FakeMyTeamsNotifier.new),
            biometricCapabilityProvider
                .overrideWith((ref) async => BiometricCapability.unsupported),
            biometricEnabledProvider
                .overrideWith((ref) => MockBiometricEnabledNotifier()),
          ],
          child: MaterialApp.router(
            routerConfig: testRouter,
          ),
        ),
      );

      await tester.pumpAndSettle();

      // Scroll to the relocated Log Out tile on Passport
      final logoutFinder =
          find.byKey(const ValueKey<String>('passport_logout_tile'));
      await tester.scrollUntilVisible(
        logoutFinder,
        280,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(logoutFinder, findsOneWidget);

      // Tap Log Out -> confirmation dialog appears; logout() NOT called yet.
      await tester.tap(logoutFinder);
      await tester.pumpAndSettle();
      expect(find.text('Log Out of ArmSphere?'), findsOneWidget);
      expect(controlledNotifier.logoutCalled, isFalse);

      // Confirm in the dialog -> logout() is triggered.
      await tester.tap(
        find.byKey(const ValueKey<String>('logout_dialog_confirm_btn')),
      );
      await tester.pump();

      // Verify logout() has been triggered
      expect(controlledNotifier.logoutCalled, isTrue);

      // Verify that while logout() is still in-flight (completer not completed),
      // navigation to /welcome has NOT completed yet!
      expect(controlledNotifier.logoutFinished, isFalse);
      expect(navigatedRoutes.contains('/welcome'), isFalse);

      // Now complete the logout operation and pump so the awaited logout()
      // resumes and the /welcome navigation frame is built.
      completer.complete();
      await tester.pump();
      await tester.pumpAndSettle();

      // Verify logout finished and navigation to /welcome succeeded
      expect(controlledNotifier.logoutFinished, isTrue);
      expect(navigatedRoutes.contains('/welcome'), isTrue);
    });
  });
}
