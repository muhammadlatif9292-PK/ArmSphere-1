import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:local_auth/error_codes.dart' as auth_error;
import 'package:local_auth/local_auth.dart';
import 'package:mocktail/mocktail.dart';

import 'package:mobile/core/providers/biometric_provider.dart';
import 'package:mobile/core/providers/dependency_providers.dart';
import 'package:mobile/core/security/biometric_lock_controller.dart';
import 'package:mobile/core/security/high_stakes_action_guard.dart';
import 'package:mobile/core/storage/secure_storage.dart';
import 'package:mobile/core/widgets/biometric_lock_gate.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';

class _MockLocalAuth extends Mock implements LocalAuthentication {}

class _FakeAuthOptions extends Fake implements AuthenticationOptions {}

class _MockKeystoreBridge extends Mock implements BiometricKeystoreBridge {}

class _MockFlutterSecureStorage extends Mock implements FlutterSecureStorage {}

/// In-memory [FlutterSecureStorage] mock harness that can inject scoped
/// read/write failures and tracks whether `deleteAll()` was EVER called.
/// Uses mocktail stubs so it stays decoupled from optional platform-parameter
/// signatures across `flutter_secure_storage` releases.
class _FaultInjectableFlutterSecureStorage {
  final _MockFlutterSecureStorage storage = _MockFlutterSecureStorage();
  final Map<String, String> store = {};
  final Set<String> failReadsForKeys = {};
  final Set<String> failWritesForKeys = {};
  bool deleteAllCalled = false;

