import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/api/dio_client.dart';
import 'package:mobile/core/providers/dependency_providers.dart';
import 'package:mobile/core/providers/theme_entitlements_provider.dart';
import 'package:mobile/core/providers/visual_theme_provider.dart';
import 'package:mobile/core/storage/hive_storage.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/official_qr_pass_sheet.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/settings/widgets/arena_theme_switcher_card.dart';

class _InMemoryHiveStorage extends HiveStorage {
  final Map<String, dynamic> _data = <String, dynamic>{};
  final Map<String, dynamic> _themeEntitlements = <String, dynamic>{};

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
  Future<void> clearAllCaches() async {
    _data.clear();
  }

  @override
  Future<void> cacheThemeEntitlements(String userId, dynamic value) async {
    _themeEntitlements[userId] = value;
  }

  @override
  dynamic getCachedThemeEntitlements(String userId) => _themeEntitlements[userId];

  @override
  Future<void> evictThemeEntitlements(String userId) async {
    _themeEntitlements.remove(userId);
  }
}

class _FakeAuthNotifier extends StateNotifier<AuthState>
    implements AuthNotifier {
  _FakeAuthNotifier(super.state);

  void emitState(AuthState next) => state = next;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('Launch Hub Phase B — Theme Entitlements Resolution', () {
    test('loading-state safeguard falls back to classicArena even when local pref is forgedMythic', () async {
      final completer = Completer<Map<String, dynamic>>();
      final store = MemoryVisualThemeStore(
        initial: ArmSphereVisualTheme.forgedMythic,
      );
      final hive = _InMemoryHiveStorage();

      final container = ProviderContainer(
        overrides: [
          visualThemeStoreProvider.overrideWithValue(store),
          hiveStorageProvider.overrideWithValue(hive),
          authProvider.overrideWith(
            (ref) => _FakeAuthNotifier(
              AuthState(
                status: AuthStatus.authenticated,
                userProfile: const <String, dynamic>{'id': 'user_loading_1'},
              ),
            ),
          ),
          themeEntitlementsFetcherProvider.overrideWithValue(
            () => completer.future,
          ),
        ],
      );
      addTearDown(container.dispose);

      // Immediately after auth while request is still in-flight:
      expect(container.read(themeEntitlementsProvider).isLoading, isTrue);
      expect(
        container.read(effectiveVisualThemeProvider),
        equals(ArmSphereVisualTheme.classicArena),
      );

      // Server confirms Founder #012 -> resolves cleanly to stored forgedMythic!
      completer.complete(<String, dynamic>{
        'success': true,
        'data': <String, dynamic>{
          'hasForgedMythic': true,
          'entitledThemes': const <String>['classic_arena', 'forged_mythic'],
          'cohort': 'founder_50',
          'founderNumber': 12,
          'founderBadgeLabel': 'Founder #012',
        },
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(container.read(themeEntitlementsProvider).canRenderForgedMythic, isTrue);
      expect(container.read(themeEntitlementsProvider).badgeLabel, equals('Founder #012'));
      expect(
        container.read(effectiveVisualThemeProvider),
        equals(ArmSphereVisualTheme.forgedMythic),
      );
    });

    test('account switch from Founder A to Standard B immediately clears entitlement and resets preference', () async {
      final store = MemoryVisualThemeStore(
        initial: ArmSphereVisualTheme.forgedMythic,
      );
      final hive = _InMemoryHiveStorage();
      final authNotifier = _FakeAuthNotifier(
        AuthState(
          status: AuthStatus.authenticated,
          userProfile: const <String, dynamic>{'id': 'user_founder_a'},
        ),
      );
      var currentUser = 'user_founder_a';

      final container = ProviderContainer(
        overrides: [
          visualThemeStoreProvider.overrideWithValue(store),
          hiveStorageProvider.overrideWithValue(hive),
          authProvider.overrideWith((ref) => authNotifier),
          themeEntitlementsFetcherProvider.overrideWithValue(() async {
            if (currentUser == 'user_founder_a') {
              return <String, dynamic>{
                'hasForgedMythic': true,
                'entitledThemes': const <String>['classic_arena', 'forged_mythic'],
                'cohort': 'founder_50',
                'founderNumber': 1,
                'founderBadgeLabel': 'Founder #001',
              };
            }
            return <String, dynamic>{
              'hasForgedMythic': false,
              'entitledThemes': const <String>['classic_arena'],
              'cohort': 'standard',
            };
          }),
        ],
      );
      addTearDown(container.dispose);

      container.read(themeEntitlementsProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        container.read(effectiveVisualThemeProvider),
        equals(ArmSphereVisualTheme.forgedMythic),
      );

      // Switch to non-entitled Standard user B
      currentUser = 'user_standard_b';
      authNotifier.emitState(
        AuthState(
          status: AuthStatus.authenticated,
          userProfile: const <String, dynamic>{'id': 'user_standard_b'},
        ),
      );
      // Immediately safe fallback while loading B
      expect(
        container.read(effectiveVisualThemeProvider),
        equals(ArmSphereVisualTheme.classicArena),
      );

      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(themeEntitlementsProvider).cohort, equals('standard'));
      expect(container.read(themeEntitlementsProvider).canRenderForgedMythic, isFalse);
      expect(
        container.read(effectiveVisualThemeProvider),
        equals(ArmSphereVisualTheme.classicArena),
      );
      expect(store.readSync(), equals(ArmSphereVisualTheme.classicArena));
    });

    test('offline error restores cached entitlement strictly for the same userId and never fabricates grants', () async {
      final store = MemoryVisualThemeStore(
        initial: ArmSphereVisualTheme.forgedMythic,
      );
      final hive = _InMemoryHiveStorage();
      await hive.cacheThemeEntitlements(
        ThemeEntitlementsNotifier.cacheKeyForUser('user_cached'),
        const <String, dynamic>{
          'hasForgedMythic': true,
          'entitledThemes': <String>['classic_arena', 'forged_mythic'],
          'cohort': 'launch_wave',
        },
      );
      // Clearing general account-scoped caches (as switchToSavedAccount does)
      // must keep the isolated last-verified theme entitlement intact.
      await hive.clearAllCaches();

      final containerCached = ProviderContainer(
        overrides: [
          visualThemeStoreProvider.overrideWithValue(store),
          hiveStorageProvider.overrideWithValue(hive),
          authProvider.overrideWith(
            (ref) => _FakeAuthNotifier(
              AuthState(
                status: AuthStatus.authenticated,
                userProfile: const <String, dynamic>{'id': 'user_cached'},
              ),
            ),
          ),
          themeEntitlementsFetcherProvider.overrideWithValue(
            () async => throw OfflineException(),
          ),
        ],
      );
      addTearDown(containerCached.dispose);

      containerCached.read(themeEntitlementsProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(containerCached.read(themeEntitlementsProvider).isFromOfflineCache, isTrue);
      expect(containerCached.read(themeEntitlementsProvider).badgeLabel, equals('Launch Wave'));
      expect(
        containerCached.read(effectiveVisualThemeProvider),
        equals(ArmSphereVisualTheme.forgedMythic),
      );

      // Different user with no cache fails closed to classicArena
      final store2 = MemoryVisualThemeStore(
        initial: ArmSphereVisualTheme.forgedMythic,
      );
      final containerUncached = ProviderContainer(
        overrides: [
          visualThemeStoreProvider.overrideWithValue(store2),
          hiveStorageProvider.overrideWithValue(hive),
          authProvider.overrideWith(
            (ref) => _FakeAuthNotifier(
              AuthState(
                status: AuthStatus.authenticated,
                userProfile: const <String, dynamic>{'id': 'user_no_cache'},
              ),
            ),
          ),
          themeEntitlementsFetcherProvider.overrideWithValue(
            () async => throw DioException(
              requestOptions: RequestOptions(path: '/me/theme-entitlements'),
              type: DioExceptionType.connectionError,
            ),
          ),
        ],
      );
      addTearDown(containerUncached.dispose);

      containerUncached.read(themeEntitlementsProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(containerUncached.read(themeEntitlementsProvider).canRenderForgedMythic, isFalse);
      expect(
        containerUncached.read(effectiveVisualThemeProvider),
        equals(ArmSphereVisualTheme.classicArena),
      );
      // Offline cache miss must preserve the saved preference so it restores
      // cleanly once connectivity returns.
      expect(store2.readSync(), equals(ArmSphereVisualTheme.forgedMythic));

      // Explicit logout/delete eviction removes the isolated entry.
      await hive.evictThemeEntitlements('user_cached');
      expect(hive.getCachedThemeEntitlements('user_cached'), isNull);
    });

    test('denial followed by server grant unlocks on revalidation without sign-out, ignoring stale responses', () async {
      final store = MemoryVisualThemeStore(
        initial: ArmSphereVisualTheme.forgedMythic,
      );
      final hive = _InMemoryHiveStorage();
      var callCount = 0;
      final firstCall = Completer<Map<String, dynamic>>();
      final secondCall = Completer<Map<String, dynamic>>();

      final container = ProviderContainer(
        overrides: [
          visualThemeStoreProvider.overrideWithValue(store),
          hiveStorageProvider.overrideWithValue(hive),
          authProvider.overrideWith(
            (ref) => _FakeAuthNotifier(
              AuthState(
                status: AuthStatus.authenticated,
                userProfile: const <String, dynamic>{'id': 'user_reval'},
              ),
            ),
          ),
          themeEntitlementsFetcherProvider.overrideWithValue(() {
            callCount++;
            if (callCount == 1) return firstCall.future;
            if (callCount == 2) return secondCall.future;
            return Future<Map<String, dynamic>>.value(
              const <String, dynamic>{
                'hasForgedMythic': true,
                'entitledThemes': <String>['classic_arena', 'forged_mythic'],
                'cohort': 'admin_grant',
              },
            );
          }),
        ],
      );
      addTearDown(container.dispose);

      container.read(themeEntitlementsProvider);
      await Future<void>.delayed(Duration.zero);
      // Start a newer refresh before the first finishes; stale denial must not win.
      final refreshFuture = container.read(themeEntitlementsProvider.notifier).refresh();
      secondCall.complete(const <String, dynamic>{
        'hasForgedMythic': false,
        'entitledThemes': <String>['classic_arena'],
        'cohort': 'standard',
      });
      await refreshFuture;
      expect(container.read(themeEntitlementsProvider).canRenderForgedMythic, isFalse);

      // Late completion of call 1 must be ignored.
      firstCall.complete(const <String, dynamic>{
        'hasForgedMythic': true,
        'entitledThemes': <String>['classic_arena', 'forged_mythic'],
        'cohort': 'founder_50',
        'founderNumber': 3,
      });
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(container.read(themeEntitlementsProvider).canRenderForgedMythic, isFalse);

      // Revalidation past minInterval picks up the new admin grant without sign-out.
      await container
          .read(themeEntitlementsProvider.notifier)
          .revalidateIfNeeded(minInterval: Duration.zero);
      expect(container.read(themeEntitlementsProvider).canRenderForgedMythic, isTrue);
      expect(container.read(themeEntitlementsProvider).badgeLabel, equals('Unlocked'));
    });

    test('offline cache miss preserves forgedMythic pref and restores it when back online', () async {
      final store = MemoryVisualThemeStore(
        initial: ArmSphereVisualTheme.forgedMythic,
      );
      final hive = _InMemoryHiveStorage();
      var isOnline = false;

      final container = ProviderContainer(
        overrides: [
          visualThemeStoreProvider.overrideWithValue(store),
          hiveStorageProvider.overrideWithValue(hive),
          authProvider.overrideWith(
            (ref) => _FakeAuthNotifier(
              AuthState(
                status: AuthStatus.authenticated,
                userProfile: const <String, dynamic>{'id': 'user_offline_first'},
              ),
            ),
          ),
          themeEntitlementsFetcherProvider.overrideWithValue(() async {
            if (!isOnline) throw OfflineException();
            return const <String, dynamic>{
              'hasForgedMythic': true,
              'entitledThemes': <String>['classic_arena', 'forged_mythic'],
              'cohort': 'launch_wave',
            };
          }),
        ],
      );
      addTearDown(container.dispose);

      container.read(themeEntitlementsProvider);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(container.read(themeEntitlementsProvider).canRenderForgedMythic, isFalse);
      expect(
        container.read(effectiveVisualThemeProvider),
        equals(ArmSphereVisualTheme.classicArena),
      );
      expect(store.readSync(), equals(ArmSphereVisualTheme.forgedMythic));

      isOnline = true;
      await container.read(themeEntitlementsProvider.notifier).revalidateIfNeeded();
      expect(container.read(themeEntitlementsProvider).canRenderForgedMythic, isTrue);
      expect(
        container.read(effectiveVisualThemeProvider),
        equals(ArmSphereVisualTheme.forgedMythic),
      );
    });
  });

  group('Launch Hub Phase B — ArenaThemeSwitcherCard Lock/Unlock & Badges', () {
    Widget wrapCard({
      Key? scopeKey,
      required MemoryVisualThemeStore store,
      required ThemeEntitlementsState entitlementsState,
      double textScale = 1.0,
    }) {
      return ProviderScope(
        key: scopeKey,
        overrides: [
          visualThemeStoreProvider.overrideWithValue(store),
          themeEntitlementsProvider.overrideWith(
            (ref) => ThemeEntitlementsNotifier.fixed(
              ref: ref,
              initialState: entitlementsState,
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.themeFor(ArmSphereVisualTheme.classicArena),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: const Scaffold(
            body: SafeArea(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(16),
                child: ArenaThemeSwitcherCard(),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('locks Forged Mythic for standard users and never switches or mutates QR cache', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final store = MemoryVisualThemeStore(
        initial: ArmSphereVisualTheme.classicArena,
      );
      await OfflineQrPassCache.save(
        null,
        OfflineQrPassPayload(
          userId: 'std_1',
          displayName: 'Standard Puller',
          qrPayload: 'ARMSPHERE:ATHLETE:std_1',
          verificationLabel: 'VERIFIED',
          officialEventEligible: true,
          cachedAt: DateTime.now().toUtc(),
          expiresAt: DateTime.now().toUtc().add(const Duration(days: 7)),
        ),
      );
      addTearDown(() async => OfflineQrPassCache.revokeAndClear(null));

      await tester.pumpWidget(
        wrapCard(
          store: store,
          entitlementsState: ThemeEntitlementsState.forTesting(
            hasForgedMythic: false,
            cohort: 'standard',
          ),
          textScale: 1.25,
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey<String>('theme_option_forgedMythic_locked')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('theme_option_forgedMythic')),
      );
      await tester.pumpAndSettle();

      expect(store.readSync(), equals(ArmSphereVisualTheme.classicArena));
      expect(find.textContaining('early launch period'), findsOneWidget);
      expect(
        OfflineQrPassCache.load(null, expectedUserId: 'std_1')?.qrPayload,
        equals('ARMSPHERE:ATHLETE:std_1'),
      );
    });

    testWidgets('shows Founder #007 and Launch Wave badges cleanly at 360x800 and 1.25x text scale', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final founderStore = MemoryVisualThemeStore(
        initial: ArmSphereVisualTheme.classicArena,
      );
      await tester.pumpWidget(
        wrapCard(
          scopeKey: const ValueKey<String>('scope_founder'),
          store: founderStore,
          entitlementsState: ThemeEntitlementsState.forTesting(
            hasForgedMythic: true,
            cohort: 'founder_50',
            founderNumber: 7,
          ),
          textScale: 1.25,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Founder #007'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('theme_option_forgedMythic_locked')),
        findsNothing,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('theme_option_forgedMythic')),
      );
      await tester.pumpAndSettle();
      expect(founderStore.readSync(), equals(ArmSphereVisualTheme.forgedMythic));

      final waveStore = MemoryVisualThemeStore(
        initial: ArmSphereVisualTheme.forgedMythic,
      );
      await tester.pumpWidget(
        wrapCard(
          scopeKey: const ValueKey<String>('scope_wave'),
          store: waveStore,
          entitlementsState: ThemeEntitlementsState.forTesting(
            hasForgedMythic: true,
            cohort: 'launch_wave',
          ),
          textScale: 1.25,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Launch Wave'), findsOneWidget);
    });
  });
}
