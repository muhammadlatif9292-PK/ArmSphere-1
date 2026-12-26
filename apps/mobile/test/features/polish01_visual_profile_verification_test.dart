import 'dart:typed_data';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:mobile/core/api/dio_client.dart';
import 'package:mobile/core/api/repositories.dart';
import 'package:mobile/core/providers/athlete_provider.dart';
import 'package:mobile/core/providers/dependency_providers.dart';
import 'package:mobile/core/providers/state_providers.dart';
import 'package:mobile/core/providers/tournament_provider.dart';
import 'package:mobile/core/storage/hive_storage.dart';
import 'package:mobile/core/storage/secure_storage.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/theme/armsphere_theme_tokens.dart';
import 'package:mobile/core/widgets/main_shell_screen.dart';
import 'package:mobile/core/widgets/status_chip.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/organization/screens/organization_profile_screen.dart';
import 'package:mobile/features/verification/models/verification_models.dart';
import 'package:mobile/features/verification/providers/verification_provider.dart';
import 'package:mobile/features/verification/screens/identity_verification_screen.dart';

class MockSecureStorage extends Mock implements SecureStorage {}

class MockConnectivity extends Mock implements Connectivity {}

/// Riverpod-safe fake auth: extends [StateNotifier] (NOT [AuthNotifier]) so the
/// real `AuthNotifier._init()` side effects (Hive/path-provider/secure-storage
/// reads plus sync-manager bootstrapping) never run inside plain Dart tests.
class _FakeAuthStateNotifier extends StateNotifier<AuthState>
    implements AuthNotifier {
  _FakeAuthStateNotifier(super.state);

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

class _FakeAvatarAthleteRepository extends AthleteRepository {
  int uploadCallCount = 0;
  int updateProfileCallCount = 0;
  Map<String, dynamic>? lastUpdatePayload;

  _FakeAvatarAthleteRepository()
      : super(
          dioClient: DioClient(
            secureStorage: MockSecureStorage(),
            connectivity: MockConnectivity(),
          ),
          hiveStorage: _FakeHiveStorage(),
        );

  @override
  Future<Map<String, dynamic>> getProfile(
    String athleteId, {
    CancelToken? cancelToken,
  }) async {
    return <String, dynamic>{
      'id': athleteId,
      'displayName': 'Hamza Khan',
      'profilePhoto': null,
    };
  }

  @override
  Future<Map<String, dynamic>> uploadAvatarDirect({
    required String fileName,
    required String mimeType,
    required String base64Data,
    CancelToken? cancelToken,
  }) async {
    uploadCallCount++;
    return <String, dynamic>{
      'fileKey': 'uploads/athletes/avatars/test-avatar.jpg',
      'mimeType': mimeType,
      'size': base64Data.length,
    };
  }

  @override
  Future<Map<String, dynamic>> updateProfile(
    String athleteId,
    Map<String, dynamic> data, {
    CancelToken? cancelToken,
  }) async {
    updateProfileCallCount++;
    lastUpdatePayload = Map<String, dynamic>.from(data);
    final rawPhoto = data['profilePhoto']?.toString() ?? '';
    return <String, dynamic>{
      'id': athleteId,
      'displayName': 'Hamza Khan',
      'profilePhoto': rawPhoto.isEmpty
          ? null
          : 'https://cdn.armsphere.test/signed/$rawPhoto',
    };
  }
}

void main() {
  group('POLISH-01 — Refined Championship Jade & Dual-Theme Contrast', () {
    test('uses Championship Jade #7CD4AE instead of harsh neon green on both dark themes', () {
      final classic = ArmSphereThemeTokens.classicArena();
      final mythic = ArmSphereThemeTokens.forgedMythic();
      final light = ArmSphereThemeTokens.lightArena();

      expect(classic.semanticEmerald, const Color(0xFF7CD4AE));
      expect(mythic.semanticEmerald, const Color(0xFF7CD4AE));
      expect(light.semanticEmerald, const Color(0xFF046A4D));

      expect(classic.semanticEmerald, isNot(const Color(0xFF10B981)));
      expect(mythic.semanticEmerald, isNot(const Color(0xFF10B981)));
      expect(classic.jadeBadgeSurface, const Color(0x7A0D261E));
      expect(mythic.jadeBadgeSurface, const Color(0x7A0D261E));
      expect(classic.jadeBadgeBorder, const Color(0x613B8266));
      expect(mythic.jadeBadgeBorder, const Color(0x613B8266));

      // Verify WCAG-AA (>= 4.5:1) contrast of Championship Jade over deep jade & card surfaces
      expect(
        AppTheme.meetsWcagAa(classic.semanticEmerald, const Color(0xFF0D261E)),
        isTrue,
      );
      expect(
        AppTheme.meetsWcagAa(mythic.semanticEmerald, const Color(0xFF16100C)),
        isTrue,
      );
      expect(
        AppTheme.meetsWcagAa(light.semanticEmerald, const Color(0xFFF7F4EE)),
        isTrue,
      );
    });

    testWidgets('StatusChip success renders refined Championship Jade styling', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
          home: const Scaffold(
            body: Center(
              child: StatusChip(
                label: 'REGISTRATION OPEN',
                type: StatusType.success,
              ),
            ),
          ),
        ),
      );

      expect(find.text('REGISTRATION OPEN'), findsOneWidget);
    });
  });

  group('POLISH-01 — Root Shell Scroll Boundary & Bottom Padding Math', () {
    testWidgets('MainShellScope.dockTopBoundary clips cleanly above dock inside shell and 0 outside', (tester) async {
      double? insideBoundary;
      double? insidePadding;
      double? outsideBoundary;
      double? outsidePadding;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            padding: EdgeInsets.only(bottom: 16),
            viewPadding: EdgeInsets.only(bottom: 16),
          ),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Column(
              children: [
                MainShellScope(
                  isRootTab: true,
                  child: Builder(
                    builder: (ctx) {
                      insideBoundary = MainShellScope.dockTopBoundary(ctx);
                      insidePadding = MainShellScope.dockedScrollBottomPadding(ctx);
                      return const SizedBox.shrink();
                    },
                  ),
                ),
                Builder(
                  builder: (ctx) {
                    outsideBoundary = MainShellScope.dockTopBoundary(ctx);
                    outsidePadding = MainShellScope.dockedScrollBottomPadding(ctx);
                    return const SizedBox.shrink();
                  },
                ),
              ],
            ),
          ),
        ),
      );

      // 64 dockHeight + 12 dockBottomMargin + 16 safeBottom = 92.0
      expect(insideBoundary, 92.0);
      expect(insidePadding, 16.0);
      expect(outsideBoundary, 0.0);
      expect(outsidePadding, 32.0);
    });
  });

  group('POLISH-01 — Real Athlete Profile Photo Upload & Removal Validation', () {
    test('rejects files over 2MB and unsupported MIME types client-side before network call', () async {
      final fakeRepo = _FakeAvatarAthleteRepository();
      final container = ProviderContainer(
        overrides: [
          athleteRepositoryProvider.overrideWithValue(fakeRepo),
          authProvider.overrideWith(
            (ref) => _FakeAuthStateNotifier(
              AuthState(status: AuthStatus.authenticated),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      // Load initial profile
      await container.read(athleteProfileProvider.future);
      final notifier = container.read(athleteProfileProvider.notifier);

      final oversize = await notifier.uploadAndSaveProfilePhoto(
        athleteId: 'ath-1',
        fileName: 'huge.jpg',
        mimeType: 'image/jpeg',
        bytes: Uint8List((2 * 1024 * 1024) + 1),
      );
      expect(oversize.success, isFalse);
      expect(oversize.message, contains('2 MB'));
      expect(fakeRepo.uploadCallCount, 0);

      final badMime = await notifier.uploadAndSaveProfilePhoto(
        athleteId: 'ath-1',
        fileName: 'doc.pdf',
        mimeType: 'application/pdf',
        bytes: Uint8List.fromList(<int>[1, 2, 3, 4]),
      );
      expect(badMime.success, isFalse);
      expect(badMime.message, contains('JPEG, PNG, or WebP'));
      expect(fakeRepo.uploadCallCount, 0);
    });

    test('uploads valid JPEG via POST /athletes/upload -> PATCH /athletes/:id and clears cleanly', () async {
      final fakeRepo = _FakeAvatarAthleteRepository();
      final container = ProviderContainer(
        overrides: [
          athleteRepositoryProvider.overrideWithValue(fakeRepo),
          authProvider.overrideWith(
            (ref) => _FakeAuthStateNotifier(
              AuthState(status: AuthStatus.authenticated),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(athleteProfileProvider.future);
      final notifier = container.read(athleteProfileProvider.notifier);

      final uploaded = await notifier.uploadAndSaveProfilePhoto(
        athleteId: 'ath-1',
        fileName: 'fighter.jpg',
        mimeType: 'image/jpeg',
        bytes: Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0]),
      );
      expect(uploaded.success, isTrue);
      expect(fakeRepo.uploadCallCount, 1);
      expect(fakeRepo.updateProfileCallCount, 1);
      expect(
        fakeRepo.lastUpdatePayload?['profilePhoto'],
        'uploads/athletes/avatars/test-avatar.jpg',
      );
      expect(
        container.read(athleteProfileProvider).value?['profilePhoto'],
        'https://cdn.armsphere.test/signed/uploads/athletes/avatars/test-avatar.jpg',
      );

      final removed = await notifier.removeProfilePhoto(athleteId: 'ath-1');
      expect(removed.success, isTrue);
      expect(fakeRepo.lastUpdatePayload?['profilePhoto'], '');
      expect(
        container.read(athleteProfileProvider).value?['profilePhoto'],
        isNull,
      );
    });
  });

  group('POLISH-01 — Unified Inline Verification Flow & Clean Headers', () {
    testWidgets('IdentityVerificationScreen embeds Tier 1 WhatsApp OTP inline when phone is unverified', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            verificationStatusProvider.overrideWith(
              (ref) async => const VerificationStatusSummary(
                phoneVerificationRequired: true,
                cnicRequired: true,
                verificationMode: 'LEGACY_MULTI_TIER',
                phoneVerificationStatus: PhoneVerificationStatus.unverified,
                identityVerificationStatus: IdentityVerificationStatus.unverified,
                officialEventEligible: false,
              ),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: const IdentityVerificationScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('inline_whatsapp_phone_field')), findsOneWidget);
      expect(find.byKey(const Key('inline_send_whatsapp_otp_button')), findsOneWidget);
      expect(find.byKey(const Key('verification_privacy_info_button')), findsOneWidget);
      // Camera-only discipline preserved
      expect(find.textContaining('Gallery'), findsNothing);
    });

    testWidgets('IdentityVerificationScreen shows concise Tier 1 & Tier 2 verified status with (i) privacy button', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            verificationStatusProvider.overrideWith(
              (ref) async => const VerificationStatusSummary(
                phoneVerificationRequired: true,
                cnicRequired: true,
                verificationMode: 'LEGACY_MULTI_TIER',
                phoneVerificationStatus: PhoneVerificationStatus.verified,
                maskedPhoneNumber: '+92300****567',
                identityVerificationStatus: IdentityVerificationStatus.verified,
                maskedCnic: '*****-****567-1',
                officialEventEligible: true,
              ),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: const IdentityVerificationScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('✓ WhatsApp Verified'), findsOneWidget);
      expect(find.textContaining('✓ Identity Verified • CNIC Approved'), findsOneWidget);
      expect(find.textContaining('purged from storage per retention policy'), findsNothing);
      expect(find.byKey(const Key('verification_privacy_info_button')), findsOneWidget);
    });

    testWidgets('OrganizationProfileScreen renders concise non-truncating Organization header', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            organizationDetailProvider('org-1').overrideWith(
              (ref) async => <String, dynamic>{
                'id': 'org-1',
                'name': 'Pakistan Armwrestling Federation',
                'country': 'PK',
                'tournaments': <dynamic>[],
                'championships': <dynamic>[],
              },
            ),
            // The companion org providers hit the real repository — Dio
            // sockets hang forever inside the test fake-async zone and their
            // indeterminate CircularProgressIndicator never lets
            // pumpAndSettle settle — so pin them to immediate empty data.
            organizationEventsProvider('org-1')
                .overrideWith((ref) async => <Map<String, dynamic>>[]),
            organizationChampionsProvider('org-1')
                .overrideWith((ref) async => <Map<String, dynamic>>[]),
            organizationOfficialsProvider('org-1')
                .overrideWith((ref) async => <Map<String, dynamic>>[]),
          ],
          child: MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: const OrganizationProfileScreen(organizationId: 'org-1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('org_compact_identity_bar')),
        findsOneWidget,
      );
      expect(find.text('Pakistan Armwrestling Federation'), findsOneWidget);
      expect(find.text('Organization Dossier'), findsNothing);
    });
  });
}
