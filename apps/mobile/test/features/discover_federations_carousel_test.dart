import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/home/widgets/federations_carousel.dart';

Widget _wrap({
  required ArmSphereVisualTheme theme,
  required Widget child,
  bool disableAnimations = false,
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: AppTheme.themeFor(theme),
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(390, 844),
        disableAnimations: disableAnimations,
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(
        body: Center(
          child: SizedBox(
            width: 358,
            child: child,
          ),
        ),
      ),
    ),
  );
}

List<Map<String, dynamic>> _sampleOrgs(int count) {
  return List<Map<String, dynamic>>.generate(
    count,
    (i) => <String, dynamic>{
      'id': 'org_${i + 1}',
      'name': 'Federation ${i + 1} Armwrestling League',
      'abbreviation': 'F${i + 1}L',
      'city': i.isEven ? 'Lahore' : 'Karachi',
      'country': 'Pakistan',
      'activeEventsCount': i,
    },
  );
}

void main() {
  group('FederationsCarousel', () {
    testWidgets(
      'renders single organization cleanly without pagination dots or counter',
      (tester) async {
        String? tappedId;
        await tester.pumpWidget(
          _wrap(
            theme: ArmSphereVisualTheme.forgedMythic,
            child: FederationsCarousel(
              organizations: _sampleOrgs(1),
              onOpenOrganization: (id) => tappedId = id,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('federations_carousel_single')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('federations_carousel_pageview')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('federations_carousel_counter')),
          findsNothing,
        );
        expect(find.text('0 ACTIVE EVENTS'), findsOneWidget);
        expect(find.byType(BackdropFilter), findsNothing);

        await tester.tap(
          find.byKey(const ValueKey<String>('federations_carousel_card_org_1')),
        );
        await tester.pump();
        expect(tappedId, equals('org_1'));
      },
    );

    testWidgets(
      'swipes smoothly left-to-right, updates counter, dots, and steps via controls',
      (tester) async {
        String? tappedId;
        await tester.pumpWidget(
          _wrap(
            theme: ArmSphereVisualTheme.forgedMythic,
            child: FederationsCarousel(
              organizations: _sampleOrgs(4),
              onOpenOrganization: (id) => tappedId = id,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('federations_carousel_pageview')),
          findsOneWidget,
        );
        expect(find.text('01 / 04'), findsOneWidget);
        expect(find.text('1 ACTIVE EVENT'), findsOneWidget);
        expect(find.byType(BackdropFilter), findsNothing);

        // Swipe left to advance to second organization
        await tester.drag(
          find.byKey(const ValueKey<String>('federations_carousel_pageview')),
          const Offset(-320, 0),
        );
        await tester.pumpAndSettle();

        expect(find.text('02 / 04'), findsOneWidget);

        // Tap next chevron to advance to third organization
        await tester.tap(
          find.byKey(const ValueKey<String>('federations_carousel_next')),
        );
        await tester.pumpAndSettle();

        expect(find.text('03 / 04'), findsOneWidget);

        // Tap dot 3 (index 3 -> 4th org)
        await tester.tap(
          find.byKey(const ValueKey<String>('federations_carousel_dot_3')),
        );
        await tester.pumpAndSettle();

        expect(find.text('04 / 04'), findsOneWidget);

        // Tap active card to navigate
        await tester.tap(
          find.byKey(const ValueKey<String>('federations_carousel_card_org_4')),
        );
        await tester.pump();
        expect(tappedId, equals('org_4'));

        // Tap previous chevron
        await tester.tap(
          find.byKey(const ValueKey<String>('federations_carousel_prev')),
        );
        await tester.pumpAndSettle();

        expect(find.text('03 / 04'), findsOneWidget);
      },
    );

    testWidgets(
      'works in Classic Arena theme with reduced motion and 2.0x text scale without overflow',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            theme: ArmSphereVisualTheme.classicArena,
            disableAnimations: true,
            textScale: 2.0,
            child: FederationsCarousel(
              organizations: _sampleOrgs(10),
              onOpenOrganization: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('01 / 10'), findsOneWidget);
        expect(find.byType(BackdropFilter), findsNothing);

        await tester.tap(
          find.byKey(const ValueKey<String>('federations_carousel_next')),
        );
        await tester.pump();
        expect(find.text('02 / 10'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'handles shrinking list gracefully without out-of-range page index',
      (tester) async {
        List<Map<String, dynamic>> orgs = _sampleOrgs(4);
        late StateSetter updateState;

        await tester.pumpWidget(
          _wrap(
            theme: ArmSphereVisualTheme.forgedMythic,
            child: StatefulBuilder(
              builder: (_, setState) {
                updateState = setState;
                return FederationsCarousel(
                  organizations: orgs,
                  onOpenOrganization: (_) {},
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('federations_carousel_dot_3')),
        );
        await tester.pumpAndSettle();
        expect(find.text('04 / 04'), findsOneWidget);

        updateState(() {
          orgs = _sampleOrgs(2);
        });
        await tester.pumpAndSettle();

        expect(find.text('02 / 02'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
