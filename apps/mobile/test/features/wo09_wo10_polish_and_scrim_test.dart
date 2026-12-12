import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/widgets/arena_backdrop_scrim.dart';
import 'package:mobile/core/widgets/event_status_badge.dart';
import 'package:mobile/features/radar/providers/radar_provider.dart';

void main() {
  group('WO-09 ArenaBackdropScrim (zero BackdropFilter legibility scrim)', () {
    testWidgets('renders IgnorePointer + DecoratedBox without BackdropFilter', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                ArenaBackdropScrim(
                  topOpacity: 0.60,
                  midOpacity: 0.85,
                  bottomOpacity: 0.96,
                ),
                Center(child: Text('Foreground Content')),
              ],
            ),
          ),
        ),
      );

      expect(find.byType(ArenaBackdropScrim), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.text('Foreground Content'), findsOneWidget);
    });
  });

  group('WO-10 RadarFilterState quick category presets', () {
    test('Events quick preset isolates events & informal events', () {
      const base = RadarFilterState();
      final eventsOnly = base.copyWith(
        showEvents: true,
        showVenues: false,
        showAthletes: false,
        showBeacons: false,
        showInformalEvents: true,
      );

      expect(eventsOnly.showEvents, isTrue);
      expect(eventsOnly.showVenues, isFalse);
      expect(eventsOnly.showBeacons, isFalse);
      expect(eventsOnly.showAthletes, isFalse);
      expect(eventsOnly.hasActiveFilters, isTrue);
    });

    test('Venues quick preset isolates venues', () {
      const base = RadarFilterState();
      final venuesOnly = base.copyWith(
        showEvents: false,
        showVenues: true,
        showAthletes: false,
        showBeacons: false,
        showInformalEvents: false,
      );

      expect(venuesOnly.showVenues, isTrue);
      expect(venuesOnly.showEvents, isFalse);
      expect(venuesOnly.showBeacons, isFalse);
      expect(venuesOnly.hasActiveFilters, isTrue);
    });

    test('Beacons quick preset isolates beacons', () {
      const base = RadarFilterState();
      final beaconsOnly = base.copyWith(
        showEvents: false,
        showVenues: false,
        showAthletes: false,
        showBeacons: true,
        showInformalEvents: false,
      );

      expect(beaconsOnly.showBeacons, isTrue);
      expect(beaconsOnly.showEvents, isFalse);
      expect(beaconsOnly.showVenues, isFalse);
      expect(beaconsOnly.hasActiveFilters, isTrue);
    });

    test('All quick preset restores full radar visibility with no active filter flag', () {
      final filtered = const RadarFilterState().copyWith(
        showEvents: false,
        showVenues: false,
        showAthletes: false,
        showBeacons: true,
        showInformalEvents: false,
      );
      final restored = filtered.copyWith(
        showEvents: true,
        showVenues: true,
        showAthletes: true,
        showBeacons: true,
        showInformalEvents: true,
      );

      expect(restored.hasActiveFilters, isFalse);
      expect(restored.showEvents, isTrue);
      expect(restored.showVenues, isTrue);
      expect(restored.showBeacons, isTrue);
      expect(restored.showAthletes, isTrue);
    });
  });

  group('WO-08/09 EventStatusBadge semantic consistency', () {
    testWidgets('renders LIVE NOW badge with semantics', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: EventStatusBadge(status: 'IN_PROGRESS', compact: true),
          ),
        ),
      );

      expect(find.text('LIVE NOW'), findsOneWidget);
      expect(find.bySemanticsLabel('Event status: LIVE NOW'), findsOneWidget);
    });

    testWidgets('renders REGISTRATION OPEN badge cleanly', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: EventStatusBadge(status: 'REGISTRATION_OPEN'),
          ),
        ),
      );

      expect(find.text('REGISTRATION OPEN'), findsOneWidget);
    });
  });
}