  _FaultInjectableFlutterSecureStorage() {
    when(() => storage.read(key: any(named: 'key'))).thenAnswer((inv) async {
      final key = inv.namedArguments[#key] as String;
      if (failReadsForKeys.contains(key) || failReadsForKeys.contains('*')) {
        throw PlatformException(
          code: 'BadPaddingException',
          message: 'Simulated keystore decryption failure on $key',
        );
      }
      return store[key];
    });

    when(() => storage.write(
          key: any(named: 'key'),
          value: any(named: 'value'),
        )).thenAnswer((inv) async {
      final key = inv.namedArguments[#key] as String;
      final value = inv.namedArguments[#value] as String?;
      if (failWritesForKeys.contains(key) || failWritesForKeys.contains('*')) {
        throw PlatformException(
          code: 'WriteFailed',
          message: 'Simulated write error on $key',
        );
      }
      if (value == null) {
        store.remove(key);
      } else {
        store[key] = value;
      }
    });

    when(() => storage.delete(key: any(named: 'key'))).thenAnswer((inv) async {
      final key = inv.namedArguments[#key] as String;
      store.remove(key);
    });

    when(() => storage.deleteAll()).thenAnswer((_) async {
      deleteAllCalled = true;
      store.clear();
    });
  }
}

/// Controllable [AuthNotifier] test harness supporting restored vs interactive
/// sessions, real password validation simulation, logout, and account switch.
class _TestAuthNotifier extends StateNotifier<AuthState>
    implements AuthNotifier {
  final SecureStorage secureStorage;
  final Map<String, String> validPasswords;
  int logoutCount = 0;
  int reauthAttempts = 0;

  _TestAuthNotifier({
    required AuthState initialState,
    required this.secureStorage,
    this.validPasswords = const {
      'user_a@armsphere.pk': 'CorrectPassA!',
      'user_b@armsphere.pk': 'CorrectPassB!',
    },
  }) : super(initialState);

  void emitState(AuthState next) => state = next;

  @override
  Future<void> reauthenticateLockedSession(String password) async {
    reauthAttempts++;
    final email = state.userProfile?['email']?.toString() ?? '';
    final expected = validPasswords[email];
    if (expected == null || password != expected) {
      throw Exception('Invalid account password.');
    }
    state = state.copyWith(sessionOrigin: SessionOrigin.interactive);
  }

  @override
  Future<void> verifyCurrentAccountPassword(String password) =>
      reauthenticateLockedSession(password);

  @override
  Future<void> logout() async {
    logoutCount++;
    final uid = resolveAuthenticatedUserId(state);
    await secureStorage.clearSession();
    if (uid != null) {
      await secureStorage.clearAppLockRuntimeStateForUser(uid);
    }
    state = AuthState(status: AuthStatus.unauthenticated);
  }

  @override
  Future<void> switchAccount() => logout();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    registerFallbackValue(_FakeAuthOptions());
  });

  late _FaultInjectableFlutterSecureStorage rawStorage;
  late SecureStorage secureStorage;
  late _MockLocalAuth mockLocalAuth;
  late _MockKeystoreBridge mockKeystoreBridge;
  late BiometricService biometricService;
  late DateTime fakeNow;

  void stubBiometricsAvailable({bool authSucceeds = true}) {
    when(() => mockLocalAuth.isDeviceSupported()).thenAnswer((_) async => true);
    when(() => mockLocalAuth.canCheckBiometrics).thenAnswer((_) async => true);
    when(() => mockLocalAuth.getAvailableBiometrics())
        .thenAnswer((_) async => [BiometricType.fingerprint]);
    when(() => mockLocalAuth.authenticate(
          localizedReason: any(named: 'localizedReason'),
          options: any(named: 'options'),
        )).thenAnswer((_) async => authSucceeds);
  }

  setUp(() {
    rawStorage = _FaultInjectableFlutterSecureStorage();
    secureStorage = SecureStorage(storage: rawStorage.storage);
    mockLocalAuth = _MockLocalAuth();
    mockKeystoreBridge = _MockKeystoreBridge();
    fakeNow = DateTime(2026, 12, 9, 12, 0, 0);

    when(() => mockKeystoreBridge.provisionEnrollmentKey(any()))
        .thenAnswer((_) async => KeystoreEnrollmentStatus.valid);
    when(() => mockKeystoreBridge.verifyEnrollmentKey(any()))
        .thenAnswer((_) async => KeystoreEnrollmentStatus.valid);
    when(() => mockKeystoreBridge.deleteEnrollmentKey(any()))
        .thenAnswer((_) async => true);

    biometricService = BiometricService(
      localAuth: mockLocalAuth,
      secureStorage: secureStorage,
      keystoreBridge: mockKeystoreBridge,
      isWebOverride: false,
    );
  });

  // =========================================================================
  // 1. SecureStorage non-destructive error resilience (Scenario 11)
  // =========================================================================
  group('SecureStorage - Non-Destructive Failure Isolation', () {
    test(
        'failed biometric preference read NEVER calls deleteAll() or destroys tokens/Hive key',
        () async {
      await secureStorage.setAccessToken('acc_tok_123');
      await secureStorage.setRefreshToken('ref_tok_456');
      await secureStorage.setSessionUserData('{"id":"user_a"}');
      await secureStorage.setHiveEncryptionKey('hive_secret_b64');
      await secureStorage.setBiometricsEnabledForUser('user_a', true);

      rawStorage.failReadsForKeys.add('biometrics_enabled_v2::user_a');

      final prefRes =
          await secureStorage.readBiometricsEnabledForUser('user_a');
      expect(prefRes.hasError, isTrue);
      expect(rawStorage.deleteAllCalled, isFalse);

      // Every unrelated credential remains intact
      expect(await secureStorage.getAccessToken(), equals('acc_tok_123'));
      expect(await secureStorage.getRefreshToken(), equals('ref_tok_456'));
      expect(await secureStorage.getSessionUserData(),
          equals('{"id":"user_a"}'));
      expect(
          await secureStorage.getHiveEncryptionKey(), equals('hive_secret_b64'));
    });

    test('failed biometric preference write NEVER calls deleteAll()', () async {
      await secureStorage.setRefreshToken('ref_tok_keep');
      await secureStorage.setHiveEncryptionKey('hive_key_keep');

      rawStorage.failWritesForKeys.add('biometrics_enabled_v2::user_a');

      final writeRes =
          await secureStorage.setBiometricsEnabledForUser('user_a', true);
      expect(writeRes.hasError, isTrue);
      expect(rawStorage.deleteAllCalled, isFalse);
      expect(await secureStorage.getRefreshToken(), equals('ref_tok_keep'));
      expect(
          await secureStorage.getHiveEncryptionKey(), equals('hive_key_keep'));
    });

    test(
        'clearSession deletes only session keys and preserves Hive key & per-user preferences',
        () async {
      await secureStorage.setAccessToken('acc');
      await secureStorage.setRefreshToken('ref');
      await secureStorage.setSessionUserData('{"id":"user_a"}');
      await secureStorage.setHiveEncryptionKey('hive_key');
      await secureStorage.setBiometricsEnabledForUser('user_a', true);

      await secureStorage.clearSession();

      expect(rawStorage.deleteAllCalled, isFalse);
      expect(await secureStorage.getAccessToken(), isNull);
      expect(await secureStorage.getRefreshToken(), isNull);
      expect(await secureStorage.getSessionUserData(), isNull);
      expect(await secureStorage.getHiveEncryptionKey(), equals('hive_key'));
      expect(
        (await secureStorage.readBiometricsEnabledForUser('user_a')).value,
        isTrue,
      );
    });
  });

  // =========================================================================
  // 2. App Lock Lifecycle: Enabled/Disabled, First Launch, Cold Start,
  //    Background Grace Period (<30s vs >=30s), Cancel, Lockout, Recovery,
  //    Account Isolation, Logout/Switch, and Deep-Link Protection
  //    (Scenarios 1-10, 12, 14)
  // =========================================================================
  group('BiometricLockGate & Controller - Full Lifecycle Enforcement', () {
    testWidgets(
        'App Lock disabled: cold start unlocks immediately without prompting biometrics',
        (tester) async {
      stubBiometricsAvailable(authSucceeds: true);
      final authNotifier = _TestAuthNotifier(
        secureStorage: secureStorage,
        initialState: AuthState(
          status: AuthStatus.authenticated,
          sessionOrigin: SessionOrigin.restored,
          userProfile: {
            'id': 'user_a',
            'displayName': 'Athlete A',
            'email': 'user_a@armsphere.pk',
          },
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            secureStorageProvider.overrideWithValue(secureStorage),
            biometricServiceProvider.overrideWithValue(biometricService),
            biometricLockClockProvider.overrideWithValue(() => fakeNow),
            authProvider.overrideWith((ref) => authNotifier),
          ],
          child: const MaterialApp(
            home: BiometricLockGate(
              child: Scaffold(body: Text('PRIVATE_DASHBOARD_CONTENT')),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('biometric_lock_screen')), findsNothing);
      expect(find.text('PRIVATE_DASHBOARD_CONTENT'), findsOneWidget);
      verifyNever(() => mockLocalAuth.authenticate(
            localizedReason: any(named: 'localizedReason'),
            options: any(named: 'options'),
          ));
    });

    testWidgets(
        'First launch after interactive login: remains unlocked without redundant prompt',
        (tester) async {
      stubBiometricsAvailable(authSucceeds: true);
      await secureStorage.setBiometricsEnabledForUser('user_a', true);

      final authNotifier = _TestAuthNotifier(
        secureStorage: secureStorage,
        initialState: AuthState(status: AuthStatus.unauthenticated),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            secureStorageProvider.overrideWithValue(secureStorage),
            biometricServiceProvider.overrideWithValue(biometricService),
            biometricLockClockProvider.overrideWithValue(() => fakeNow),
            authProvider.overrideWith((ref) => authNotifier),
          ],
          child: const MaterialApp(
            home: BiometricLockGate(
              child: Scaffold(body: Text('PRIVATE_DASHBOARD_CONTENT')),
            ),
          ),
        ),
      );

      // User logs in interactively with email + password
      authNotifier.emitState(
        AuthState(
          status: AuthStatus.authenticated,
          sessionOrigin: SessionOrigin.interactive,
          userProfile: {
            'id': 'user_a',
            'displayName': 'Athlete A',
            'email': 'user_a@armsphere.pk',
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('biometric_lock_screen')), findsNothing);
      expect(find.text('PRIVATE_DASHBOARD_CONTENT'), findsOneWidget);
      verifyNever(() => mockLocalAuth.authenticate(
            localizedReason: any(named: 'localizedReason'),
            options: any(named: 'options'),
          ));
    });

    testWidgets(
        'Cold start with App Lock enabled blocks private dashboard BEFORE rendering (zero-frame leak) and releases only after biometric success',
        (tester) async {
      final authCompleter = Completer<bool>();
      when(() => mockLocalAuth.isDeviceSupported())
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.canCheckBiometrics)
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.getAvailableBiometrics())
          .thenAnswer((_) async => [BiometricType.fingerprint]);
      when(() => mockLocalAuth.authenticate(
            localizedReason: any(named: 'localizedReason'),
            options: any(named: 'options'),
          )).thenAnswer((_) => authCompleter.future);

      await secureStorage.setBiometricsEnabledForUser('user_a', true);

      final authNotifier = _TestAuthNotifier(
        secureStorage: secureStorage,
        initialState: AuthState(
          status: AuthStatus.authenticated,
          sessionOrigin: SessionOrigin.restored,
          userProfile: {
            'id': 'user_a',
            'displayName': 'Athlete A',
            'email': 'user_a@armsphere.pk',
          },
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            secureStorageProvider.overrideWithValue(secureStorage),
            biometricServiceProvider.overrideWithValue(biometricService),
            biometricLockClockProvider.overrideWithValue(() => fakeNow),
            authProvider.overrideWith((ref) => authNotifier),
          ],
          child: const MaterialApp(
            home: BiometricLockGate(
              child: Scaffold(body: Text('PRIVATE_DASHBOARD_CONTENT')),
            ),
          ),
        ),
      );

      // Frame 1 (synchronous checking shield): private dashboard MUST be Offstage!
      expect(
        find.byKey(const ValueKey('biometric_lock_checking_shield')),
        findsOneWidget,
      );
      expect(find.text('PRIVATE_DASHBOARD_CONTENT'), findsNothing);

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Lock screen is displayed while biometric prompt is pending; dashboard still offstage
      expect(
        find.byKey(const ValueKey('biometric_lock_screen')),
        findsOneWidget,
      );
      expect(find.text('PRIVATE_DASHBOARD_CONTENT'), findsNothing);

      // Complete native biometric verification
      authCompleter.complete(true);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('biometric_lock_screen')), findsNothing);
      expect(find.text('PRIVATE_DASHBOARD_CONTENT'), findsOneWidget);
    });

    testWidgets(
        'Background duration: 29s stays unlocked, 30s engages lock and prompts once',
        (tester) async {
      stubBiometricsAvailable(authSucceeds: false);
      await secureStorage.setBiometricsEnabledForUser('user_a', true);

      final authNotifier = _TestAuthNotifier(
        secureStorage: secureStorage,
        initialState: AuthState(
          status: AuthStatus.authenticated,
          sessionOrigin: SessionOrigin.interactive,
          userProfile: {
            'id': 'user_a',
            'displayName': 'Athlete A',
            'email': 'user_a@armsphere.pk',
          },
        ),
      );

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            secureStorageProvider.overrideWithValue(secureStorage),
            biometricServiceProvider.overrideWithValue(biometricService),
            biometricLockClockProvider.overrideWithValue(() => fakeNow),
            authProvider.overrideWith((ref) => authNotifier),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              return const MaterialApp(
                home: BiometricLockGate(
                  child: Scaffold(body: Text('PRIVATE_DASHBOARD_CONTENT')),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('PRIVATE_DASHBOARD_CONTENT'), findsOneWidget);

      final controller =
          container.read(biometricLockControllerProvider.notifier);

      // Background for 29 seconds (below 30s grace period) -> stays unlocked!
      await controller.onAppLifecycleStateChanged(AppLifecycleState.paused);
      fakeNow = fakeNow.add(const Duration(seconds: 29));
      await controller.onAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('biometric_lock_screen')), findsNothing);
      expect(find.text('PRIVATE_DASHBOARD_CONTENT'), findsOneWidget);

      // Background for 31 seconds (>= 30s grace period) -> locks and prompts once!
      await controller.onAppLifecycleStateChanged(AppLifecycleState.paused);
      fakeNow = fakeNow.add(const Duration(seconds: 31));
      await controller.onAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('biometric_lock_screen')),
        findsOneWidget,
      );
      expect(find.text('PRIVATE_DASHBOARD_CONTENT'), findsNothing);
      verify(() => mockLocalAuth.authenticate(
            localizedReason: any(named: 'localizedReason'),
            options: any(named: 'options'),
          )).called(1);
    });

    testWidgets(
        'Canceled auth, temporary/permanent lockout, and genuine password recovery fallback',
        (tester) async {
      await secureStorage.setBiometricsEnabledForUser('user_a', true);
      when(() => mockLocalAuth.isDeviceSupported())
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.canCheckBiometrics)
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.getAvailableBiometrics())
          .thenAnswer((_) async => [BiometricType.fingerprint]);

      // First attempt: user cancels prompt
      when(() => mockLocalAuth.authenticate(
            localizedReason: any(named: 'localizedReason'),
            options: any(named: 'options'),
          )).thenAnswer((_) async => false);

      final authNotifier = _TestAuthNotifier(
        secureStorage: secureStorage,
        initialState: AuthState(
          status: AuthStatus.authenticated,
          sessionOrigin: SessionOrigin.restored,
          userProfile: {
            'id': 'user_a',
            'displayName': 'Athlete A',
            'email': 'user_a@armsphere.pk',
          },
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            secureStorageProvider.overrideWithValue(secureStorage),
            biometricServiceProvider.overrideWithValue(biometricService),
            biometricLockClockProvider.overrideWithValue(() => fakeNow),
            authProvider.overrideWith((ref) => authNotifier),
          ],
          child: const MaterialApp(
            home: BiometricLockGate(
              child: Scaffold(body: Text('PRIVATE_DASHBOARD_CONTENT')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Still locked after cancel
      expect(
          find.byKey(const ValueKey('biometric_lock_screen')), findsOneWidget);
      expect(find.text('PRIVATE_DASHBOARD_CONTENT'), findsNothing);

      // Next attempt: temporary lockout
      when(() => mockLocalAuth.authenticate(
            localizedReason: any(named: 'localizedReason'),
            options: any(named: 'options'),
          )).thenThrow(PlatformException(
          code: auth_error.lockedOut, message: 'Too many attempts'));

      await tester
          .tap(find.byKey(const ValueKey('biometric_unlock_primary_btn')));
      await tester.pumpAndSettle();

      expect(
          find.byKey(const ValueKey('biometric_lock_status_banner')),
          findsOneWidget);
      // Password recovery input is automatically revealed on lockout
      expect(
        find.byKey(const ValueKey('biometric_recovery_password_input')),
        findsOneWidget,
      );

      // Wrong password MUST NOT unlock or reveal private session
      await tester.enterText(
        find.byKey(const ValueKey('biometric_recovery_password_input')),
        'WrongPassword!',
      );
      await tester
          .tap(find.byKey(const ValueKey('biometric_recovery_submit_btn')));
      await tester.pumpAndSettle();

      expect(
          find.byKey(const ValueKey('biometric_lock_screen')), findsOneWidget);
      expect(find.text('PRIVATE_DASHBOARD_CONTENT'), findsNothing);
      expect(find.textContaining('Invalid account password'), findsOneWidget);

      // Correct password genuinely re-authenticates and releases lock
      await tester.enterText(
        find.byKey(const ValueKey('biometric_recovery_password_input')),
        'CorrectPassA!',
      );
      await tester
          .tap(find.byKey(const ValueKey('biometric_recovery_submit_btn')));
      await tester.pumpAndSettle();

      expect(authNotifier.reauthAttempts, equals(2));
      expect(find.byKey(const ValueKey('biometric_lock_screen')), findsNothing);
      expect(find.text('PRIVATE_DASHBOARD_CONTENT'), findsOneWidget);
    });

    testWidgets(
        'User A / User B account isolation across logout and account switching',
        (tester) async {
      stubBiometricsAvailable(authSucceeds: true);

      // User A enables App Lock
      final enableRes = await biometricService.setBiometricsEnabledForUser(
        true,
        userId: 'user_a',
      );
      expect(enableRes.success, isTrue);

      final authNotifier = _TestAuthNotifier(
        secureStorage: secureStorage,
        initialState: AuthState(
          status: AuthStatus.authenticated,
          sessionOrigin: SessionOrigin.interactive,
          userProfile: {
            'id': 'user_a',
            'email': 'user_a@armsphere.pk',
          },
        ),
      );

      final container = ProviderContainer(
        overrides: [
          secureStorageProvider.overrideWithValue(secureStorage),
          biometricServiceProvider.overrideWithValue(biometricService),
          biometricLockClockProvider.overrideWithValue(() => fakeNow),
          authProvider.overrideWith((ref) => authNotifier),
        ],
      );
      addTearDown(container.dispose);

      // Verify User A sees enabled == true
      await container.read(biometricEnabledProvider.notifier).refresh();
      expect(container.read(biometricEnabledProvider).value, isTrue);

      // User A logs out
      await authNotifier.logout();
      expect(container.read(biometricLockControllerProvider).phase,
          equals(BiometricLockPhase.unlocked));

      // User B signs in (cold-start restored simulation) -> MUST NOT inherit User A's App Lock!
      authNotifier.emitState(
        AuthState(
          status: AuthStatus.authenticated,
          sessionOrigin: SessionOrigin.restored,
          userProfile: {
            'id': 'user_b',
            'email': 'user_b@armsphere.pk',
          },
        ),
      );
      await tester.pump(const Duration(milliseconds: 20));
      await container.read(biometricEnabledProvider.notifier).refresh();

      expect(container.read(biometricEnabledProvider).value, isFalse);
      expect(
        container.read(biometricLockControllerProvider).phase,
        equals(BiometricLockPhase.unlocked),
      );

      // User B switches account and User A returns -> User A's preference is restored!
      await authNotifier.switchAccount();
      authNotifier.emitState(
        AuthState(
          status: AuthStatus.authenticated,
          sessionOrigin: SessionOrigin.interactive,
          userProfile: {
            'id': 'user_a',
            'email': 'user_a@armsphere.pk',
          },
        ),
      );
      await container.read(biometricEnabledProvider.notifier).refresh();
      expect(container.read(biometricEnabledProvider).value, isTrue);

      // The logout() state change schedules a riverpod provider-refresh
      // vsync timer (duration 0); flush it so the test ends with no pending
      // fake-async timers. pump() with a null duration only draws a frame
      // and never elapses fake time, so an explicit duration is required.
      await tester.pump(const Duration(milliseconds: 10));
      await tester.pump(const Duration(milliseconds: 10));
    });

    testWidgets(
        'Deep-link route while locked is completely hidden until unlocked, then revealed intact',
        (tester) async {
      final authCompleter = Completer<bool>();
      when(() => mockLocalAuth.isDeviceSupported())
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.canCheckBiometrics)
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.getAvailableBiometrics())
          .thenAnswer((_) async => [BiometricType.fingerprint]);
      when(() => mockLocalAuth.authenticate(
            localizedReason: any(named: 'localizedReason'),
            options: any(named: 'options'),
          )).thenAnswer((_) => authCompleter.future);

      await secureStorage.setBiometricsEnabledForUser('user_a', true);

      final authNotifier = _TestAuthNotifier(
        secureStorage: secureStorage,
        initialState: AuthState(
          status: AuthStatus.authenticated,
          sessionOrigin: SessionOrigin.restored,
          userProfile: {
            'id': 'user_a',
            'displayName': 'Athlete A',
            'email': 'user_a@armsphere.pk',
          },
        ),
      );

      final deepLinkRouter = GoRouter(
        initialLocation: '/tournament/championship-99',
        routes: [
          GoRoute(
            path: '/tournament/:id',
            builder: (context, state) => Scaffold(
              body: Text('DEEP_LINK_TOURNAMENT_${state.pathParameters['id']}'),
            ),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            secureStorageProvider.overrideWithValue(secureStorage),
            biometricServiceProvider.overrideWithValue(biometricService),
            biometricLockClockProvider.overrideWithValue(() => fakeNow),
            authProvider.overrideWith((ref) => authNotifier),
          ],
          child: MaterialApp.router(
            routerConfig: deepLinkRouter,
            builder: (context, child) =>
                BiometricLockGate(child: child ?? const SizedBox.shrink()),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Deep-linked screen is strictly hidden while locked
      expect(
          find.byKey(const ValueKey('biometric_lock_screen')), findsOneWidget);
      expect(find.text('DEEP_LINK_TOURNAMENT_championship-99'), findsNothing);

      // Unlock with biometrics -> deep-linked screen appears immediately intact!
      authCompleter.complete(true);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('biometric_lock_screen')), findsNothing);
      expect(
          find.text('DEEP_LINK_TOURNAMENT_championship-99'), findsOneWidget);
    });

    testWidgets(
        'SecureStorage read failure on cold start fails safely into locked password recovery without deleteAll()',
        (tester) async {
      await secureStorage.setAccessToken('keep_access');
      await secureStorage.setRefreshToken('keep_refresh');
      rawStorage.failReadsForKeys.add('biometrics_enabled_v2::user_a');

      final authNotifier = _TestAuthNotifier(
        secureStorage: secureStorage,
        initialState: AuthState(
          status: AuthStatus.authenticated,
          sessionOrigin: SessionOrigin.restored,
          userProfile: {
            'id': 'user_a',
            'displayName': 'Athlete A',
            'email': 'user_a@armsphere.pk',
          },
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            secureStorageProvider.overrideWithValue(secureStorage),
            biometricServiceProvider.overrideWithValue(biometricService),
            biometricLockClockProvider.overrideWithValue(() => fakeNow),
            authProvider.overrideWith((ref) => authNotifier),
          ],
          child: const MaterialApp(
            home: BiometricLockGate(
              child: Scaffold(body: Text('PRIVATE_DASHBOARD_CONTENT')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
          find.byKey(const ValueKey('biometric_lock_screen')), findsOneWidget);
      expect(find.text('PRIVATE_DASHBOARD_CONTENT'), findsNothing);
      expect(rawStorage.deleteAllCalled, isFalse);
      expect(await secureStorage.getRefreshToken(), equals('keep_refresh'));
    });
  });

  // =========================================================================
  // 3. Duplicate provider & stub cleanup verification (Scenario 12)
  // =========================================================================
  group('Consolidation - Single Canonical Provider & Removed Dead Stub', () {
    test('biometricServiceProvider is a single canonical Provider instance',
        () {
      final container = ProviderContainer(
        overrides: [
          secureStorageProvider.overrideWithValue(secureStorage),
        ],
      );
      addTearDown(container.dispose);

      final first = container.read(biometricServiceProvider);
      final second = container.read(biometricServiceProvider);
      expect(identical(first, second), isTrue);
    });

    test('dead local_auth_stub.dart is removed from the codebase', () {
      final stubFile = File('lib/core/platform/local_auth_stub.dart');
      expect(stubFile.existsSync(), isFalse);
    });
  });

  // =========================================================================
  // 4. High-Stakes Action Confirmation Guard (Scenario 13)
  // =========================================================================
  group('HighStakesActionGuard - Referee & Admin Action Protection', () {
    testWidgets(
        'biometric confirmation succeeds, cancel blocks action, and lockout falls back to real password verification',
        (tester) async {
      final authNotifier = _TestAuthNotifier(
        secureStorage: secureStorage,
        initialState: AuthState(
          status: AuthStatus.authenticated,
          sessionOrigin: SessionOrigin.interactive,
          userProfile: {
            'id': 'user_a',
            'email': 'user_a@armsphere.pk',
            'role': 'REFEREE',
          },
        ),
      );

      late BuildContext capturedContext;
      late WidgetRef capturedRef;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            secureStorageProvider.overrideWithValue(secureStorage),
            biometricServiceProvider.overrideWithValue(biometricService),
            authProvider.overrideWith((ref) => authNotifier),
          ],
          child: MaterialApp(
            home: Consumer(
              builder: (context, ref, _) {
                capturedContext = context;
                capturedRef = ref;
                return const Scaffold(body: Text('Referee Harness'));
              },
            ),
          ),
        ),
      );

      final guard = capturedRef.read(highStakesActionGuardProvider);

      // Case A: Biometric succeeds -> confirmed via biometric
      stubBiometricsAvailable(authSucceeds: true);
      final okResult = await guard.confirm(
        context: capturedContext,
        action: HighStakesActionType.refereeMatchSubmission,
        summary: 'Match #101 (3-1)',
      );
      expect(okResult.confirmed, isTrue);
      expect(okResult.method, equals(HighStakesVerificationMethod.biometric));

      // Case B: User cancels biometric prompt -> blocked cleanly
      stubBiometricsAvailable(authSucceeds: false);
      final cancelResult = await guard.confirm(
        context: capturedContext,
        action: HighStakesActionType.matchResultOverride48h,
        summary: 'Override Match #101',
      );
      expect(cancelResult.confirmed, isFalse);
      expect(cancelResult.biometricStatus, equals(BiometricAuthStatus.canceled));

      // Case C: Biometric locked out -> password dialog appears and genuinely verifies password
      when(() => mockLocalAuth.authenticate(
            localizedReason: any(named: 'localizedReason'),
            options: any(named: 'options'),
          )).thenThrow(PlatformException(
          code: auth_error.permanentlyLockedOut, message: 'Locked out'));

      final pendingFuture = guard.confirm(
        context: capturedContext,
        action: HighStakesActionType.officialDisputeResolution,
        summary: 'Overturn Match #101',
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('high_stakes_password_dialog')),
        findsOneWidget,
      );

      // Wrong password keeps dialog open and does not confirm
      await tester.enterText(
        find.byKey(const ValueKey('high_stakes_password_input')),
        'BadPass',
      );
      await tester
          .tap(find.byKey(const ValueKey('high_stakes_password_confirm_btn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('high_stakes_password_dialog')),
        findsOneWidget,
      );

      // Valid password confirms the high-stakes action
      await tester.enterText(
        find.byKey(const ValueKey('high_stakes_password_input')),
        'CorrectPassA!',
      );
      await tester
          .tap(find.byKey(const ValueKey('high_stakes_password_confirm_btn')));
      await tester.pumpAndSettle();

      final fallbackResult = await pendingFuture;
      expect(fallbackResult.confirmed, isTrue);
      expect(
        fallbackResult.method,
        equals(HighStakesVerificationMethod.accountPassword),
      );
    });
  });
}
