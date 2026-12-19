import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/storage/hive_storage.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/hold_and_slide_qr_button.dart';
import 'package:mobile/core/widgets/official_qr_pass_sheet.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/referee/screens/referee_screens.dart';

class _InMemoryHiveStorage extends HiveStorage {
  final Map<String, dynamic> _store = <String, dynamic>{};

  @override
  dynamic getCachedData(String key) => _store[key];

  @override
  Future<void> cacheData(String key, dynamic value) async {
    _store[key] = value;
  }

  @override
  Future<void> evictCache(String key) async {
    _store.remove(key);
  }
}

class _FakeAuthNotifier extends StateNotifier<AuthState>
    implements AuthNotifier {
  _FakeAuthNotifier(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('QUICK-MATCH-01 — One-Screen Zero-Scroll Referee Quick Entry', () {
    for (final viewport in const <Size>[Size(360, 800), Size(412, 915)]) {
      testWidgets(
        'fits entirely on one screen with zero scroll & zero overflow at ${viewport.width.toInt()}x${viewport.height.toInt()}',
        (tester) async {
          tester.view.physicalSize = viewport;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final matchPayload = <String, dynamic>{
            'id': 'qm_match_01',
            'tournamentId': 'qm_tourney_01',
            'bracketId': 'qm_bracket_01',
            'athleteAId': 'ath_red',
            'athleteAName': 'Muhammad Hamad',
            'athleteBId': 'ath_blue',
            'athleteBName': 'Zain Butt',
            'arm': 'RIGHT',
          };

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                authProvider.overrideWith(
                  (ref) => _FakeAuthNotifier(
                    AuthState(
                      status: AuthStatus.authenticated,
                      activeRole: 'REFEREE',
                      userProfile: const <String, dynamic>{
                        'id': 'ref_qm_01',
                        'displayName': 'Official Ref',
                      },
                    ),
                  ),
                ),
              ],
              child: MaterialApp(
                theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
                home: MatchSubmissionScreen(match: matchPayload),
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.text('Quick Entry'));
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.byKey(const ValueKey('quick_entry_red_corner_card')), findsOneWidget);
          expect(find.byKey(const ValueKey('quick_entry_blue_corner_card')), findsOneWidget);
          expect(find.text('RED CORNER'), findsOneWidget);
          expect(find.text('BLUE CORNER'), findsOneWidget);
          expect(find.text('Red Wins'), findsOneWidget);
          expect(find.text('Blue Wins'), findsOneWidget);
          expect(find.text('BO1'), findsOneWidget);
          expect(find.text('BO3'), findsOneWidget);
          expect(find.text('BO5'), findsOneWidget);
          expect(find.text('BO7'), findsOneWidget);
          expect(find.text('Custom'), findsOneWidget);

          // Bottom Submit button must fit completely inside viewport with zero scrolling.
          final submitFinder = find.byKey(const ValueKey('quick_entry_submit_btn'));
          expect(submitFinder, findsOneWidget);
          final submitRect = tester.getRect(submitFinder);
          expect(submitRect.bottom, lessThanOrEqualTo(viewport.height));

          final scrollFinder = find.byKey(const ValueKey('quick_entry_scroll'));
          final scrollableState = tester.state<ScrollableState>(
            find.descendant(
              of: scrollFinder,
              matching: find.byType(Scrollable),
            ),
          );
          expect(scrollableState.position.maxScrollExtent, equals(0.0));
        },
      );
    }

    testWidgets(
      'dynamic BO1/BO3/BO5/BO7 formats show exact valid winner scores and flip canonical Red-Blue score',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.classicArena),
              home: const MatchSubmissionScreen(
                match: <String, dynamic>{
                  'id': 'qm_match_fmt',
                  'athleteAId': 'ath_red',
                  'athleteAName': 'Ali Red',
                  'athleteBId': 'ath_blue',
                  'athleteBName': 'Omar Blue',
                  'arm': 'LEFT',
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Quick Entry'));
        await tester.pumpAndSettle();

        // Default BO5: 3-0, 3-1, 3-2 only (no BO3 scores).
        expect(find.byKey(const ValueKey('quick_entry_score_3-0')), findsOneWidget);
        expect(find.byKey(const ValueKey('quick_entry_score_3-1')), findsOneWidget);
        expect(find.byKey(const ValueKey('quick_entry_score_3-2')), findsOneWidget);
        expect(find.byKey(const ValueKey('quick_entry_score_2-1')), findsNothing);

        // Switch to BO1 -> 1-0 only.
        await tester.tap(find.byKey(const ValueKey('quick_entry_format_BO1')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('quick_entry_score_1-0')), findsOneWidget);
        expect(find.byKey(const ValueKey('quick_entry_score_3-0')), findsNothing);

        // Switch to BO3 -> 2-0, 2-1 only.
        await tester.tap(find.byKey(const ValueKey('quick_entry_format_BO3')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('quick_entry_score_2-0')), findsOneWidget);
        expect(find.byKey(const ValueKey('quick_entry_score_2-1')), findsOneWidget);
        expect(find.byKey(const ValueKey('quick_entry_score_3-0')), findsNothing);

        // Switch to BO7 -> 4-0..4-3.
        await tester.tap(find.byKey(const ValueKey('quick_entry_format_BO7')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('quick_entry_score_4-0')), findsOneWidget);
        expect(find.byKey(const ValueKey('quick_entry_score_4-1')), findsOneWidget);
        expect(find.byKey(const ValueKey('quick_entry_score_4-2')), findsOneWidget);
        expect(find.byKey(const ValueKey('quick_entry_score_4-3')), findsOneWidget);

        // Select Blue Wins + 4-2 -> canonical preview flips to 2-4.
        await tester.tap(find.byKey(const ValueKey('quick_entry_winner_blue')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('quick_entry_score_4-2')));
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byKey(const ValueKey('quick_entry_canonical_preview')),
            matching: find.text('2-4'),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Custom format steppers strictly enforce Winner Pins > Loser Pins and update canonical preview',
      (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
              home: const MatchSubmissionScreen(
                match: <String, dynamic>{
                  'id': 'qm_match_custom',
                  'athleteAId': 'ath_red',
                  'athleteAName': 'Ali Red',
                  'athleteBId': 'ath_blue',
                  'athleteBName': 'Omar Blue',
                  'arm': 'RIGHT',
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Quick Entry'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('quick_entry_format_CUSTOM')));
        await tester.pumpAndSettle();

        // Increment winner to 4, loser to 3; further loser increments must stay capped at 3.
        await tester.tap(find.byKey(const ValueKey('quick_entry_custom_winner_inc')));
        await tester.pumpAndSettle();
        for (int i = 0; i < 5; i++) {
          await tester.tap(find.byKey(const ValueKey('quick_entry_custom_loser_inc')));
          await tester.pumpAndSettle();
        }
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('quick_entry_canonical_preview')),
            matching: find.text('4-3'),
          ),
          findsOneWidget,
        );

        // Decrementing winner cannot drop to <= loser (3).
        await tester.tap(find.byKey(const ValueKey('quick_entry_custom_winner_dec')));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('quick_entry_canonical_preview')),
            matching: find.text('4-3'),
          ),
          findsOneWidget,
        );

        // Flip winner to Blue -> canonical score becomes 3-4.
        await tester.tap(find.byKey(const ValueKey('quick_entry_winner_blue')));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('quick_entry_canonical_preview')),
            matching: find.text('3-4'),
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('QUICK-MATCH-01 — HoldAndSlideQrButton & OfficialQrPassSheet Scan Opponent', () {
    testWidgets(
      'quick tap calls onMyQr, long-press + release calls onMyQr, long-press + slide right calls onScanMatch',
      (tester) async {
        final hive = _InMemoryHiveStorage();
        int myQrCalls = 0;
        int scanMatchCalls = 0;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: Scaffold(
              body: Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.only(right: 24),
                  child: HoldAndSlideQrButton(
                    onMyQr: () => myQrCalls++,
                    onScanMatch: () => scanMatchCalls++,
                    hiveStorage: hive,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // One-time hint visible initially.
        expect(find.byKey(const ValueKey('arena_qr_hold_hint')), findsOneWidget);

        final btn = find.byKey(const ValueKey('arena_hero_qr_button'));

        // 1. Quick tap -> My QR, dismisses hint and persists in HiveStorage.
        await tester.tap(btn);
        await tester.pumpAndSettle();
        expect(myQrCalls, 1);
        expect(scanMatchCalls, 0);
        expect(find.byKey(const ValueKey('arena_qr_hold_hint')), findsNothing);
        expect(
          hive.getCachedData(HoldAndSlideQrButton.hintSeenStorageKey),
          isTrue,
        );

        // 2. Long press (~260ms) + release without sliding right -> My QR.
        final center = tester.getCenter(btn);
        final gesture1 = await tester.startGesture(center);
        await tester.pump(const Duration(milliseconds: 260));
        expect(find.byKey(const ValueKey('arena_qr_slide_menu')), findsOneWidget);
        expect(find.text('My QR'), findsOneWidget);
        expect(find.text('Scan Match'), findsOneWidget);
        await gesture1.up();
        await tester.pumpAndSettle();
        expect(myQrCalls, 2);
        expect(scanMatchCalls, 0);
        expect(find.byKey(const ValueKey('arena_qr_slide_menu')), findsNothing);

        // 3. Long press + slide right (>= 24px) + release -> Scan Match.
        final gesture2 = await tester.startGesture(center);
        await tester.pump(const Duration(milliseconds: 260));
        expect(find.byKey(const ValueKey('arena_qr_slide_menu')), findsOneWidget);
        await gesture2.moveBy(const Offset(42, 0));
        await tester.pump(const Duration(milliseconds: 80));
        await gesture2.up();
        await tester.pumpAndSettle();
        expect(myQrCalls, 2);
        expect(scanMatchCalls, 1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'honors ReducedMotion (disableAnimations: true) without errors',
      (tester) async {
        int scanMatchCalls = 0;

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.classicArena),
              home: Scaffold(
                body: Center(
                  child: HoldAndSlideQrButton(
                    onMyQr: () {},
                    onScanMatch: () => scanMatchCalls++,
                    showFirstTimeHint: false,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final btn = find.byKey(const ValueKey('arena_hero_qr_button'));
        final gesture = await tester.startGesture(tester.getCenter(btn));
        await tester.pump(const Duration(milliseconds: 260));
        expect(find.byKey(const ValueKey('arena_qr_slide_menu')), findsOneWidget);
        await gesture.moveBy(const Offset(40, 0));
        await tester.pump();
        await gesture.up();
        await tester.pump();

        expect(scanMatchCalls, 1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'OfficialQrPassSheet renders accessible Scan Opponent action when callback provided',
      (tester) async {
        int scanOpponentCalls = 0;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(
                (ref) => _FakeAuthNotifier(
                  AuthState(
                    status: AuthStatus.authenticated,
                    activeRole: 'ATHLETE',
                    userProfile: const <String, dynamic>{
                      'id': 'ath_profile_1',
                      'userId': 'user_qr_1',
                      'displayName': 'Hamad Latif',
                      'user': <String, dynamic>{
                        'id': 'user_qr_1',
                      },
                    },
                  ),
                ),
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: child!,
              ),
              home: Scaffold(
                body: OfficialQrPassSheet(
                  onScanOpponent: () => scanOpponentCalls++,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final scanBtn = find.byKey(const ValueKey<String>('qr_pass_scan_opponent_btn'));
        expect(scanBtn, findsOneWidget);
        await tester.tap(scanBtn);
        await tester.pumpAndSettle();
        expect(scanOpponentCalls, 1);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
