import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/home/widgets/discover_bounded_list.dart';

Widget _wrapWithTheme({
  required ArmSphereVisualTheme theme,
  required Widget child,
  bool disableAnimations = false,
}) {
  return MaterialApp(
    theme: AppTheme.themeFor(theme),
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(390, 844),
        disableAnimations: disableAnimations,
      ),
      child: Scaffold(
        body: child,
      ),
    ),
  );
}

void main() {
  group('computeDiscoverBoundedViewportHeight', () {
    test('computes exact height for 3 cards with default 8dp spacing', () {
      expect(
        computeDiscoverBoundedViewportHeight(
          maxVisibleItems: 3,
          estimatedItemHeight: 64.0,
        ),
        equals(208.0),
      );
    });

    test('computes exact height for 6 cards with custom spacing', () {
      expect(
        computeDiscoverBoundedViewportHeight(
          maxVisibleItems: 6,
          estimatedItemHeight: 70.0,
          itemSpacing: 10.0,
        ),
        equals(470.0),
      );
    });

    test('clamps invalid maxVisibleItems and small estimatedItemHeight safely',
        () {
      expect(
        computeDiscoverBoundedViewportHeight(
          maxVisibleItems: 0,
          estimatedItemHeight: 12.0,
        ),
        equals(36.0),
      );
    });
  });

  group('computeDiscoverVisibleWindow', () {
    test('returns 0..0 for empty list', () {
      final window = computeDiscoverVisibleWindow(
        scrollOffset: 0,
        maxScrollExtent: 0,
        itemCount: 0,
        maxVisibleItems: 3,
      );
      expect(window.start, equals(0));
      expect(window.end, equals(0));
    });

    test('returns 1..itemCount when list fits inside maxVisibleItems', () {
      final window = computeDiscoverVisibleWindow(
        scrollOffset: 0,
        maxScrollExtent: 0,
        itemCount: 2,
        maxVisibleItems: 3,
      );
      expect(window.start, equals(1));
      expect(window.end, equals(2));
    });

    test('tracks start, middle, and end windows accurately for large lists',
        () {
      final start = computeDiscoverVisibleWindow(
        scrollOffset: 0,
        maxScrollExtent: 1000,
        itemCount: 1000,
        maxVisibleItems: 3,
      );
      expect(start.start, equals(1));
      expect(start.end, equals(3));

      final mid = computeDiscoverVisibleWindow(
        scrollOffset: 500,
        maxScrollExtent: 1000,
        itemCount: 1000,
        maxVisibleItems: 3,
      );
      expect(mid.start, greaterThan(490));
      expect(mid.start, lessThan(510));
      expect(mid.end - mid.start, equals(2));

      final end = computeDiscoverVisibleWindow(
        scrollOffset: 1000,
        maxScrollExtent: 1000,
        itemCount: 1000,
        maxVisibleItems: 3,
      );
      expect(end.start, equals(998));
      expect(end.end, equals(1000));
    });
  });

  group('DiscoverBoundedSectionList', () {
    testWidgets('shrink-wraps 1..3 items with no scrollbar or counter',
        (tester) async {
      await tester.pumpWidget(
        _wrapWithTheme(
          theme: ArmSphereVisualTheme.forgedMythic,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: DiscoverBoundedSectionList(
              sectionKey: 'venues',
              itemCount: 1,
              maxVisibleItems: 3,
              estimatedItemHeight: 70.0,
              accentColor: const Color(0xFF4F9FD8),
              footer: const Text('Footer Note'),
              itemBuilder: (_, idx) => SizedBox(
                height: 60,
                child: Text('Venue #$idx'),
              ),
            ),
          ),
        ),
      );

      expect(
        find.byKey(const ValueKey<String>('discover_static_list_venues')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('discover_bounded_list_venues')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('discover_bounded_counter_venues')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('discover_bounded_top_venues')),
        findsNothing,
      );
      expect(find.text('Venue #0'), findsOneWidget);
      expect(find.text('Footer Note'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
    });

    testWidgets(
      'bounds height to 3 rows, scrolls lazily for 1000 items, updates counter, and jumps to top',
      (tester) async {
        final builtIndices = <int>{};
        await tester.pumpWidget(
          _wrapWithTheme(
            theme: ArmSphereVisualTheme.forgedMythic,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: DiscoverBoundedSectionList(
                sectionKey: 'top_rankings',
                itemCount: 1000,
                maxVisibleItems: 3,
                estimatedItemHeight: 64.0,
                accentColor: const Color(0xFFD9A648),
                itemBuilder: (_, idx) {
                  builtIndices.add(idx);
                  return SizedBox(
                    height: 64,
                    child: Card(
                      margin: EdgeInsets.zero,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text('Athlete #$idx'),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );

        final listFinder = find.byKey(
          const ValueKey<String>('discover_bounded_list_top_rankings'),
        );
        expect(listFinder, findsOneWidget);
        expect(
          tester.getSize(listFinder).height,
          equals(208.0),
        );
        expect(find.text('SHOWING 1–3 OF 1000'), findsOneWidget);
        expect(find.text('SCROLL · +997 MORE'), findsOneWidget);
        expect(
          builtIndices.length,
          lessThan(20),
          reason: 'ListView.separated must stay lazy even with 1000 athletes',
        );
        expect(find.byType(BackdropFilter), findsNothing);

        // Drag inside the rankings block to scroll only the inner list.
        await tester.drag(listFinder, const Offset(0, -400));
        await tester.pumpAndSettle();

        final topBtnFinder = find.byKey(
          const ValueKey<String>('discover_bounded_top_top_rankings'),
        );
        expect(topBtnFinder, findsOneWidget);
        expect(find.text('SHOWING 1–3 OF 1000'), findsNothing);

        await tester.tap(topBtnFinder);
        await tester.pumpAndSettle();

        expect(find.text('SHOWING 1–3 OF 1000'), findsOneWidget);
      },
    );

    testWidgets(
      'keeps outer page scrolling separate from inner bounded block scrolling',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final outerController = ScrollController();
        addTearDown(outerController.dispose);

        await tester.pumpWidget(
          _wrapWithTheme(
            theme: ArmSphereVisualTheme.classicArena,
            child: SingleChildScrollView(
              controller: outerController,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    DiscoverBoundedSectionList(
                      sectionKey: 'top_rankings',
                      itemCount: 20,
                      maxVisibleItems: 3,
                      estimatedItemHeight: 64.0,
                      accentColor: const Color(0xFFD62839),
                      itemBuilder: (_, idx) => SizedBox(
                        height: 64,
                        child: Text('Ranked #$idx'),
                      ),
                    ),
                    const SizedBox(
                      height: 900,
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: Padding(
                          padding: EdgeInsets.only(top: 24),
                          child: Text('Outside Area'),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        final innerFinder = find.byKey(
          const ValueKey<String>('discover_bounded_list_top_rankings'),
        );
        await tester.drag(innerFinder, const Offset(0, -180));
        await tester.pumpAndSettle();

        expect(outerController.offset, equals(0.0));
        expect(
          find.byKey(
            const ValueKey<String>('discover_bounded_top_top_rankings'),
          ),
          findsOneWidget,
        );

        await tester.drag(find.text('Outside Area'), const Offset(0, -300));
        await tester.pumpAndSettle();
        expect(outerController.offset, greaterThan(0.0));
      },
    );

    testWidgets('respects reduced motion when tapping TOP', (tester) async {
      await tester.pumpWidget(
        _wrapWithTheme(
          theme: ArmSphereVisualTheme.classicArena,
          disableAnimations: true,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: DiscoverBoundedSectionList(
              sectionKey: 'tournaments',
              itemCount: 12,
              maxVisibleItems: 3,
              estimatedItemHeight: 72.0,
              accentColor: const Color(0xFFD62839),
              itemBuilder: (_, idx) => SizedBox(
                height: 72,
                child: Text('Event #$idx'),
              ),
            ),
          ),
        ),
      );

      final listFinder = find.byKey(
        const ValueKey<String>('discover_bounded_list_tournaments'),
      );
      await tester.drag(listFinder, const Offset(0, -240));
      await tester.pump();

      final topBtn = find.byKey(
        const ValueKey<String>('discover_bounded_top_tournaments'),
      );
      expect(topBtn, findsOneWidget);

      await tester.tap(topBtn);
      await tester.pump();
      expect(find.text('SHOWING 1–3 OF 12'), findsOneWidget);
    });

    testWidgets('safely transitions from scrollable to static when list shrinks',
        (tester) async {
      int count = 10;
      late StateSetter updateState;

      await tester.pumpWidget(
        _wrapWithTheme(
          theme: ArmSphereVisualTheme.forgedMythic,
          child: StatefulBuilder(
            builder: (_, setState) {
              updateState = setState;
              return Padding(
                padding: const EdgeInsets.all(16),
                child: DiscoverBoundedSectionList(
                  sectionKey: 'dynamic_block',
                  itemCount: count,
                  maxVisibleItems: 3,
                  estimatedItemHeight: 64.0,
                  accentColor: const Color(0xFFD9A648),
                  itemBuilder: (_, idx) => SizedBox(
                    height: 64,
                    child: Text('Row #$idx'),
                  ),
                ),
              );
            },
          ),
        ),
      );

      expect(
        find.byKey(const ValueKey<String>('discover_bounded_list_dynamic_block')),
        findsOneWidget,
      );

      updateState(() {
        count = 2;
      });
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('discover_static_list_dynamic_block')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('discover_bounded_list_dynamic_block')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
