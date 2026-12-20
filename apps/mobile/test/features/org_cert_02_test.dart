import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/api/repositories.dart';
import 'package:mobile/core/providers/organization_session_provider.dart';
import 'package:mobile/core/providers/state_providers.dart';
import 'package:mobile/core/storage/hive_storage.dart';
import 'package:mobile/core/storage/secure_storage.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/organization_crest_avatar.dart';
import 'package:mobile/features/organization/screens/organization_onboarding_screen.dart';

class _FakeHiveStorage implements HiveStorage {
  final Map<String, dynamic> _data = {};

  @override
  dynamic getCachedData(String key) => _data[key];

  @override
  Future<void> cacheData(String key, dynamic data) async {
    _data[key] = data;
  }

  @override
  Future<void> deleteCachedData(String key) async {
    _data.remove(key);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSecureStorage implements SecureStorage {
  String? token;

  @override
  Future<void> setAccessToken(String value) async {
    token = value;
  }

  @override
  Future<void> clearSession() async {
    token = null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeOrgRepository implements OrganizationRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SeededOrgSessionNotifier extends OrganizationSessionNotifier {
  _SeededOrgSessionNotifier(OrganizationSessionState initial)
      : super(_FakeHiveStorage(), _FakeSecureStorage(), _FakeOrgRepository()) {
    state = initial;
  }
}

void main() {
  group('ORG-CERT-02 — OrganizationSessionState.needsOnboarding', () {
    test('returns true when neither isOnboarded nor onboardingCompletedAt is set', () {
      const s = OrganizationSessionState(
        orgId: 'org-1',
        orgName: 'New League',
        isOnboarded: false,
        onboardingCompletedAt: null,
        isAuthenticated: true,
      );
      expect(s.needsOnboarding, isTrue);
    });

    test('returns false when onboardingCompletedAt is present', () {
      const s = OrganizationSessionState(
        orgId: 'org-2',
        orgName: 'Pakistan Armwrestling League',
        isOnboarded: false,
        onboardingCompletedAt: '2026-02-01T00:00:00.000Z',
        isAuthenticated: true,
      );
      expect(s.needsOnboarding, isFalse);
    });

    test('returns false when legacy isOnboarded is true', () {
      const s = OrganizationSessionState(
        orgId: 'org-3',
        orgName: 'PAL',
        isOnboarded: true,
        isAuthenticated: true,
      );
      expect(s.needsOnboarding, isFalse);
    });
  });

  group('ORG-CERT-02 — detectOrganizationLogoMime', () {
    test('detects PNG, JPEG, and WebP magic bytes and rejects unknown bytes', () {
      final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      final jpg = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0]);
      final webp = Uint8List.fromList([
        0x52, 0x49, 0x46, 0x46, 0x12, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50,
      ]);
      final garbage = Uint8List.fromList([0x01, 0x02, 0x03, 0x04]);

      expect(detectOrganizationLogoMime(png, 'logo.bin'), 'image/png');
      expect(detectOrganizationLogoMime(jpg, 'logo.bin'), 'image/jpeg');
      expect(detectOrganizationLogoMime(webp, 'logo.bin'), 'image/webp');
      expect(detectOrganizationLogoMime(garbage, 'logo.exe'), isNull);
    });
  });

  group('ORG-CERT-02 — OrganizationCrestAvatar dual-theme fallback', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('renders metallic monogram PAL when logoUrl missing ($mode)', (tester) async {
        final theme = mode == ThemeMode.light
            ? AppTheme.lightTheme
            : AppTheme.darkTheme;

        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: const Scaffold(
              body: Center(
                child: OrganizationCrestAvatar(
                  organizationName: 'Pakistan Armwrestling League',
                  abbreviation: 'PAL',
                  size: 64,
                ),
              ),
            ),
          ),
        );

        expect(find.text('PAL'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('ORG-CERT-02 — Onboarding & Edit Profile Screen (360dp, Dual Themes)', () {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('first-time setup renders truthful blank defaults without overflow ($mode)', (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final theme = mode == ThemeMode.light
            ? AppTheme.lightTheme
            : AppTheme.darkTheme;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              organizationSessionProvider.overrideWith(
                (ref) => _SeededOrgSessionNotifier(
                  const OrganizationSessionState(
                    orgId: 'org-new',
                    orgName: 'New Federation',
                    isOnboarded: false,
                    isAuthenticated: true,
                    token: 'tok',
                  ),
                ),
              ),
              organizationRepositoryProvider.overrideWithValue(_FakeOrgRepository()),
            ],
            child: MaterialApp(
              theme: theme,
              home: const OrganizationOnboardingScreen(isEditMode: false),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('SETUP YOUR ORGANIZATION'), findsOneWidget);
        expect(find.text('COMPLETE SETUP & ENTER DECK'), findsOneWidget);
        expect(find.byKey(const ValueKey('org_logo_upload_btn')), findsOneWidget);
        expect(find.text('Select Province'), findsOneWidget);
        expect(find.text('RAWALPINDI'), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('edit mode prefills values and shows Save Profile Changes ($mode)', (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final theme = mode == ThemeMode.light
            ? AppTheme.lightTheme
            : AppTheme.darkTheme;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              organizationSessionProvider.overrideWith(
                (ref) => _SeededOrgSessionNotifier(
                  const OrganizationSessionState(
                    orgId: 'org-pal',
                    orgName: 'Pakistan Armwrestling League',
                    abbreviation: 'PAL',
                    province: 'Punjab',
                    city: 'Lahore',
                    bio: 'Premier league',
                    socialHandle: '@pal_pk',
                    isOnboarded: true,
                    onboardingCompletedAt: '2026-02-01T00:00:00.000Z',
                    isAuthenticated: true,
                    token: 'tok',
                  ),
                ),
              ),
              organizationRepositoryProvider.overrideWithValue(_FakeOrgRepository()),
            ],
            child: MaterialApp(
              theme: theme,
              home: const OrganizationOnboardingScreen(isEditMode: true),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('EDIT ORGANIZATION'), findsOneWidget);
        expect(find.text('SAVE PROFILE CHANGES'), findsOneWidget);
        expect(find.text('PAL'), findsWidgets);
        expect(find.text('Lahore'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
