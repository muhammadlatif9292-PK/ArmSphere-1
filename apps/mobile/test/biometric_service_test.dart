import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth/error_codes.dart' as auth_error;
import 'package:mobile/core/security/biometric_keystore_bridge.dart';
import 'package:mobile/core/storage/secure_storage.dart';
import 'package:mobile/core/services/biometric_service.dart';

class MockLocalAuthentication extends Mock implements LocalAuthentication {}

class MockSecureStorage extends Mock implements SecureStorage {}

class MockBiometricKeystoreBridge extends Mock
    implements BiometricKeystoreBridge {}

class FakeAuthenticationOptions extends Fake implements AuthenticationOptions {}

void main() {
  const testUserId = 'user_athlete_01';

  late MockLocalAuthentication mockLocalAuth;
  late MockSecureStorage mockSecureStorage;
  late MockBiometricKeystoreBridge mockKeystoreBridge;
  late BiometricService biometricService;

  setUpAll(() {
    registerFallbackValue(FakeAuthenticationOptions());
  });

  setUp(() {
    mockLocalAuth = MockLocalAuthentication();
    mockSecureStorage = MockSecureStorage();
    mockKeystoreBridge = MockBiometricKeystoreBridge();

    when(() => mockKeystoreBridge.provisionEnrollmentKey(any()))
        .thenAnswer((_) async => KeystoreEnrollmentStatus.valid);
    when(() => mockKeystoreBridge.verifyEnrollmentKey(any()))
        .thenAnswer((_) async => KeystoreEnrollmentStatus.valid);
    when(() => mockKeystoreBridge.deleteEnrollmentKey(any()))
        .thenAnswer((_) async => true);

    when(() => mockSecureStorage.readAppLockKeyBoundForUser(any()))
        .thenAnswer((_) async => const SecureStorageResult<bool>.ok(false));
    when(() => mockSecureStorage.setAppLockKeyBoundForUser(any(), any()))
        .thenAnswer((_) async => const SecureStorageResult<void>.ok(null));
    when(() => mockSecureStorage.clearAppLockRuntimeStateForUser(any()))
        .thenAnswer((_) async {});

    biometricService = BiometricService(
      localAuth: mockLocalAuth,
      secureStorage: mockSecureStorage,
      keystoreBridge: mockKeystoreBridge,
      isWebOverride: false,
    );
  });

  group('BiometricService - Hardware & Enrollment Capability', () {
    test('returns unsupported when isDeviceSupported() returns false', () async {
      when(() => mockLocalAuth.isDeviceSupported())
          .thenAnswer((_) async => false);

      final capability = await biometricService.getCapability();
      expect(capability, equals(BiometricCapability.unsupported));
      verify(() => mockLocalAuth.isDeviceSupported()).called(1);
      verifyNever(() => mockLocalAuth.canCheckBiometrics);
    });

    test('returns unsupported when canCheckBiometrics returns false', () async {
      when(() => mockLocalAuth.isDeviceSupported())
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.canCheckBiometrics)
          .thenAnswer((_) async => false);

      final capability = await biometricService.getCapability();
      expect(capability, equals(BiometricCapability.unsupported));
    });

    test('returns notEnrolled when availableBiometrics is empty', () async {
      when(() => mockLocalAuth.isDeviceSupported())
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.canCheckBiometrics)
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.getAvailableBiometrics())
          .thenAnswer((_) async => []);

      final capability = await biometricService.getCapability();
      expect(capability, equals(BiometricCapability.notEnrolled));
    });

    test('returns available when biometrics are enrolled and supported',
        () async {
      when(() => mockLocalAuth.isDeviceSupported())
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.canCheckBiometrics)
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.getAvailableBiometrics()).thenAnswer(
          (_) async => [BiometricType.fingerprint, BiometricType.face]);

      final capability = await biometricService.getCapability();
      expect(capability, equals(BiometricCapability.available));
    });

    test('returns notEnrolled on PlatformException with notEnrolled code',
        () async {
      when(() => mockLocalAuth.isDeviceSupported())
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.canCheckBiometrics)
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.getAvailableBiometrics()).thenThrow(
          PlatformException(
              code: auth_error.notEnrolled,
              message: 'No fingerprints enrolled'));

      final capability = await biometricService.getCapability();
      expect(capability, equals(BiometricCapability.notEnrolled));
    });

    test('returns notEnrolled on PlatformException with passcodeNotSet code',
        () async {
      when(() => mockLocalAuth.isDeviceSupported())
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.canCheckBiometrics)
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.getAvailableBiometrics()).thenThrow(
          PlatformException(
              code: auth_error.passcodeNotSet, message: 'No passcode set'));

      final capability = await biometricService.getCapability();
      expect(capability, equals(BiometricCapability.notEnrolled));
    });

    test('safely returns unsupported on unexpected exception', () async {
      when(() => mockLocalAuth.isDeviceSupported())
          .thenThrow(Exception('Hardware sensor bus disconnected'));

      final capability = await biometricService.getCapability();
      expect(capability, equals(BiometricCapability.unsupported));
    });
  });

  group('BiometricService - Account-Scoped Preference & Availability State',
      () {
    test('isBiometricUnlockAvailable returns false if user disabled App Lock',
        () async {
      when(() => mockSecureStorage.readBiometricsEnabledForUser(testUserId))
          .thenAnswer((_) async => const SecureStorageResult<bool>.ok(false));

      final available =
          await biometricService.isBiometricUnlockAvailable(userId: testUserId);
      expect(available, isFalse);
      verifyNever(() => mockLocalAuth.isDeviceSupported());
    });

    test('isBiometricUnlockAvailable returns false if enabled but notEnrolled',
        () async {
      when(() => mockSecureStorage.readBiometricsEnabledForUser(testUserId))
          .thenAnswer((_) async => const SecureStorageResult<bool>.ok(true));
      when(() => mockLocalAuth.isDeviceSupported())
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.canCheckBiometrics)
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.getAvailableBiometrics())
          .thenAnswer((_) async => []);

      final available =
          await biometricService.isBiometricUnlockAvailable(userId: testUserId);
      expect(available, isFalse);
    });

    test('isBiometricUnlockAvailable returns true when enabled AND enrolled',
        () async {
      when(() => mockSecureStorage.readBiometricsEnabledForUser(testUserId))
          .thenAnswer((_) async => const SecureStorageResult<bool>.ok(true));
      when(() => mockLocalAuth.isDeviceSupported())
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.canCheckBiometrics)
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.getAvailableBiometrics())
          .thenAnswer((_) async => [BiometricType.fingerprint]);

      final available =
          await biometricService.isBiometricUnlockAvailable(userId: testUserId);
      expect(available, isTrue);
    });

    test('disabling App Lock clears preference and deletes Keystore binding',
        () async {
      when(() =>
              mockSecureStorage.setBiometricsEnabledForUser(testUserId, false))
          .thenAnswer((_) async => const SecureStorageResult<void>.ok(null));

      final result = await biometricService.setBiometricsEnabledForUser(
        false,
        userId: testUserId,
      );
      expect(result.success, isTrue);
      expect(result.enabled, isFalse);
      verify(() =>
              mockSecureStorage.setBiometricsEnabledForUser(testUserId, false))
          .called(1);
      verify(() => mockKeystoreBridge.deleteEnrollmentKey(testUserId))
          .called(1);
      verifyNever(() => mockLocalAuth.authenticate(
            localizedReason: any(named: 'localizedReason'),
            options: any(named: 'options'),
          ));
    });

    test('enabling App Lock returns unsupported when hardware is missing',
        () async {
      when(() => mockLocalAuth.isDeviceSupported())
          .thenAnswer((_) async => false);

      final result = await biometricService.setBiometricsEnabledForUser(
        true,
        userId: testUserId,
      );
      expect(result.success, isFalse);
      expect(result.authStatus, equals(BiometricAuthStatus.unsupported));
      verifyNever(() =>
          mockSecureStorage.setBiometricsEnabledForUser(testUserId, true));
    });

    test(
        'enabling App Lock verifies biometrics, binds Keystore key, and persists scoped preference',
        () async {
      when(() => mockLocalAuth.isDeviceSupported())
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.canCheckBiometrics)
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.getAvailableBiometrics())
          .thenAnswer((_) async => [BiometricType.fingerprint]);
      when(() => mockLocalAuth.authenticate(
            localizedReason: any(named: 'localizedReason'),
            options: any(named: 'options'),
          )).thenAnswer((_) async => true);
      when(() =>
              mockSecureStorage.setBiometricsEnabledForUser(testUserId, true))
          .thenAnswer((_) async => const SecureStorageResult<void>.ok(null));

      final result = await biometricService.setBiometricsEnabledForUser(
        true,
        userId: testUserId,
      );
      expect(result.success, isTrue);
      expect(result.enabled, isTrue);
      expect(result.enrollmentKeyBound, isTrue);
      verify(() => mockKeystoreBridge.provisionEnrollmentKey(testUserId))
          .called(1);
      verify(() =>
              mockSecureStorage.setBiometricsEnabledForUser(testUserId, true))
          .called(1);
    });

    test('enabling App Lock does NOT persist if user cancels prompt', () async {
      when(() => mockLocalAuth.isDeviceSupported())
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.canCheckBiometrics)
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.getAvailableBiometrics())
          .thenAnswer((_) async => [BiometricType.fingerprint]);
      when(() => mockLocalAuth.authenticate(
            localizedReason: any(named: 'localizedReason'),
            options: any(named: 'options'),
          )).thenAnswer((_) async => false);

      final result = await biometricService.setBiometricsEnabledForUser(
        true,
        userId: testUserId,
      );
      expect(result.success, isFalse);
      expect(result.authStatus, equals(BiometricAuthStatus.canceled));
      verifyNever(() =>
          mockSecureStorage.setBiometricsEnabledForUser(testUserId, true));
    });

    test('detects Keystore enrollment change when key was invalidated by OS',
        () async {
      when(() => mockSecureStorage.readAppLockKeyBoundForUser(testUserId))
          .thenAnswer((_) async => const SecureStorageResult<bool>.ok(true));
      when(() => mockKeystoreBridge.verifyEnrollmentKey(testUserId))
          .thenAnswer((_) async => KeystoreEnrollmentStatus.invalidated);

      final status = await biometricService.verifyEnrollmentIntegrity(
          userId: testUserId);
      expect(status, equals(KeystoreEnrollmentStatus.invalidated));
    });
  });

  group('BiometricService - Safe Authentication & Lockout Distinction', () {
    test('returns unsupported if device is unsupported without calling auth',
        () async {
      when(() => mockLocalAuth.isDeviceSupported())
          .thenAnswer((_) async => false);

      final result = await biometricService.authenticate(localizedReason: 'Test');
      expect(result.status, equals(BiometricAuthStatus.unsupported));
      expect(result.isSuccess, isFalse);
      verifyNever(() => mockLocalAuth.authenticate(
            localizedReason: any(named: 'localizedReason'),
            options: any(named: 'options'),
          ));
    });

    test('returns notEnrolled if no biometrics enrolled', () async {
      when(() => mockLocalAuth.isDeviceSupported())
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.canCheckBiometrics)
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.getAvailableBiometrics())
          .thenAnswer((_) async => []);

      final result = await biometricService.authenticate(localizedReason: 'Test');
      expect(result.status, equals(BiometricAuthStatus.notEnrolled));
      expect(result.isSuccess, isFalse);
    });

    test('returns success when biometric authentication matches', () async {
      when(() => mockLocalAuth.isDeviceSupported())
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.canCheckBiometrics)
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.getAvailableBiometrics())
          .thenAnswer((_) async => [BiometricType.fingerprint]);
      when(() => mockLocalAuth.authenticate(
            localizedReason: any(named: 'localizedReason'),
            options: any(named: 'options'),
          )).thenAnswer((_) async => true);

      final result = await biometricService.authenticate(localizedReason: 'Test');
      expect(result.status, equals(BiometricAuthStatus.success));
      expect(result.isSuccess, isTrue);
    });

    test('returns canceled when user dismisses prompt', () async {
      when(() => mockLocalAuth.isDeviceSupported())
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.canCheckBiometrics)
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.getAvailableBiometrics())
          .thenAnswer((_) async => [BiometricType.fingerprint]);
      when(() => mockLocalAuth.authenticate(
            localizedReason: any(named: 'localizedReason'),
            options: any(named: 'options'),
          )).thenAnswer((_) async => false);

      final result = await biometricService.authenticate(localizedReason: 'Test');
      expect(result.status, equals(BiometricAuthStatus.canceled));
      expect(result.isSuccess, isFalse);
    });

    test('distinguishes temporary lockedOut from permanentlyLockedOut',
        () async {
      when(() => mockLocalAuth.isDeviceSupported())
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.canCheckBiometrics)
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.getAvailableBiometrics())
          .thenAnswer((_) async => [BiometricType.fingerprint]);

      when(() => mockLocalAuth.authenticate(
            localizedReason: any(named: 'localizedReason'),
            options: any(named: 'options'),
          )).thenThrow(
          PlatformException(code: auth_error.lockedOut, message: 'Temporary'));

      final tempResult =
          await biometricService.authenticate(localizedReason: 'Test');
      expect(tempResult.status, equals(BiometricAuthStatus.lockedOut));
      expect(tempResult.isLockedOut, isTrue);

      when(() => mockLocalAuth.authenticate(
            localizedReason: any(named: 'localizedReason'),
            options: any(named: 'options'),
          )).thenThrow(PlatformException(
          code: auth_error.permanentlyLockedOut, message: 'Permanent'));

      final permResult =
          await biometricService.authenticate(localizedReason: 'Test');
      expect(
          permResult.status, equals(BiometricAuthStatus.permanentlyLockedOut));
      expect(permResult.isLockedOut, isTrue);
    });

    test('handles general PlatformException without crashing', () async {
      when(() => mockLocalAuth.isDeviceSupported())
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.canCheckBiometrics)
          .thenAnswer((_) async => true);
      when(() => mockLocalAuth.getAvailableBiometrics())
          .thenAnswer((_) async => [BiometricType.fingerprint]);
      when(() => mockLocalAuth.authenticate(
            localizedReason: any(named: 'localizedReason'),
            options: any(named: 'options'),
          )).thenThrow(PlatformException(
          code: 'HardwareError', message: 'Sensor communication error'));

      final result = await biometricService.authenticate(localizedReason: 'Test');
      expect(result.status, equals(BiometricAuthStatus.failed));
      expect(result.isSuccess, isFalse);
      expect(result.message, equals('Sensor communication error'));
    });
  });
}
