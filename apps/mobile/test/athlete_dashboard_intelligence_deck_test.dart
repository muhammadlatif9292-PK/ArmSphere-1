import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/providers/athlete_provider.dart';
import 'package:mobile/core/providers/live_matches_provider.dart';
import 'package:mobile/core/providers/rankings_provider.dart';
import 'package:mobile/core/providers/tournament_provider.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/athlete/screens/athlete_screens.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';

// ---------------------------------------------------------------------------
// Fakes (same shape as discovery_and_home_routing_test.dart)
// ---------------------------------------------------------------------------
class _TestAuthNotifier extends StateNotifier<AuthState>
    implements AuthNotifier {
  _TestAuthNotifier(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAthleteProfileNotifier extends AthleteProfileNotifier {
  final Map<String, dynamic> _profile;
  _FakeAthleteProfileNotifier(this._profile);

  @override
  Future<Map<String, dynamic>> build() async => _profile;
}

class _FakeLiveMatchesNotifier extends LiveMatchesNotifier {
  final List<Map<String, dynamic>> _matches;
  _FakeLiveMatchesNotifier([this._matches = const []]);

  @override
  Future<List<Map<String, dynamic>>> build() async => _matches;
}

class _FakeTournamentNotifier extends TournamentNotifier {
  final List<Map<String, dynamic>> _items;
  _FakeTournamentNotifier([this._items = const []]);

  @override
  Future<List<Map<String, dynamic>>> build() async => _items;
}

class _FakeRankingsNotifier extends RankingsNotifier {
  final List<Map<String, dynamic>> _items;
  _FakeRankingsNotifier([this._items = const []]);

  @override
  Future<List<Map<String, dynamic>>> build() async => _items;
}

const _labels = ['Recent Bouts', 'Tournaments', 'Global Top 3'];

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------
Future<void> _pumpTabBar(
  WidgetTester tester, {
  required double width,
  double textScale = 1.0,
  int selected = 0,
  ValueChanged<int>? onSelected,
}) {
  return tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: IntelligenceDeckTabBar(
              labels: _labels,
              selectedIndex: selected,
              onSelected: onSelected ?? (_) {},
            ),
          ),
        ),
      ),
    ),
  );
}

List<Rect> _tabRects(WidgetTester tester) {
  final tabs = find.descendant(
    of: find.byType(IntelligenceDeckTabBar),
    matching: find.byType(AnimatedContainer),
  );
  expect(tabs, findsNWidgets(3));
  return [for (var i = 0; i < 3; i++) tester.getRect(tabs.at(i))];
}

Semantics _semanticsFor(WidgetTester tester, String label) =>
    tester.widget<Semantics>(
      find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.label == label),
    );

