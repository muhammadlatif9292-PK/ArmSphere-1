import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/api/repositories.dart';
import 'package:mobile/core/constants/armsphere_asset_resolver.dart';
import 'package:mobile/core/constants/asset_paths.dart';
import 'package:mobile/core/motion/armsphere_motion_primitives.dart';
import 'package:mobile/core/providers/state_providers.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/armsphere_image.dart';
import 'package:mobile/core/widgets/forged_surface_card.dart';
import 'package:mobile/core/widgets/mythic_asset_image.dart';
import 'package:mobile/core/widgets/mythic_backdrop_scaffold.dart';
import 'package:mobile/features/auth/screens/forgot_password_screen.dart';
import 'package:mobile/features/auth/screens/login_screen.dart';
import 'package:mobile/features/auth/screens/register_screen.dart';
import 'package:mobile/features/auth/screens/splash_screen.dart';
import 'package:mobile/features/auth/screens/welcome_screen.dart';
import 'package:mobile/features/organization/screens/organization_portal_entry_screen.dart';

class _FakeOrganizationRepository extends Fake
    implements OrganizationRepository {
  _FakeOrganizationRepository(this._organizations);

  final List<Map<String, dynamic>> _organizations;

  @override
  Future<List<Map<String, dynamic>>> getOrganizations({
    String? country,
    String? province,
    String? status,
    String? search,
    CancelToken? cancelToken,
  }) async {
    return _organizations;
  }
}

