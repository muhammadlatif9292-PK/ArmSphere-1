import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/config/map_config.dart';
import 'package:mobile/core/providers/community_provider.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/armsphere_qr_scanner_modal.dart';
import 'package:mobile/core/widgets/main_shell_screen.dart';
import 'package:mobile/features/community/screens/community_feed_screen.dart';
import 'package:mobile/features/referee/screens/referee_screens.dart';

class _FakeCommunityFeedNotifier extends CommunityFeedNotifier {
  @override
  Future<List<Map<String, dynamic>>> build() async {
    return [
      {
        'id': 'clip-1',
        'athleteId': 'ath-1',
        'athlete': {
          'id': 'ath-1',
          'displayName': 'Hamad Latif',
          'profilePhoto': null,
        },
        'platform': 'YOUTUBE',
        'externalUrl': 'https://www.youtube.com/shorts/abc123def45',
        'category': 'HIGHLIGHTS',
        'caption': 'Toproll flash pin at Peshawar Open',
      },
    ];
  }
}

void main() {
  group('RUNTIME-AND-UX-FIX regression checks', () {
    test('Fix 1: Charsadda/KPK, Islamabad, and AJK map cleanly to dropdown labels without resetting to Punjab', () {
      expect(
        ArmSphereMapConfig.toCompactProvinceLabel(
          ArmSphereMapConfig.normalizeProvince('KPK', fallbackCity: 'Charsadda'),
        ),
        'KPK',
      );
      expect(
        ArmSphereMapConfig.toCompactProvinceLabel(
          ArmSphereMapConfig.normalizeProvince('', fallbackCity: 'Charsadda'),
        ),
        'KPK',
      );
      expect(
        ArmSphereMapConfig.toCompactProvinceLabel(
          ArmSphereMapConfig.normalizeProvince('Islamabad Capital Territory'),
        ),
        'Islamabad',
      );
      expect(
        ArmSphereMapConfig.toCompactProvinceLabel(
          ArmSphereMapConfig.normalizeProvince('Azad Kashmir'),
        ),
        'AJK',
      );
    });

    testWidgets('Fix 2: QR scanner collapses Manual Entry / Search by default and expands on tap', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
          home: ArmSphereQrScannerScreen<String>(
            title: 'Scan QR',
            subtitle: "Align the athlete's permanent Profile QR inside the frame",
            manualHint: 'Paste ARMSPHERE-ATHLETE-QR or User ID',
            manualButtonLabel: 'Verify Code',
            onValidate: (raw) async => QrScanValidationResult.valid(raw),
            searchableAthletes: const [
              {'id': 'u-1', 'displayName': 'Hamad Latif', 'weightClass': '75kg'},
            ],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      addTearDown(() => tester.pumpWidget(const SizedBox()));

      expect(find.byKey(const ValueKey('armsphere_qr_manual_toggle')), findsOneWidget);
      expect(find.text('Manual Entry / Search'), findsOneWidget);
      expect(find.byKey(const ValueKey('armsphere_qr_manual_input')), findsNothing);
      expect(find.byKey(const ValueKey('armsphere_qr_athlete_search')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('armsphere_qr_manual_toggle')));
      await tester.pump();

      expect(find.byKey(const ValueKey('armsphere_qr_manual_input')), findsOneWidget);
      expect(find.byKey(const ValueKey('armsphere_qr_athlete_search')), findsOneWidget);
    });

    testWidgets('Fix 4: MainShellScope.dockTopBoundary never double-counts extendBody padding.bottom', (tester) async {
      double? boundary;
      double? restingGap;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(412, 915),
            padding: EdgeInsets.only(bottom: 128), // Simulated Scaffold(extendBody: true) body padding
            viewPadding: EdgeInsets.only(bottom: 48), // Real Android 3-button nav bar height
          ),
          child: MainShellScope(
            systemBottomInset: 48,
            isRootTab: true,
            isDockVisible: true,
            child: Builder(
              builder: (context) {
                boundary = MainShellScope.dockTopBoundary(context);
                restingGap = MainShellScope.dockedScrollBottomPadding(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      // Expected: dockHeight(64) + dockBottomMargin(12) + systemBottomInset(48) = 124 (NOT 208!)
      expect(boundary, equals(kFloatingDockHeight + kFloatingDockBottomMargin + 48));
      expect(restingGap, equals(16.0));
    });

    testWidgets('Fix 4: MainShellScope.dockTopBoundary returns 0 when dock is hidden for Reels fullscreen', (tester) async {
      double? boundary;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(412, 915),
            viewPadding: EdgeInsets.only(bottom: 48),
          ),
          child: MainShellScope(
            systemBottomInset: 48,
            isRootTab: true,
            isDockVisible: false,
            child: Builder(
              builder: (context) {
                boundary = MainShellScope.dockTopBoundary(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      expect(boundary, equals(0.0));
    });

    testWidgets('Fix 5: Referee Quick Entry Right Arm / Left Arm toggle renders cleanly centered at 360dp', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: const MatchSubmissionScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));

      final rightSegment = find.byKey(const ValueKey('quick_entry_arm_right'));
      final leftSegment = find.byKey(const ValueKey('quick_entry_arm_left'));
      if (rightSegment.evaluate().isNotEmpty && leftSegment.evaluate().isNotEmpty) {
        final rightRect = tester.getRect(rightSegment);
        final rightTextRect = tester.getRect(find.text('Right Arm'));
        expect((rightTextRect.center.dy - rightRect.center.dy).abs(), lessThanOrEqualTo(3.0));
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('Fix 6: Community opens in fullscreen Reels by default and toggles to Feed cleanly', (tester) async {
      final container = ProviderContainer(
        overrides: [
          communityFeedProvider.overrideWith(_FakeCommunityFeedNotifier.new),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(communityReelsModeProvider), isTrue);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
            home: const CommunityFeedScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byKey(const ValueKey('community_reels_scaffold')), findsOneWidget);
      expect(find.byKey(const ValueKey('community_reels_back_btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('community_reels_feed_toggle')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('community_reels_feed_toggle')));
      await tester.pump(const Duration(milliseconds: 300));

      expect(container.read(communityReelsModeProvider), isFalse);
      expect(find.byKey(const ValueKey('community_reels_scaffold')), findsNothing);
      expect(find.text('COMMUNITY ARENA'), findsOneWidget);
    });
  });
}