Future<void> _pumpDashboard(
  WidgetTester tester, {
  double textScale = 1.0,
  double width = 360,
  double height = 740,
  EdgeInsets mediaQueryPadding = EdgeInsets.zero,
  Map<String, dynamic>? userProfile,
  Map<String, dynamic>? athleteProfile,
  List<Map<String, dynamic>>? matches,
  List<Map<String, dynamic>>? trainingLogs,
  List<Map<String, dynamic>>? prs,
  List<Map<String, dynamic>>? tournaments,
  List<Map<String, dynamic>>? rankings,
}) async {
  tester.view.physicalSize = Size(width * 2.0, height * 2.0);
  tester.view.devicePixelRatio = 2.0;

  final effectiveUserProfile = userProfile ??
      {'id': 'profile_1', 'displayName': 'Ali Khan', 'role': 'ATHLETE'};

  final effectiveAthleteProfile = athleteProfile ??
      {
        'id': 'profile_1',
        'rightArmElo': 1500,
        'leftArmElo': 1480,
        'armDominance': 'Right Arm',
        'isVerified': true,
      };

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authProvider.overrideWith((ref) => _TestAuthNotifier(
              AuthState(
                status: AuthStatus.authenticated,
                userProfile: effectiveUserProfile,
              ),
            )),
        athleteProfileProvider.overrideWith(
            () => _FakeAthleteProfileNotifier(effectiveAthleteProfile)),
        liveMatchesProvider
            .overrideWith(() => _FakeLiveMatchesNotifier(matches ?? [])),
        tournamentProvider
            .overrideWith(() => _FakeTournamentNotifier(tournaments ?? [])),
        rankingsProvider
            .overrideWith(() => _FakeRankingsNotifier(rankings ?? [])),
        trainingLogProvider('profile_1').overrideWith(
            (ref) async => trainingLogs ?? <Map<String, dynamic>>[]),
        trainingLogPRsProvider('profile_1')
            .overrideWith((ref) async => prs ?? <Map<String, dynamic>>[]),
      ],
      child: MaterialApp(
        theme: AppTheme.themeFor(ArmSphereVisualTheme.classicArena),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            padding: mediaQueryPadding,
          ),
          child: child!,
        ),
        home: const AthleteDashboardScreen(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _disposeDashboard(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
  tester.view.resetPhysicalSize();
  tester.view.resetDevicePixelRatio();
}

Finder _deckTab(String label) => find.descendant(
      of: find.byType(IntelligenceDeckTabBar),
      matching: find.text(label),
    );

void main() {
  group('IntelligenceDeckTabBar layout', () {
    // (available width, text scale). 296 is the real deck inner width on a
    // 360dp phone (360 - 2*16 screen padding - 2*16 card padding).
    const cases = <(double, double)>[
      (296, 1.0),
      (296, 1.4),
      (296, 2.0),
      (240, 1.0),
      (240, 1.4),
    ];

    for (final (width, scale) in cases) {
      testWidgets(
          'never overflows at ${width}dp, ${scale}x text; all tabs stay visible',
          (tester) async {
        await _pumpTabBar(tester, width: width, textScale: scale);

        expect(tester.takeException(), isNull);
        for (final label in _labels) {
          expect(find.text(label), findsOneWidget);
        }
        for (final rect in _tabRects(tester)) {
          expect(rect.left, greaterThanOrEqualTo(-0.01));
          expect(rect.right, lessThanOrEqualTo(width + 0.01));
        }
      });
    }

    testWidgets('uses one equal-width row when the labels fit', (tester) async {
      await _pumpTabBar(tester, width: 600);

      final rects = _tabRects(tester);
      expect(rects.map((r) => r.top.round()).toSet().length, 1,
          reason: 'single row');
      expect(rects[0].width, closeTo(rects[1].width, 0.5));
      expect(rects[1].width, closeTo(rects[2].width, 0.5));
    });

    testWidgets(
        'wraps onto further rows instead of overflowing when they do not fit',
        (tester) async {
      await _pumpTabBar(tester, width: 296);

      final rects = _tabRects(tester);
      expect(rects.map((r) => r.top.round()).toSet().length, greaterThan(1),
          reason: 'wrapped to a second row');
      expect(tester.takeException(), isNull);
    });

    testWidgets('every tab keeps a >=40dp touch target in both layouts',
        (tester) async {
      for (final width in [600.0, 296.0]) {
        await _pumpTabBar(tester, width: width);
        for (final rect in _tabRects(tester)) {
          expect(rect.height, greaterThanOrEqualTo(40.0),
              reason: 'width $width');
        }
      }
    });

    testWidgets('selecting a tab does not change any tab size or position',
        (tester) async {
      await _pumpTabBar(tester, width: 296, selected: 0);
      final before = _tabRects(tester);
      await _pumpTabBar(tester, width: 296, selected: 2);
      await tester.pumpAndSettle();
      final after = _tabRects(tester);
      expect(after, before);
    });
  });

  group('IntelligenceDeckTabBar behaviour', () {
    testWidgets('tapping a tab reports its index', (tester) async {
      final taps = <int>[];
      await _pumpTabBar(tester, width: 296, onSelected: taps.add);

      await tester.tap(find.text('Tournaments'));
      await tester.tap(find.text('Global Top 3'));
      await tester.tap(find.text('Recent Bouts'));

      expect(taps, [1, 2, 0]);
    });

    testWidgets('exposes button + selected semantics for every tab',
        (tester) async {
      final handle = tester.ensureSemantics();
      for (var selected = 0; selected < _labels.length; selected++) {
        await _pumpTabBar(tester, width: 296, selected: selected);
        for (var i = 0; i < _labels.length; i++) {
          final p = _semanticsFor(tester, _labels[i]).properties;
          expect(p.button, isTrue);
          expect(p.selected, i == selected,
              reason: '${_labels[i]} while tab $selected is active');
          expect(find.bySemanticsLabel(_labels[i]), findsOneWidget);
        }
      }
      handle.dispose();
    });
  });

  group('AthleteDashboardScreen intelligence deck + arm selector', () {
    testWidgets('deck tabs switch content and keep their labels (MYTH-03 2-tab deck)',
        (tester) async {
      await _pumpDashboard(tester);

      expect(find.byType(IntelligenceDeckTabBar), findsOneWidget);
      expect(_deckTab('Recent Bouts'), findsOneWidget);
      expect(_deckTab('Global Top 3'), findsOneWidget);
      expect(_deckTab('Tournaments'), findsNothing);
      expect(find.text('No verified bouts yet'), findsOneWidget);

      await tester.ensureVisible(_deckTab('Global Top 3'));
      await tester.pump();
      await tester.tap(_deckTab('Global Top 3'));
      await tester.pump();
      expect(find.text('Rankings data unavailable'), findsOneWidget);

      await tester.tap(_deckTab('Recent Bouts'));
      await tester.pump();
      expect(find.text('No verified bouts yet'), findsOneWidget);

      expect(tester.takeException(), isNull);
      await _disposeDashboard(tester);
    });

    testWidgets(
        'arm selector switches ELO, exposes semantics and has >=34dp targets',
        (tester) async {
      final handle = tester.ensureSemantics();
      await _pumpDashboard(tester);

      expect(find.text('1500'), findsOneWidget);
      expect(_semanticsFor(tester, 'Right arm').properties.selected, isTrue);
      expect(_semanticsFor(tester, 'Left arm').properties.selected, isFalse);

      final target = find.byKey(const ValueKey<String>('arena_arm_pill_left'));
      expect(tester.getSize(target).height, greaterThanOrEqualTo(34.0));

      await tester.ensureVisible(target);
      await tester.pump();
      await tester.tap(target);
      await tester.pumpAndSettle();

      expect(find.text('1480'), findsOneWidget);
      expect(find.text('1500'), findsOneWidget); // shown in alternate-arm strip
      expect(_semanticsFor(tester, 'Left arm').properties.selected, isTrue);
      expect(_semanticsFor(tester, 'Right arm').properties.selected, isFalse);

      expect(tester.takeException(), isNull);
      handle.dispose();
      await _disposeDashboard(tester);
    });

    testWidgets('discipline does not duplicate the word "Arm"', (tester) async {
      await _pumpDashboard(tester);

      expect(find.text('Right Arm'), findsOneWidget);
      expect(find.text('Right Arm Arm'), findsNothing);
      await _disposeDashboard(tester);
    });
  });

  group('MYTH-03 legacy redundant surfaces removed', () {
    for (final scale in [1.0, 1.4, 2.0]) {
      testWidgets('no Radar banner, Quick Commands, or Referee switch at ${scale}x text',
          (tester) async {
        await _pumpDashboard(tester, textScale: scale);
        expect(tester.takeException(), isNull);

        expect(find.text('SANCTIONED ARENA RADAR'), findsNothing);
        expect(find.text('QUICK COMMANDS'), findsNothing);
        expect(find.text('Switch to Referee Mode'), findsNothing);

        await _disposeDashboard(tester);
      });
    }
  });

  group('9-lift Training & PRs empty state and accessibility semantics', () {
    testWidgets(
        'shows 9 Armwrestling Lifts empty state without Big 5 copy and exposes tap semantics',
        (tester) async {
      final handle = tester.ensureSemantics();
      await _pumpDashboard(tester, trainingLogs: []);

      expect(find.text('9 Armwrestling Lifts'), findsOneWidget);
      expect(find.text('Log & track your 9 puller PRs'), findsOneWidget);
      expect(find.textContaining('Big 5'), findsNothing);

      expect(
        find.bySemanticsLabel(
            '9 Armwrestling Lifts. No sessions logged yet. Tap to open training log.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      handle.dispose();
      await _disposeDashboard(tester);
    });

    testWidgets('shows logged count when training logs populated',
        (tester) async {
      await _pumpDashboard(tester, trainingLogs: [
        {'id': '1', 'date': DateTime.now().toIso8601String()},
        {'id': '2', 'date': DateTime.now().toIso8601String()},
      ]);

      expect(find.text('2 Logged'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _disposeDashboard(tester);
    });

    for (final scale in [1.0, 1.4, 2.0]) {
      testWidgets('training card renders without overflow at ${scale}x text',
          (tester) async {
        await _pumpDashboard(tester, textScale: scale, trainingLogs: []);
        expect(tester.takeException(), isNull);
        expect(find.text('9 Armwrestling Lifts'), findsOneWidget);
        await _disposeDashboard(tester);
      });
    }
  });

  group('Recent bouts row with long opponent names', () {
    final longMatch = [
      {
        'id': 'match_long_01',
        'opponentName': 'Grandmaster Denis "The Beast" Cyplenkov-Rustamov',
        'winnerId': 'profile_1',
        'winMethod': 'PIN',
        'arm': 'RIGHT',
        'eloDelta': 120,
      }
    ];

    for (final scale in [1.0, 1.4, 2.0]) {
      testWidgets(
          'never overflows horizontally with long names at ${scale}x text',
          (tester) async {
        await _pumpDashboard(tester, textScale: scale, matches: longMatch);

        final eloTagFinder = find.text('+120 ELO');
        await tester.ensureVisible(eloTagFinder);
        await tester.pump();

        expect(eloTagFinder, findsOneWidget);
        expect(find.textContaining('Denis'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await _disposeDashboard(tester);
      });
    }
  });

  group('Truthful match outcomes and ELO calculation in Recent Bouts', () {
    testWidgets('unplayed fixture renders neutral symbol and omits ELO tag',
        (tester) async {
      final unplayedMatch = [
        {
          'id': 'match_unplayed_01',
          'opponentName': 'Denis Cyplenkov',
          'status': 'CONFIRMED',
          'arm': 'Right Arm',
        }
      ];

      await _pumpDashboard(tester, matches: unplayedMatch);

      final rowFinder = find.textContaining('Denis');
      await tester.ensureVisible(rowFinder);
      await tester.pump();

      // Renders neutral en-dash symbol
      expect(find.text('–'), findsOneWidget);
      // Never fabricates a win or loss
      expect(find.text('W'), findsNothing);
      expect(find.text('L'), findsNothing);
      // Omits fabricated ELO tag entirely within the bout row
      final boutRow =
          find.ancestor(of: rowFinder, matching: find.byType(Row)).first;
      expect(find.descendant(of: boutRow, matching: find.textContaining('ELO')),
          findsNothing);
      // Subtitle shows the real status (not a generic "MATCH" placeholder)
      // and formats discipline cleanly without .Arm duplication
      expect(find.text('CONFIRMED • Right Arm'), findsOneWidget);
      expect(find.text('MATCH • Right Arm'), findsNothing);

      expect(tester.takeException(), isNull);
      await _disposeDashboard(tester);
    });

    testWidgets('decided win renders W and positive ELO delta', (tester) async {
      final winMatch = [
        {
          'id': 'match_win_01',
          'opponentName': 'Michael Todd',
          'winnerId': 'profile_1',
          'winMethod': 'TOPROLL',
          'arm': 'RIGHT',
          'eloDelta': 24,
        }
      ];

      await _pumpDashboard(tester, matches: winMatch);

      final eloTagFinder = find.text('+24 ELO');
      await tester.ensureVisible(eloTagFinder);
      await tester.pump();

      expect(find.text('W'), findsOneWidget);
      expect(eloTagFinder, findsOneWidget);
      expect(find.text('TOPROLL • Right Arm'), findsOneWidget);

      expect(tester.takeException(), isNull);
      await _disposeDashboard(tester);
    });

    testWidgets('decided loss renders L and negative ELO delta',
        (tester) async {
      final lossMatch = [
        {
          'id': 'match_loss_01',
          'opponentName': 'Devon Larratt',
          'winnerId': 'profile_other',
          'winMethod': 'HOOK',
          'arm': 'Left Arm',
          'eloDelta': -14,
        }
      ];

      await _pumpDashboard(tester, matches: lossMatch);

      final eloTagFinder = find.text('-14 ELO');
      await tester.ensureVisible(eloTagFinder);
      await tester.pump();

      expect(find.text('L'), findsOneWidget);
      expect(eloTagFinder, findsOneWidget);
      expect(find.text('HOOK • Left Arm'), findsOneWidget);

      expect(tester.takeException(), isNull);
      await _disposeDashboard(tester);
    });

    testWidgets(
        'upcoming match with status CONFIRMED and winnerId does not display win/loss chip',
        (tester) async {
      final match = [
        {
          'id': 'match_upcoming_with_winner_01',
          'opponentName': 'Devon Larratt',
          'status': 'CONFIRMED',
          'winnerId': 'profile_1',
          'arm': 'Right Arm',
        }
      ];
      await _pumpDashboard(tester, matches: match);
      // Renders neutral en-dash symbol
      expect(find.text('–'), findsOneWidget);
      expect(find.text('W'), findsNothing);
      expect(find.text('L'), findsNothing);
      await _disposeDashboard(tester);
    });

    testWidgets(
        'in-progress match with winnerId does not display win/loss chip',
        (tester) async {
      final match = [
        {
          'id': 'match_in_progress_01',
          'opponentName': 'Levan Saginashvili',
          'status': 'IN_PROGRESS',
          'winnerId': 'profile_1',
          'arm': 'RIGHT',
        }
      ];
      await _pumpDashboard(tester, matches: match);
      expect(find.text('–'), findsOneWidget);
      expect(find.text('W'), findsNothing);
      expect(find.text('L'), findsNothing);
      await _disposeDashboard(tester);
    });

    testWidgets('match without arm data does not display Right Arm in bout row',
        (tester) async {
      final match = [
        {
          'id': 'match_no_arm_01',
          'opponentName': 'John Brzenk',
          'winMethod': 'PIN',
          // 'arm' is omitted
        }
      ];
      await _pumpDashboard(tester, matches: match);
      final pinFinder = find.text('PIN');
      expect(pinFinder, findsOneWidget);
      // Verify the bout row subtitle displays only 'PIN' and does not invent 'Right Arm'
      final boutRow =
          find.ancestor(of: pinFinder, matching: find.byType(Row)).first;
      expect(
          find.descendant(
              of: boutRow, matching: find.textContaining('Right Arm')),
          findsNothing);
      expect(find.descendant(of: boutRow, matching: find.textContaining('Arm')),
          findsNothing);
      await _disposeDashboard(tester);
    });

    testWidgets('normalized arm disciplines render with clean Title Case',
        (tester) async {
      final matches = [
        {
          'id': 'match_arm_01',
          'opponentName': 'Athlete A',
          'arm': 'RIGHT',
          'winMethod': 'HOOK',
        },
        {
          'id': 'match_arm_02',
          'opponentName': 'Athlete B',
          'arm': 'left',
          'winMethod': 'TOPROLL',
        },
        {
          'id': 'match_arm_03',
          'opponentName': 'Athlete C',
          'arm': 'Right Arm',
          'winMethod': 'PRESS',
        },
      ];
      await _pumpDashboard(tester, matches: matches);
      expect(find.text('HOOK • Right Arm'), findsOneWidget);
      expect(find.text('TOPROLL • Left Arm'), findsOneWidget);
      expect(find.text('PRESS • Right Arm'), findsOneWidget);
      // No raw uppercase 'RIGHT' in any bout row subtitle
      final boutsSection = find
          .ancestor(
              of: find.text('HOOK • Right Arm'), matching: find.byType(Column))
          .first;
      expect(
          find.descendant(
              of: boutsSection, matching: find.textContaining('RIGHT')),
          findsNothing);
      await _disposeDashboard(tester);
    });
  });

  group('Right-column badge and full-width ribbon alignment', () {
    testWidgets(
        'VERIFIED and ARMSPHERE ATHLETE badges sit inside the right 55% dossier zone leaving left 45% subject stage unobstructed',
        (tester) async {
      await _pumpDashboard(tester, width: 412);

      final heroCardRect = tester.getRect(
        find.byKey(const ValueKey('profile.athlete.dashboard_hero')),
      );
      final verifiedFinder = find.text('VERIFIED');
      final paffFinder = find.text('ARMSPHERE ATHLETE');

      final wrapFinder =
          find.ancestor(of: paffFinder, matching: find.byType(Wrap)).first;
      final wrapRect = tester.getRect(wrapFinder);
      final verifiedBadgeRect = tester.getRect(find
          .ancestor(of: verifiedFinder, matching: find.byType(Container))
          .first);
      final paffBadgeRect = tester.getRect(find
          .ancestor(of: paffFinder, matching: find.byType(Container))
          .first);

      // Both badges sit strictly on the right 55% dossier column (leaving left 45% silhouette unobstructed)
      expect(
        verifiedBadgeRect.left,
        greaterThanOrEqualTo(heroCardRect.left + heroCardRect.width * 0.42),
      );
      expect(
        paffBadgeRect.left,
        greaterThanOrEqualTo(heroCardRect.left + heroCardRect.width * 0.42),
      );
      expect(verifiedBadgeRect.left - wrapRect.left, lessThan(5.0));

      expect(tester.takeException(), isNull);
      await _disposeDashboard(tester);
    });

    testWidgets(
        'Athlete banner bio ribbon spans full width with inter-stat spacing exceeding wrap spacing',
        (tester) async {
      await _pumpDashboard(tester, width: 600);

      final ribbonRowFinder = find
          .ancestor(of: find.text('DISCIPLINE'), matching: find.byType(Row))
          .first;
      final ribbonRect = tester.getRect(ribbonRowFinder);

      // Render boxes of each individual bio stat column
      final rankRect = tester.getRect(find
          .ancestor(of: find.text('WORLD RANK'), matching: find.byType(Column))
          .first);
      final weightRect = tester.getRect(find
          .ancestor(of: find.text('WEIGHT'), matching: find.byType(Column))
          .first);
      final winRateRect = tester.getRect(find
          .ancestor(of: find.text('WIN RATE'), matching: find.byType(Column))
          .first);
      final disciplineRect = tester.getRect(find
          .ancestor(of: find.text('DISCIPLINE'), matching: find.byType(Column))
          .first);

      // Verify intended horizontal ordering and clean spacing across all 4 stats
      expect(rankRect.right, lessThan(weightRect.left));
      expect(weightRect.right, lessThan(winRateRect.left));
      expect(winRateRect.right, lessThan(disciplineRect.left));
      expect(weightRect.left - rankRect.right, greaterThanOrEqualTo(6.0));
      expect(winRateRect.left - weightRect.right, greaterThanOrEqualTo(6.0));
      expect(disciplineRect.left - winRateRect.right, greaterThanOrEqualTo(6.0));

      // Verify rendered text labels themselves are spaced well across the full width
      expect(
        tester.getRect(find.text('WEIGHT')).left -
            tester.getRect(find.text('WORLD RANK')).right,
        greaterThan(16.5),
      );
      expect(
        tester.getRect(find.text('WIN RATE')).left -
            tester.getRect(find.text('WEIGHT')).right,
        greaterThan(16.5),
      );
      expect(
        tester.getRect(find.text('DISCIPLINE')).left -
            tester.getRect(find.text('WIN RATE')).right,
        greaterThan(16.5),
      );

      // Left-most stat aligns with ribbon left edge; right-most stat reaches ribbon right edge
      expect(rankRect.left - ribbonRect.left, lessThan(5.0));
      expect(ribbonRect.right - disciplineRect.right, lessThan(5.0));

      expect(tester.takeException(), isNull);
      await _disposeDashboard(tester);
    });

    testWidgets(
        'Dynamic ELO row aligns rating to left, badge to right, and enforces inter-element gap',
        (tester) async {
      await _pumpDashboard(tester, width: 600);

      final eloNumFinder = find.text('1500');
      final eloBadgeFinder = find.text('OFFICIAL');

      final eloWrapFinder =
          find.ancestor(of: eloNumFinder, matching: find.byType(Wrap)).first;
      final eloWrapRect = tester.getRect(eloWrapFinder);
      final eloNumRect = tester.getRect(eloNumFinder);
      final eloBadgeRect = tester.getRect(find
          .ancestor(of: eloBadgeFinder, matching: find.byType(Container))
          .first);

      // Verify intended ordering: rating number precedes status badge
      expect(eloNumRect.right, lessThan(eloBadgeRect.left));

      // Assert meaningful minimum gap between rating and badge.
      expect(eloBadgeRect.left - eloNumRect.right, greaterThan(8.5));

      // ELO number sits at the left boundary of the wrap
      expect(eloNumRect.left - eloWrapRect.left, lessThan(5.0));
      // Official badge aligns with the right boundary of the wrap
      expect(eloWrapRect.right - eloBadgeRect.right, lessThan(5.0));

      expect(tester.takeException(), isNull);
      await _disposeDashboard(tester);
    });
  });

  group('Recovery card heading and accessibility', () {
    for (final scale in [1.0, 1.4, 2.0]) {
      testWidgets(
          'TRAINING & PRS heading layout, text integrity, and clamped scaling at ${scale}x text',
          (tester) async {
        await _pumpDashboard(tester, textScale: scale);

        final headingFinder = find.text('TRAINING & PRS');
        expect(headingFinder, findsOneWidget);

        // Asserts no FittedBox is used to artificially shrink the text
        expect(
          find.ancestor(of: headingFinder, matching: find.byType(FittedBox)),
          findsNothing,
        );

        // Inspect Text widget textScaler configuration directly
        final Text textWidget = tester.widget<Text>(headingFinder);
        expect(textWidget.textScaler, isNotNull);

        // Inspect RenderParagraph directly
        final RenderParagraph paragraph =
            tester.renderObject<RenderParagraph>(headingFinder);
        expect(paragraph.text.toPlainText(), 'TRAINING & PRS');

        // Check height and width: heading renders cleanly without overflowing
        expect(paragraph.size.height, greaterThan(0.0));
        expect(paragraph.size.width, greaterThan(0.0));

        // Assert effective scaling applied to the heading respects the intended maximum of 1.4x
        final effectiveScaleFactor = paragraph.textScaler.scale(10.0) / 10.0;
        final expectedScaleFactor = scale > 1.4 ? 1.4 : scale;
        expect(effectiveScaleFactor, closeTo(expectedScaleFactor, 0.001));

        // When system text scaling is 2.0x, verify that effective font size is clamped to 1.4x (11.9sp)
        // and strictly does not scale to unclamped 2.0x (17.0sp)
        if (scale == 2.0) {
          expect(paragraph.textScaler.scale(8.5), closeTo(11.9, 0.01));
          expect(paragraph.textScaler.scale(8.5), lessThan(17.0));
        }

        // Verifies the widget renders cleanly without layout exceptions or RenderFlex overflows;
        // the textScaler clamp verified above prevents font overscaling that caused mid-word breaking.
        expect(tester.takeException(), isNull);
        await _disposeDashboard(tester);
      });
    }

    testWidgets(
        'training card exposes SemanticsAction.tap and button flag in populated state',
        (tester) async {
      final handle = tester.ensureSemantics();
      await _pumpDashboard(tester, trainingLogs: [
        {'id': '1', 'date': DateTime.now().toIso8601String()},
      ]);

      final cardFinder = find.bySemanticsLabel(
        '1 training sessions logged. Today. Tap to view training log.',
      );
      expect(cardFinder, findsOneWidget);

      final semanticsData = tester.getSemantics(cardFinder).getSemanticsData();
      expect(semanticsData.hasAction(SemanticsAction.tap), isTrue);
      expect(semanticsData.flagsCollection.isButton, isTrue);

      expect(tester.takeException(), isNull);
      handle.dispose();
      await _disposeDashboard(tester);
    });

    testWidgets(
        'training card handles null/unparseable date without "nulld ago" in semantics',
        (tester) async {
      final handle = tester.ensureSemantics();
      await _pumpDashboard(tester, trainingLogs: [
        {'id': '1', 'date': null, 'createdAt': null},
      ]);

      final cardFinder = find.bySemanticsLabel(
        '1 training sessions logged. Activity tracked. Tap to view training log.',
      );
      expect(cardFinder, findsOneWidget);

      // Verify no string interpolation of 'null' exists anywhere in semantics
      expect(find.bySemanticsLabel(RegExp(r'null')), findsNothing);

      final semanticsData = tester.getSemantics(cardFinder).getSemanticsData();
      expect(semanticsData.hasAction(SemanticsAction.tap), isTrue);
      expect(semanticsData.flagsCollection.isButton, isTrue);

      expect(tester.takeException(), isNull);
      handle.dispose();
      await _disposeDashboard(tester);
    });

    testWidgets(
        'training card exposes SemanticsAction.tap and button flag in empty state',
        (tester) async {
      final handle = tester.ensureSemantics();
      await _pumpDashboard(tester, trainingLogs: []);

      final cardFinder = find.bySemanticsLabel(
        '9 Armwrestling Lifts. No sessions logged yet. Tap to open training log.',
      );
      expect(cardFinder, findsOneWidget);

      final semanticsData = tester.getSemantics(cardFinder).getSemanticsData();
      expect(semanticsData.hasAction(SemanticsAction.tap), isTrue);
      expect(semanticsData.flagsCollection.isButton, isTrue);

      expect(tester.takeException(), isNull);
      handle.dispose();
      await _disposeDashboard(tester);
    });
  });

  group('Titanium Luxe Stage 1 Athlete Identity Banner Refinements', () {
    testWidgets(
        'Athlete displayName uses static non-marquee 2-line wrap cleanly at 2.0x text scale on 360dp width',
        (tester) async {
      await _pumpDashboard(
        tester,
        width: 360,
        height: 740,
        textScale: 2.0,
        userProfile: {
          'id': 'profile_1',
          'displayName': 'Tariq "The Titan" Malik',
          'role': 'ATHLETE',
        },
      );

      final nameFinder = find.text('Tariq "The Titan" Malik');
      expect(nameFinder, findsOneWidget);

      final Text textWidget = tester.widget<Text>(nameFinder);
      expect(textWidget.maxLines, 2,
          reason: 'MYTH-03 static hero displayName wraps cleanly to 2 lines');

      final RenderParagraph paragraph =
          tester.renderObject<RenderParagraph>(nameFinder);
      expect(paragraph.size.height, greaterThan(0.0));
      expect(paragraph.size.width, greaterThan(0.0));
      expect(paragraph.size.width, lessThanOrEqualTo(360.0));

      expect(tester.takeException(), isNull,
          reason: 'No flex overflow at 2.0x font scale');
      await _disposeDashboard(tester);
    });

    testWidgets(
        'Podium rank (Rank 1) receives prestigious gold styling for watermark and rank stat',
        (tester) async {
      await _pumpDashboard(
        tester,
        athleteProfile: {
          'id': 'profile_1',
          'rank': '1',
          'rightArmElo': 2150,
          'leftArmElo': 1980,
          'armDominance': 'Right Arm',
        },
      );

      // Verify WORLD RANK stat value has gold styling
      final rankStatValueFinder = find.text('#1');
      expect(rankStatValueFinder, findsAtLeastNWidgets(1));

      // The watermark also has text '#1'
      final texts = tester.widgetList<Text>(rankStatValueFinder).toList();
      final ribbonText = texts.firstWhere(
        (t) => t.style?.fontSize == 14,
        orElse: () => texts.first,
      );
      expect(ribbonText.style?.color, AppTheme.goldLight);

      final watermarkText = texts.firstWhere(
        (t) => t.style?.fontSize == 115,
        orElse: () => texts.last,
      );
      expect(watermarkText.style?.color,
          AppTheme.goldPrimary.withValues(alpha: 0.04));

      expect(tester.takeException(), isNull);
      await _disposeDashboard(tester);
    });

    testWidgets(
        'Non-podium rank (Rank 14) receives standard textPrimary and white watermark styling',
        (tester) async {
      await _pumpDashboard(
        tester,
        athleteProfile: {
          'id': 'profile_1',
          'rank': '14',
          'rightArmElo': 1850,
          'leftArmElo': 1720,
          'armDominance': 'Right Arm',
        },
      );

      final rankStatValueFinder = find.text('#14');
      expect(rankStatValueFinder, findsAtLeastNWidgets(1));

      final texts = tester.widgetList<Text>(rankStatValueFinder).toList();
      final ribbonText = texts.firstWhere(
        (t) => t.style?.fontSize == 14,
        orElse: () => texts.first,
      );
      expect(ribbonText.style?.color, AppTheme.textPrimary);

      final watermarkText = texts.firstWhere(
        (t) => t.style?.fontSize == 115,
        orElse: () => texts.last,
      );
      expect(watermarkText.style?.color, Colors.white.withValues(alpha: 0.035));

      expect(tester.takeException(), isNull);
      await _disposeDashboard(tester);
    });

    testWidgets(
        'Badges use BeveledRectangleBorder shape decoration while preserving Container ancestry',
        (tester) async {
      await _pumpDashboard(tester, width: 412);

      final verifiedFinder = find.text('VERIFIED');
      final paffFinder = find.text('ARMSPHERE ATHLETE');

      final verifiedContainer = tester.widget<Container>(
        find
            .ancestor(of: verifiedFinder, matching: find.byType(Container))
            .first,
      );
      final paffContainer = tester.widget<Container>(
        find.ancestor(of: paffFinder, matching: find.byType(Container)).first,
      );

      expect(verifiedContainer.decoration, isA<ShapeDecoration>());
      final verifiedDec = verifiedContainer.decoration as ShapeDecoration;
      expect(verifiedDec.shape, isA<BeveledRectangleBorder>());

      expect(paffContainer.decoration, isA<ShapeDecoration>());
      final paffDec = paffContainer.decoration as ShapeDecoration;
      expect(paffDec.shape, isA<BeveledRectangleBorder>());

      expect(tester.takeException(), isNull);
      await _disposeDashboard(tester);
    });
  });

  // ---------------------------------------------------------------------------
  // Stage 2: dual-arm ELO rail + 9-lift Training & PRs card
  // ---------------------------------------------------------------------------
  group('Stage 2 dual-arm ELO rail and training preview', () {
    testWidgets('ELO rail no longer draws a fake trend line', (tester) async {
      await _pumpDashboard(tester);
      expect(
        find.byWidgetPredicate((w) =>
            w is CustomPaint &&
            w.painter != null &&
            w.painter.runtimeType.toString() == '_SparklineWirePainter'),
        findsNothing,
      );
      await _disposeDashboard(tester);
    });

    testWidgets('delta chip uses an icon, not a font glyph', (tester) async {
      await _pumpDashboard(tester, athleteProfile: {
        'id': 'profile_1',
        'rightArmElo': 2150,
        'leftArmElo': 1980,
        'eloDelta': 18,
      });
      expect(find.text('▲ +18'), findsNothing);
      expect(find.text('+18'), findsWidgets);
      expect(find.byIcon(Icons.arrow_drop_up_rounded), findsWidgets);
      await _disposeDashboard(tester);

      await _pumpDashboard(tester, athleteProfile: {
        'id': 'profile_1',
        'rightArmElo': 2150,
        'leftArmElo': 1980,
        'eloDelta': -12,
      });
      expect(find.text('-12'), findsWidgets);
      expect(find.byIcon(Icons.arrow_drop_down_rounded), findsWidgets);
      await _disposeDashboard(tester);
    });

    testWidgets(
        'shows the other arm\'s real rating, and never a fallback rating',
        (tester) async {
      await _pumpDashboard(tester, athleteProfile: {
        'id': 'profile_1',
        'rightArmElo': 2150,
        'leftArmElo': 1980,
      });
      expect(find.text('1980'), findsOneWidget);

      final leftPill = find.byKey(const ValueKey<String>('arena_arm_pill_left'));
      await tester.ensureVisible(leftPill);
      await tester.pump();
      await tester.tap(leftPill);
      await tester.pumpAndSettle();
      expect(find.text('2150'), findsOneWidget);
      await _disposeDashboard(tester);

      // Only the right-arm rating exists; the generic rating must not be
      // presented as the left arm's.
      await _pumpDashboard(tester, athleteProfile: {
        'id': 'profile_1',
        'rightArmElo': 2150,
        'eloRating': 1400,
      });
      expect(find.text('1400'), findsNothing);
      await _disposeDashboard(tester);
    });

    testWidgets('populated Training card stacks icon over text at large scales',
        (tester) async {
      final logs = [
        {'date': DateTime.now().toIso8601String(), 'exercise': 'curl'},
        {'date': DateTime.now().toIso8601String(), 'exercise': 'wrist'},
      ];
      Finder badge() => find
          .ancestor(
            of: find.byIcon(Icons.fitness_center_rounded),
            matching: find.byType(Container),
          )
          .first;

      await _pumpDashboard(tester, trainingLogs: logs);
      await tester.ensureVisible(find.text('2 Logged'));
      await tester.pump();
      var icon = tester.getRect(badge());
      var text = tester.getRect(find.text('2 Logged'));
      expect(icon.right <= text.left, isTrue,
          reason: 'icon beside text at 1.0x');
      await _disposeDashboard(tester);

      for (final scale in [1.4, 2.0]) {
        await _pumpDashboard(tester, textScale: scale, trainingLogs: logs);
        await tester.ensureVisible(find.text('2 Logged'));
        await tester.pump();
        icon = tester.getRect(badge());
        text = tester.getRect(find.text('2 Logged'));
        expect(icon.bottom <= text.top, isTrue,
            reason: 'icon above text at ${scale}x');
        expect(tester.takeException(), isNull, reason: '${scale}x');
        await _disposeDashboard(tester);
      }
    });

    testWidgets(
        'Next Competition card and ELO rail survive 1.0x / 1.4x / 2.0x on a 360dp phone',
        (tester) async {
      for (final scale in [1.0, 1.4, 2.0]) {
        await _pumpDashboard(tester, textScale: scale, tournaments: [
          {
            'id': 'evt_1',
            'name': 'East vs West 12',
            'status': 'REGISTRATION_OPEN',
            'startDate': DateTime.now()
                .add(const Duration(days: 10))
                .toIso8601String(),
          },
        ]);
        expect(tester.takeException(), isNull, reason: '${scale}x');
        await _disposeDashboard(tester);
      }
    });
  });

  // ---------------------------------------------------------------------------
  // Stage 3: Intelligence Deck + match history presentation
  // ---------------------------------------------------------------------------
  group('Stage 3 intelligence deck + match history', () {
    final history = <Map<String, dynamic>>[
      {
        'id': 'h1',
        'status': 'COMPLETED',
        'winnerId': 'profile_1',
        'athleteAId': 'profile_1',
        'athleteBName': 'Denis Cyplenkov',
        'winMethod': 'TOPROLL',
        'arm': 'Right Arm',
        'eloDelta': 24,
      },
      {
        'id': 'h2',
        'status': 'COMPLETED',
        'winnerId': 'rival_1',
        'athleteAId': 'profile_1',
        'athleteBName': 'Devon Larratt',
        'winMethod': 'HOOK',
        'arm': 'Left Arm',
        'eloDelta': -14,
      },
      {
        'id': 'h3',
        'status': 'SCHEDULED',
        'athleteAId': 'profile_1',
        'athleteBName': 'John Brzenk',
        'arm': 'Right Arm',
      },
    ];

    Finder semanticsStartingWith(String prefix) => find.byWidgetPredicate(
        (w) => w is Semantics && (w.properties.label ?? '').startsWith(prefix));

    testWidgets('deck tabs use the bevelled plate shape (2 MYTH-03 tabs)', (tester) async {
      await _pumpDashboard(tester);
      final tabs = find.descendant(
        of: find.byType(IntelligenceDeckTabBar),
        matching: find.byType(AnimatedContainer),
      );
      expect(tabs, findsNWidgets(2));
      for (var i = 0; i < 2; i++) {
        final decoration =
            tester.widget<AnimatedContainer>(tabs.at(i)).decoration;
        expect(decoration, isA<ShapeDecoration>());
        expect((decoration as ShapeDecoration).shape,
            isA<BeveledRectangleBorder>());
      }
      // The deck sits in a Stack so it can carry the specular top rim.
      expect(
        find.ancestor(
            of: find.byType(IntelligenceDeckTabBar),
            matching: find.byType(Stack)),
        findsWidgets,
      );
      await _disposeDashboard(tester);
    });

    testWidgets(
        'bout rows show real outcome, method and status; nothing invented',
        (tester) async {
      await _pumpDashboard(tester, matches: history);
      await tester.ensureVisible(find.text('vs Denis Cyplenkov'));
      await tester.pump();

      expect(find.text('TOPROLL • Right Arm'), findsOneWidget);
      expect(find.text('HOOK • Left Arm'), findsOneWidget);
      expect(find.text('SCHEDULED • Right Arm'), findsOneWidget);
      expect(find.text('MATCH'), findsNothing);
      expect(find.text('+24 ELO'), findsOneWidget);
      expect(find.text('-14 ELO'), findsOneWidget);

      expect(semanticsStartingWith('Win versus Denis Cyplenkov, +24 ELO'),
          findsOneWidget);
      expect(semanticsStartingWith('Loss versus Devon Larratt, -14 ELO'),
          findsOneWidget);
      expect(semanticsStartingWith('Upcoming bout versus John Brzenk'),
          findsOneWidget);
      await _disposeDashboard(tester);
    });

    testWidgets(
        'a decided bout without method or arm shows no placeholder subtitle',
        (tester) async {
      await _pumpDashboard(tester, matches: [
        {
          'id': 'bare',
          'status': 'COMPLETED',
          'winnerId': 'profile_1',
          'athleteAId': 'profile_1',
          'athleteBName': 'Solo Rival',
        },
      ]);
      await tester.ensureVisible(find.text('vs Solo Rival'));
      await tester.pump();
      expect(find.text('MATCH'), findsNothing);
      final row = find
          .ancestor(of: find.text('vs Solo Rival'), matching: find.byType(Row))
          .first;
      expect(find.descendant(of: row, matching: find.textContaining('•')),
          findsNothing);
      await _disposeDashboard(tester);
    });

    testWidgets(
        'ELO tag sits beside the name normally and drops below it at large text',
        (tester) async {
      await _pumpDashboard(tester, matches: history);
      await tester.ensureVisible(find.text('vs Denis Cyplenkov'));
      await tester.pump();
      var title = tester.getRect(find.text('vs Denis Cyplenkov'));
      var tag = tester.getRect(find.text('+24 ELO'));
      expect(tag.left >= title.right, isTrue,
          reason: 'beside the name at 1.0x');
      await _disposeDashboard(tester);

      await _pumpDashboard(tester, textScale: 2.0, matches: history);
      await tester.ensureVisible(find.text('vs Denis Cyplenkov'));
      await tester.pump();
      title = tester.getRect(find.text('vs Denis Cyplenkov'));
      tag = tester.getRect(find.text('+24 ELO'));
      expect(tag.top >= title.bottom, isTrue, reason: 'under the name at 2.0x');
      expect(tester.takeException(), isNull);
      await _disposeDashboard(tester);
    });

    testWidgets(
        'ranking rows show real ELO and club only; no "-- ELO" or "Independent"',
        (tester) async {
      await _pumpDashboard(tester, rankings: [
        {
          'athleteName': 'John Brzenk',
          'eloRating': 2150,
          'clubName': 'Salt Lake Arm'
        },
        {'athleteName': 'Levan Saginashvili'},
        {'athleteName': 'Devon Larratt', 'points': 2120},
      ]);
      await tester.ensureVisible(_deckTab('Global Top 3'));
      await tester.pump();
      await tester.tap(_deckTab('Global Top 3'));
      await tester.pump();

      expect(find.text('2150'), findsOneWidget);
      expect(find.text('2120'), findsOneWidget);
      expect(find.text('ELO'), findsNWidgets(2),
          reason: 'only rows that have a rating');
      expect(find.text('-- ELO'), findsNothing);
      expect(find.text('Independent'), findsNothing);
      expect(find.text('Salt Lake Arm'), findsOneWidget);
      expect(
          semanticsStartingWith('Rank 1, John Brzenk, Salt Lake Arm, 2150 Elo'),
          findsOneWidget);
      expect(
          find.byWidgetPredicate((w) =>
              w is Semantics &&
              w.properties.label == 'Rank 2, Levan Saginashvili'),
          findsOneWidget);
      await _disposeDashboard(tester);
    });

    testWidgets('both MYTH-03 activity tabs survive 1.0x / 1.4x / 2.0x on a 360dp phone',
        (tester) async {
      const myth03Tabs = ['Recent Bouts', 'Global Top 3'];
      for (final scale in [1.0, 1.4, 2.0]) {
        for (final tab in myth03Tabs) {
          await _pumpDashboard(
            tester,
            textScale: scale,
            matches: history,
            rankings: [
              {
                'athleteName': 'John Brzenk',
                'eloRating': 2150,
                'clubName': 'Salt Lake Arm'
              },
              {'athleteName': 'Levan Saginashvili'},
            ],
          );
          await tester.ensureVisible(_deckTab(tab));
          await tester.pump();
          await tester.tap(_deckTab(tab));
          await tester.pump();
          expect(tester.takeException(), isNull, reason: '$tab @ ${scale}x');
          await _disposeDashboard(tester);
        }
      }
    });
  });
}