Widget _wrapApp(
  Widget child, {
  List<Override> overrides = const [],
  bool disableAnimations = false,
  double textScale = 1.0,
}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      theme: AppTheme.darkTheme,
      builder: (context, appChild) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: disableAnimations,
            textScaler: TextScaler.linear(textScale),
          ),
          child: appChild!,
        );
      },
      home: child,
    ),
  );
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
  const sampleOrgs = <Map<String, dynamic>>[
    <String, dynamic>{
      'id': 'org_paf',
      'name': 'Pakistan Armwrestling Federation',
      'slug': 'pakistan-armwrestling-federation',
      'country': 'PK',
      'province': 'Punjab',
    },
    <String, dynamic>{
      'id': 'org_waf',
      'name': 'Sindh Sanctioned Pullers Association',
      'slug': 'sindh-sanctioned-pullers',
      'country': 'PK',
      'province': 'Sindh',
    },
  ];

  group('MYTH-02 Molten Forged Launch Splash', () {
    testWidgets(
      'renders obsidian canvas, real ArmSphere crest, zero BackdropFilter, and honors reduced motion',
      (WidgetTester tester) async {
        await _setViewport(tester, const Size(360, 800));

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              builder: (context, child) {
                return MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    disableAnimations: true,
                  ),
                  child: child!,
                );
              },
              home: const SplashScreen(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 50));

        expect(tester.takeException(), isNull);
        expect(find.byType(BackdropFilter), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('mythic_splash_canvas')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('mythic_splash_crest')),
          findsOneWidget,
        );

        final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(scaffold.backgroundColor, equals(AppTheme.mythicCanvas));

        final crestImages = tester
            .widgetList<ArmSphereImage>(find.byType(ArmSphereImage))
            .where((w) => w.assetPath == ArmSphereAssets.iconGold)
            .toList();
        expect(crestImages, hasLength(1));

        // Under disableAnimations: true, the diagonal glint ShaderMask is bypassed.
        expect(find.byType(ShaderMask), findsNothing);
      },
    );
  });

  group('MYTH-02 Role Selection (WelcomeScreen)', () {
    for (final viewport in const <Size>[Size(360, 800), Size(412, 915)]) {
      testWidgets(
        'fits Athlete, Referee, Enter Arena, Existing Account, and Organization Portal in first viewport at ${viewport.width.toInt()}x${viewport.height.toInt()} without clipping',
        (WidgetTester tester) async {
          await _setViewport(tester, viewport);

          await tester.pumpWidget(
            ProviderScope(
              child: MaterialApp(
                theme: AppTheme.darkTheme,
                home: const WelcomeScreen(),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.byType(BackdropFilter), findsNothing);

          // Explicit MYTH-02/MYTH-02B hero slot wired via ArmSphereVisualSlot.roleHeroGrip.
          final mythicHero = tester
              .widgetList<MythicAssetImage>(find.byType(MythicAssetImage))
              .where(
                (w) => w.visualSlot == ArmSphereVisualSlot.roleHeroGrip,
              )
              .toList();
          expect(mythicHero, hasLength(1));
          expect(
            find.byKey(
              const ValueKey<String>('mythic_role_hero_gradient_fallback'),
            ),
            findsOneWidget,
          );

          // All 5 primary entry controls and accurate role descriptions present.
          final athleteFinder = find.text('ATHLETE');
          final refereeFinder = find.text('REFEREE');
          final enterArenaFinder = find.text('ENTER ARENA');
          final existingAccountFinder = find.text('I ALREADY HAVE AN ACCOUNT');
          final orgPortalFinder = find.byKey(
            const ValueKey<String>('welcome_organization_portal_card'),
          );

          expect(athleteFinder, findsOneWidget);
          expect(
            find.text(
              'Compete in sanctioned brackets & climb national rankings',
            ),
            findsOneWidget,
          );
          expect(refereeFinder, findsOneWidget);
          expect(
            find.text(
              'Officiate table-side bouts as a federation-certified judge',
            ),
            findsOneWidget,
          );
          expect(enterArenaFinder, findsOneWidget);
          expect(existingAccountFinder, findsOneWidget);
          expect(orgPortalFinder, findsOneWidget);

          // Every core control sits strictly within the first viewport height.
          for (final finder in <Finder>[
            athleteFinder,
            refereeFinder,
            enterArenaFinder,
            existingAccountFinder,
            orgPortalFinder,
          ]) {
            final rect = tester.getRect(finder);
            expect(rect.top, greaterThanOrEqualTo(0));
            expect(
              rect.bottom,
              lessThanOrEqualTo(viewport.height),
              reason:
                  'Element $finder clipped below ${viewport.height}px viewport (bottom=${rect.bottom})',
            );
          }

          // Unselected Referee card must NOT carry an unexplained red edge.
          final athleteCardBefore = tester.widget<ForgedSurfaceCard>(
            find.byKey(const ValueKey<String>('welcome_role_card_athlete')),
          );
          final refereeCardBefore = tester.widget<ForgedSurfaceCard>(
            find.byKey(const ValueKey<String>('welcome_role_card_referee')),
          );
          expect(athleteCardBefore.edgeAccentColor, equals(AppTheme.mythicGold));
          expect(refereeCardBefore.edgeAccentColor, isNull);

          // Selecting Referee flips selection cleanly to gold with neutral Athlete.
          await tester.tap(
            find.byKey(const ValueKey<String>('welcome_role_card_referee')),
          );
          await tester.pumpAndSettle();

          final athleteCardAfter = tester.widget<ForgedSurfaceCard>(
            find.byKey(const ValueKey<String>('welcome_role_card_athlete')),
          );
          final refereeCardAfter = tester.widget<ForgedSurfaceCard>(
            find.byKey(const ValueKey<String>('welcome_role_card_referee')),
          );
          expect(athleteCardAfter.edgeAccentColor, isNull);
          expect(refereeCardAfter.edgeAccentColor, equals(AppTheme.mythicGold));
        },
      );
    }

    testWidgets(
      'handles large text scale (1.45x) and reduced motion cleanly at 360x800',
      (WidgetTester tester) async {
        await _setViewport(tester, const Size(360, 800));

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              builder: (context, child) {
                return MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    disableAnimations: true,
                    textScaler: const TextScaler.linear(1.45),
                  ),
                  child: child!,
                );
              },
              home: const WelcomeScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('ENTER ARENA'), findsOneWidget);
        expect(find.text('Organization'), findsOneWidget);
        expect(
          find.text('Sanctioning Bodies, Promoters & Floor Staff'),
          findsNothing,
        );
      },
    );
  });

  group('MYTH-02 Auth Screens (Backdrops, Opaque Surfaces & Validation)', () {
    testWidgets(
      'LoginScreen uses bg_arena_mythic_obsidian backdrop and validates inline at 360x800',
      (WidgetTester tester) async {
        await _setViewport(tester, const Size(360, 800));

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: const LoginScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(BackdropFilter), findsNothing);

        final backdropFinder = find.byType(MythicBackdropScaffold);
        final backdrop = tester.widget<MythicBackdropScaffold>(backdropFinder);
        expect(backdrop.visualSlot, equals(ArmSphereVisualSlot.arenaBackdrop));
        expect(
          backdrop.resolvedBackgroundAsset(tester.element(backdropFinder)),
          equals(MythicAssetSlots.bgArenaMythicObsidian),
        );

        final submitFinder = find.text('Sign In to Account');
        await tester.ensureVisible(submitFinder);
        await tester.pumpAndSettle();
        await tester.tap(submitFinder);
        await tester.pumpAndSettle();

        expect(find.text('Please enter your email'), findsOneWidget);
        expect(find.text('Please enter your password'), findsOneWidget);

        await tester.enterText(
          find.byType(TextFormField).first,
          'invalid-email',
        );
        await tester.tap(submitFinder);
        await tester.pumpAndSettle();
        expect(find.text('Please enter a valid email address'), findsOneWidget);
      },
    );

    testWidgets(
      'RegisterScreen uses bg_arena_mythic_obsidian backdrop, validates inline, and shows in-memory strength feedback',
      (WidgetTester tester) async {
        await _setViewport(tester, const Size(360, 800));

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              builder: (context, child) {
                return MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: const TextScaler.linear(1.3),
                    disableAnimations: true,
                  ),
                  child: child!,
                );
              },
              home: const RegisterScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(BackdropFilter), findsNothing);

        final backdropFinder = find.byType(MythicBackdropScaffold);
        final backdrop = tester.widget<MythicBackdropScaffold>(backdropFinder);
        expect(backdrop.visualSlot, equals(ArmSphereVisualSlot.arenaBackdrop));
        expect(
          backdrop.resolvedBackgroundAsset(tester.element(backdropFinder)),
          equals(MythicAssetSlots.bgArenaMythicObsidian),
        );

        // Submit empty form to confirm preserved inline validation.
        final submitFinder = find.widgetWithText(
          BiomechanicalPrimaryButton,
          'Create Account',
        );
        await tester.ensureVisible(submitFinder);
        await tester.pumpAndSettle();
        await tester.tap(submitFinder);
        await tester.pumpAndSettle();

        expect(find.text('Please enter your full name'), findsOneWidget);
        expect(find.text('Please enter a username'), findsOneWidget);
        expect(find.text('Please enter your email'), findsOneWidget);
        expect(find.text('Please enter a password'), findsOneWidget);

        // Verify in-memory password strength feedback (never persisted).
        final passwordField = find.byType(TextFormField).last;
        await tester.ensureVisible(passwordField);
        await tester.enterText(passwordField, 'ArmSphere#2026!');
        await tester.pumpAndSettle();
        expect(find.text('Strong password'), findsOneWidget);
        // 'Strong password' is rendered only for the maximum score of 4;
        // the lower-tier labels must all be absent to prove the score.
        expect(
          find.text('Weak — use at least 8 characters'),
          findsNothing,
        );
        expect(
          find.text('Fair — add uppercase & numbers'),
          findsNothing,
        );
        expect(
          find.text('Good password strength'),
          findsNothing,
        );
      },
    );

    testWidgets(
      'ForgotPasswordScreen uses bg_arena_mythic_obsidian backdrop and validates email format at 360x800',
      (WidgetTester tester) async {
        await _setViewport(tester, const Size(360, 800));

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: const ForgotPasswordScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(BackdropFilter), findsNothing);

        final backdropFinder = find.byType(MythicBackdropScaffold);
        final backdrop = tester.widget<MythicBackdropScaffold>(backdropFinder);
        expect(backdrop.visualSlot, equals(ArmSphereVisualSlot.arenaBackdrop));
        expect(
          backdrop.resolvedBackgroundAsset(tester.element(backdropFinder)),
          equals(MythicAssetSlots.bgArenaMythicObsidian),
        );

        final submitFinder = find.text('Send Recovery Token');
        await tester.ensureVisible(submitFinder);
        await tester.tap(submitFinder);
        await tester.pumpAndSettle();
        expect(find.text('Please enter your email'), findsOneWidget);

        await tester.enterText(find.byType(TextFormField).first, 'not-an-email');
        await tester.tap(submitFinder);
        await tester.pumpAndSettle();
        expect(find.text('Please enter a valid email address'), findsOneWidget);
      },
    );
  });

  group('MYTH-02 Organization Portal Entry', () {
    for (final testCase in const <({Size size, double scale, String label})>[
      (size: Size(360, 800), scale: 1.0, label: '360x800 @ 1.0x'),
      (size: Size(412, 915), scale: 1.0, label: '412x915 @ 1.0x'),
      (size: Size(360, 800), scale: 1.45, label: '360x800 @ 1.45x text scale'),
    ]) {
      testWidgets(
        'keeps Step 1 & Step 2 gold bar strictly separated from numerals and opens opaque picker (${testCase.label})',
        (WidgetTester tester) async {
          await _setViewport(tester, testCase.size);

          await tester.pumpWidget(
            _wrapApp(
              const OrganizationPortalEntryScreen(),
              overrides: [
                organizationRepositoryProvider.overrideWithValue(
                  _FakeOrganizationRepository(sampleOrgs),
                ),
              ],
              disableAnimations: true,
              textScale: testCase.scale,
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.byType(BackdropFilter), findsNothing);

          final backdropFinder = find.byType(MythicBackdropScaffold);
          final backdrop =
              tester.widget<MythicBackdropScaffold>(backdropFinder);
          expect(
            backdrop.visualSlot,
            equals(ArmSphereVisualSlot.organizationArena),
          );
          expect(
            backdrop.resolvedBackgroundAsset(tester.element(backdropFinder)),
            equals(MythicAssetSlots.bgArenaMythicObsidian),
          );

          // Step 1 vertical gold bar must NEVER overlap the "1." numeral.
          final step1Bar = tester.getRect(
            find.byKey(const ValueKey<String>('portal_step_1_bar')),
          );
          final step1Numeral = tester.getRect(
            find.byKey(const ValueKey<String>('portal_step_1_numeral')),
          );
          expect(
            step1Bar.right,
            lessThan(step1Numeral.left),
            reason:
                'Step 1 gold bar (right=${step1Bar.right}) overlapped numeral (left=${step1Numeral.left})',
          );

          // Step 2 vertical gold bar must NEVER overlap the "2." numeral.
          final step2Bar = tester.getRect(
            find.byKey(const ValueKey<String>('portal_step_2_bar')),
          );
          final step2Numeral = tester.getRect(
            find.byKey(const ValueKey<String>('portal_step_2_numeral')),
          );
          expect(step2Bar.right, lessThan(step2Numeral.left));

          // Tap selector card to open opaque federation picker sheet.
          final selectorFinder = find.byKey(
            const ValueKey<String>('portal_federation_selector_card'),
          );
          await tester.ensureVisible(selectorFinder);
          await tester.pumpAndSettle();
          await tester.tap(selectorFinder);
          await tester.pumpAndSettle();

          final sheetFinder = find.byKey(
            const ValueKey<String>('portal_federation_picker_sheet'),
          );
          expect(sheetFinder, findsOneWidget);
          expect(find.byType(BackdropFilter), findsNothing);

          final sheetContainer = tester.widget<Container>(sheetFinder);
          final sheetDecoration = sheetContainer.decoration as BoxDecoration;
          expect(
            sheetDecoration.color,
            equals(AppTheme.forgedModalSurface),
          );

          // Select second federation and confirm state updates cleanly.
          await tester.tap(find.text('Sindh Sanctioned Pullers Association'));
          await tester.pumpAndSettle();

          expect(sheetFinder, findsNothing);
          expect(
            find.text('Sindh Sanctioned Pullers Association'),
            findsOneWidget,
          );
        },
      );
    }
  });
}
