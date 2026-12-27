import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/providers/athlete_provider.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/utils/image_upload_helper.dart';
import 'package:mobile/features/athlete/widgets/arena_upcoming_carousel.dart';
import 'package:mobile/features/athlete/widgets/next_competition_card.dart';
import 'package:mobile/features/sharing/services/share_card_export_service.dart';
import 'package:mobile/features/training/screens/techniques_coming_soon_screen.dart';

void main() {
  group('ArenaUpcomingCarousel & buildArenaCarouselSlides', () {
    final now = DateTime.utc(2026, 12, 24, 12, 0);

    test('prioritizes live registered event, live team war, upcoming registered, upcoming team war, then open tournaments and deduplicates', () {
      final slides = buildArenaCarouselSlides(
        now: now,
        activeRegistrations: const <NextCompetitionSummary>[
          NextCompetitionSummary(
            kind: NextCompetitionStateKind.registered,
            eventId: 'evt_reg_upcoming',
            registrationId: 'reg_1',
            title: 'Punjab Cup',
            locationLabel: 'Lahore',
            statusChipLabel: 'APPROVED',
            isLive: false,
          ),
          NextCompetitionSummary(
            kind: NextCompetitionStateKind.registered,
            eventId: 'evt_reg_live',
            registrationId: 'reg_2',
            title: 'Islamabad Open',
            locationLabel: 'Islamabad',
            statusChipLabel: 'LIVE',
            isLive: true,
          ),
        ],
        tournaments: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'evt_reg_live',
            'name': 'Islamabad Open Duplicate',
            'status': 'LIVE',
            'startDate': '2026-12-24T10:00:00Z',
          },
          <String, dynamic>{
            'id': 'evt_open_soon',
            'name': 'Karachi Invitational',
            'status': 'REGISTRATION_OPEN',
            'city': 'Karachi',
            'startDate': '2026-12-30T10:00:00Z',
          },
          <String, dynamic>{
            'id': 'evt_done',
            'name': 'Finished Cup',
            'status': 'COMPLETED',
            'startDate': '2026-12-01T10:00:00Z',
          },
        ],
        teamChallenges: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'war_done',
            'status': 'COMPLETED',
            'challengerTeam': <String, dynamic>{'name': 'Iron A'},
            'opponentTeam': <String, dynamic>{'name': 'Iron B'},
          },
          <String, dynamic>{
            'id': 'war_sched',
            'status': 'SCHEDULED',
            'mode': 'FRIENDLY',
            'scheduledAt': '2026-12-28T16:00:00Z',
            'challengerTeam': <String, dynamic>{'name': 'Alpha Titans'},
            'opponentTeam': <String, dynamic>{'name': 'Rawalpindi Grip'},
          },
          <String, dynamic>{
            'id': 'war_live',
            'status': 'IN_PROGRESS',
            'mode': 'OFFICIAL_RATED',
            'challengerScore': 2,
            'opponentScore': 1,
            'challengerTeam': <String, dynamic>{'name': 'Lahore Lions'},
            'opponentTeam': <String, dynamic>{'name': 'Karachi Kings'},
          },
          // Duplicate war id should be skipped
          <String, dynamic>{
            'id': 'war_live',
            'status': 'IN_PROGRESS',
          },
        ],
      );

      expect(
        slides.map((s) => s.keyId).toList(),
        equals(<String>[
          'reg_evt_reg_live',
          'war_war_live',
          'reg_evt_reg_upcoming',
          'war_war_sched',
          'evt_evt_open_soon',
        ]),
      );
    });

    test('returns clean standby slide only when zero events and zero team wars exist', () {
      final slides = buildArenaCarouselSlides(
        now: now,
        activeRegistrations: const <NextCompetitionSummary>[],
        tournaments: const <Map<String, dynamic>>[],
        teamChallenges: const <Map<String, dynamic>>[],
      );
      expect(slides.length, 1);
      expect(slides.first.kind, ArenaCarouselSlideKind.standby);
    });

    testWidgets('renders expanding dots, tabular slide counter, and responds to dot tap in both themes', (tester) async {
      final slides = buildArenaCarouselSlides(
        now: now,
        activeRegistrations: const <NextCompetitionSummary>[],
        tournaments: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'evt_1',
            'name': 'National Qualifier',
            'status': 'REGISTRATION_OPEN',
            'city': 'Lahore',
            'startDate': '2026-12-29T10:00:00Z',
          },
        ],
        teamChallenges: <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'war_1',
            'status': 'SCHEDULED',
            'mode': 'OFFICIAL_RATED',
            'challengerTeam': <String, dynamic>{'name': 'Club Alpha'},
            'opponentTeam': <String, dynamic>{'name': 'Club Beta'},
          },
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: ArenaUpcomingCarousel(slides: slides),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('arena_upcoming_carousel')), findsOneWidget);
      expect(find.text('01 / 02'), findsOneWidget);
      expect(find.text('Club Alpha'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('arena_carousel_dot_1')));
      await tester.pumpAndSettle();

      expect(find.text('02 / 02'), findsOneWidget);
      expect(find.text('National Qualifier'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('arena_carousel_prev')));
      await tester.pumpAndSettle();
      expect(find.text('01 / 02'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('arena_carousel_next')));
      await tester.pumpAndSettle();
      expect(find.text('02 / 02'), findsOneWidget);
    });
  });

  group('TechniquesComingSoonScreen TABLE CLASH 3D showcase', () {
    testWidgets('renders TABLE CLASH 3D & Exercises Coming Soon without discipline preview cards', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            athleteProfileProvider.overrideWith(
              () => _StubAthleteProfileNotifier(),
            ),
          ],
          child: const MaterialApp(
            home: TechniquesComingSoonScreen(),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const ValueKey('table_clash_3d_headline')), findsOneWidget);
      expect(find.text('TABLE CLASH 3D'), findsOneWidget);
      expect(find.text('Exercises & Techniques'), findsOneWidget);
      expect(find.text('COMING SOON'), findsOneWidget);
      expect(find.text('Toproll'), findsNothing);
      expect(find.text('Hook'), findsNothing);
    });
  });

  group('image_upload_helper', () {
    test('detects PNG, JPEG, WebP magic bytes and flags HEIC explicitly', () {
      final png = Uint8List.fromList(<int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D]);
      final jpg = Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]);
      final webp = Uint8List.fromList(<int>[0x52, 0x49, 0x46, 0x46, 0x24, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50]);
      final heic = Uint8List.fromList(<int>[0x00, 0x00, 0x00, 0x18, 0x66, 0x74, 0x79, 0x70, 0x68, 0x65, 0x69, 0x63]);

      expect(detectImageFormatForUpload(png, 'pic.bin').mimeType, 'image/png');
      expect(detectImageFormatForUpload(jpg, 'pic.bin').mimeType, 'image/jpeg');
      expect(detectImageFormatForUpload(webp, 'pic.bin').mimeType, 'image/webp');

      final heicRes = detectImageFormatForUpload(heic, 'IMG_001.HEIC');
      expect(heicRes.isSupported, isFalse);
      expect(heicRes.isHeicOrHeif, isTrue);
      expect(heicRes.errorMessage, contains('HEIC'));
    });

    test('normalizes uploaded filename extension to match canonical MIME type', () {
      expect(
        canonicalUploadFileName('IMG_1234.HEIC', 'image/jpeg', fallbackStem: 'avatar'),
        'IMG_1234.jpg',
      );
      expect(
        canonicalUploadFileName('folder/my logo.JPG', 'image/png', fallbackStem: 'logo'),
        'my_logo.png',
      );
      expect(
        canonicalUploadFileName('', 'image/webp', fallbackStem: 'athlete_avatar'),
        'athlete_avatar.webp',
      );
    });

    test('maps PlatformException permission codes into friendly messages', () {
      expect(
        formatImagePickerError(PlatformException(code: 'camera_access_denied')),
        contains('Camera permission'),
      );
      expect(
        formatImagePickerError(PlatformException(code: 'photo_access_denied')),
        contains('Photo library permission'),
      );
      expect(
        formatImagePickerError(PlatformException(code: 'already_active')),
        contains('already open'),
      );
    });
  });

  group('ShareCardExportService native error handling', () {
    const channel = MethodChannel('com.armsphere.mobile/share_cards');

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('surfaces PERMISSION_DENIED clearly instead of claiming unsupported platform', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(
          code: 'PERMISSION_DENIED',
          message: 'Storage permission is required to save share cards.',
        );
      });

      final res = await ShareCardExportService.platformDelegate.savePngToGallery(
        pngBytes: Uint8List.fromList(<int>[1, 2, 3]),
        fileName: 'card.png',
      );
      expect(res.success, isFalse);
      expect(res.unsupportedPlatform, isFalse);
      expect(res.message, contains('Storage permission'));
    });
  });
}

class _StubAthleteProfileNotifier extends AthleteProfileNotifier {
  @override
  Future<Map<String, dynamic>> build() async => const <String, dynamic>{
        'id': 'ath_stub_1',
      };
}
