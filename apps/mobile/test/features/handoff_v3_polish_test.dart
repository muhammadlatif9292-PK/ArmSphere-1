import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/providers/athlete_provider.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/utils/display_formatters.dart';
import 'package:mobile/core/widgets/full_screen_media_viewer.dart';
import 'package:mobile/core/widgets/organization_crest_avatar.dart';
import 'package:mobile/core/widgets/sync_status_pill.dart';
import 'package:mobile/features/match/models/match_dossier_models.dart';
import 'package:mobile/features/sharing/widgets/share_card_preview_sheet.dart';
import 'package:mobile/features/training/screens/techniques_coming_soon_screen.dart';

void main() {
  group('Handoff v3 — Display Formatters & Favorability Disambiguation', () {
    test('disambiguates shared first names in Tale of the Tape favorability', () {
      final fav = resolveTapeComparisonFavorability(
        redElo: 1047,
        blueElo: 1040,
        redName: 'Muhammad Hamad Latif',
        blueName: 'Muhammad Latif',
      );
      expect(fav.isEven, isFalse);
      expect(fav.redFavored, isTrue);
      expect(fav.eloDiff, 7);
      expect(fav.headline, isNot('Muhammad'));
      expect(fav.headline, contains('Hamad'));
    });

    test('preserves concise first name when competitors have distinct first names', () {
      final fav = resolveTapeComparisonFavorability(
        redElo: 1200,
        blueElo: 1120,
        redName: 'Zain Khan',
        blueName: 'Omar Butt',
      );
      expect(fav.headline, 'Zain');
    });

    test('normalizes verbose region names to compact tokens', () {
      expect(
        ArmSphereFormatters.formatCompactRegion('Khyber Pakhtunkhwa'),
        'KPK',
      );
      expect(ArmSphereFormatters.formatCompactRegion('kpk'), 'KPK');
      expect(
        ArmSphereFormatters.formatCompactRegion('Islamabad Capital Territory'),
        'Islamabad',
      );
      expect(
        ArmSphereFormatters.formatCompactRegion('Azad Jammu and Kashmir'),
        'AJK',
      );
      expect(ArmSphereFormatters.formatCompactRegion('Punjab'), 'Punjab');
    });
  });

  group('Handoff v3 — ShareCardPreviewSheet copy toggle', () {
    testWidgets('hides Copy Link when showCopyAction is false', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
          home: Scaffold(
            body: ShareCardPreviewSheet(
              sheetTitle: 'SHARE MATCHUP CARD',
              fileBaseName: 'matchup_test',
              shareCaption: 'Test caption',
              copyableUrl: 'https://armsphere.app/match/1',
              showCopyAction: false,
              cardBuilder: (_) => const SizedBox(
                width: 180,
                height: 320,
                child: ColoredBox(color: Colors.black),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('share_card_native_share_btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('share_card_save_image_btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('share_card_copy_action_btn')),
        findsNothing,
      );
    });
  });

  group('Handoff v3 — FullScreenMediaViewer & OrganizationCrestAvatar', () {
    testWidgets('opens viewer on crest tap and closes cleanly with zero BackdropFilter', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
          home: const Scaffold(
            body: Center(
              child: OrganizationCrestAvatar(
                organizationName: 'Pakistan Armwrestling League',
                abbreviation: 'PAL',
                size: 48,
                enableFullScreenViewer: true,
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byType(OrganizationCrestAvatar));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('full_screen_media_viewer')),
        findsOneWidget,
      );
      expect(find.text('Pakistan Armwrestling League'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsNothing);

      await tester.tap(find.byKey(const ValueKey<String>('media_viewer_close_btn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('full_screen_media_viewer')),
        findsNothing,
      );
    });

    testWidgets('FullScreenMediaViewer triggers optional action callback', (tester) async {
      bool tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
          home: FullScreenMediaViewer(
            title: 'Test Athlete',
            fallbackMonogram: 'TA',
            actionLabel: 'View Passport',
            onActionPressed: () => tapped = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('media_viewer_action_btn')));
      await tester.pumpAndSettle();
      expect(tapped, isTrue);
    });
  });

  group('Handoff v3 — SyncStatusPill & TechniquesComingSoonScreen', () {
    testWidgets('SyncStatusPill stays hidden when offline queue is empty/unavailable', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: const Scaffold(
              body: Center(child: SyncStatusPill()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('sync_pill_hidden')),
        findsOneWidget,
      );
    });

    testWidgets('TechniquesComingSoonScreen showcases TABLE CLASH 3D with zero discipline cards', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            athleteProfileProvider.overrideWith(
              () => _StubAthleteProfileNotifier(),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: const TechniquesComingSoonScreen(),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('TABLE CLASH 3D'), findsOneWidget);
      expect(find.text('Exercises & Techniques'), findsOneWidget);
      expect(find.text('Toproll'), findsNothing);
      expect(find.text('Backpressure'), findsNothing);
    });
  });
}

class _StubAthleteProfileNotifier extends AthleteProfileNotifier {
  @override
  Future<Map<String, dynamic>> build() async => const <String, dynamic>{
        'id': 'ath_stub_1',
      };
}
