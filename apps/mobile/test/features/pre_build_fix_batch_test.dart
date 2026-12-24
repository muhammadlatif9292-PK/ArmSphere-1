import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/api/dio_client.dart';
import 'package:dio/dio.dart';
import 'package:mobile/core/providers/theme_entitlements_provider.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/hold_to_peek_text.dart';
import 'package:mobile/core/widgets/sticky_bottom_action_bar.dart';
import 'package:mobile/features/auth/providers/auth_provider.dart';
import 'package:mobile/features/settings/screens/settings_hub_screens.dart';
import 'package:mobile/features/sharing/models/share_card_models.dart';
import 'package:mobile/features/sharing/widgets/shareable_fighter_card_widget.dart';

Widget _themed(Widget child, {ArmSphereVisualTheme theme = ArmSphereVisualTheme.forgedMythic}) {
  final tokens = theme == ArmSphereVisualTheme.forgedMythic
      ? ArmSphereThemeTokens.forgedMythic()
      : ArmSphereThemeTokens.classicArena();
  return MaterialApp(
    theme: ThemeData.dark().copyWith(extensions: <ThemeExtension<dynamic>>[tokens]),
    home: Scaffold(body: child),
  );
}

void main() {
  group('PRE-BUILD-FIX-BATCH — Core fixes & regressions', () {
    test('ApiException.fromResponse formats non-JSON 502 cleanly without raw Cloudflare text', () {
      final ex = ApiException.fromResponse(
        Response(
          requestOptions: RequestOptions(path: '/athletes/upload'),
          statusCode: 502,
          data: 'error code: 502',
        ),
      );
      expect(ex.status, 502);
      expect(ex.code, 'UPSTREAM_UNAVAILABLE');
      expect(ex.detail.contains('Unexpected response format'), isFalse);
      expect(ex.detail.contains('temporarily unavailable'), isTrue);
    });

    test('resolveSmartAccountRolesTile handles athlete-only, dual-role, and admin/3+ roles', () {
      final athleteOnly = resolveSmartAccountRolesTile(
        activeRole: 'ATHLETE',
        verifiedRoles: const ['ATHLETE'],
        certifications: const [],
      );
      expect(athleteOnly.mode, SmartAccountRolesTileMode.standard);
      expect(athleteOnly.title, 'Account Roles');

      final dualToRef = resolveSmartAccountRolesTile(
        activeRole: 'ATHLETE',
        verifiedRoles: const ['ATHLETE', 'REFEREE'],
        certifications: const [],
      );
      expect(dualToRef.mode, SmartAccountRolesTileMode.directSwitchToReferee);
      expect(dualToRef.title, 'Switch to Referee Role');
      expect(dualToRef.targetRole, 'REFEREE');

      final dualToAth = resolveSmartAccountRolesTile(
        activeRole: 'REFEREE',
        verifiedRoles: const ['ATHLETE', 'REFEREE'],
        certifications: const [],
      );
      expect(dualToAth.mode, SmartAccountRolesTileMode.directSwitchToAthlete);
      expect(dualToAth.title, 'Switch to Athlete Role');
      expect(dualToAth.targetRole, 'ATHLETE');

      final adminMulti = resolveSmartAccountRolesTile(
        activeRole: 'ATHLETE',
        verifiedRoles: const ['ATHLETE', 'REFEREE', 'SYSTEM_ADMIN'],
        certifications: const [],
      );
      expect(adminMulti.mode, SmartAccountRolesTileMode.multiRolePicker);
      expect(adminMulti.title, 'Switch Role');
      expect(adminMulti.subtitle, isNull);
      expect(adminMulti.badgeCountLabel, isNull);
    });

    test('isSystemAdminAuth detects SYSTEM_ADMIN and ADMIN across active/profile/verified roles', () {
      expect(
        isSystemAdminAuth(AuthState(
          status: AuthStatus.authenticated,
          activeRole: 'ATHLETE',
          verifiedRoles: const ['ATHLETE', 'SYSTEM_ADMIN'],
        )),
        isTrue,
      );
      expect(
        isSystemAdminAuth(AuthState(
          status: AuthStatus.authenticated,
          activeRole: 'ATHLETE',
          userProfile: const {'role': 'ATHLETE'},
          verifiedRoles: const ['ATHLETE'],
        )),
        isFalse,
      );
    });

    testWidgets('ShareableFighterCardWidget hides TIER 2 VERIFIED pill on Forged Gold & Noir Aura',
        (tester) async {
      const cardData = ShareableFighterCardData(
        publicAthleteId: 'ath_test_1',
        displayName: 'Muhammad Hamad',
        handle: '@hamad',
        verificationTierLabel: 'TIER 2 VERIFIED',
        isTier2Verified: true,
        landmark: RegionalLandmarkResolution(
          kind: RegionalLandmarkKind.obsidianFallback,
          assetPath: null,
          regionLabel: 'ArmSphere Obsidian',
        ),
      );

      for (final style in [
        ShareCardVisualStyle.forgedGold,
        ShareCardVisualStyle.noirAura,
      ]) {
        await tester.pumpWidget(
          _themed(
            Center(
              child: SizedBox(
                width: 320,
                child: ShareableFighterCardWidget(data: cardData, style: style),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('TIER 2 VERIFIED'), findsNothing);
        expect(find.byKey(const ValueKey<String>('fighter_card_verification_badge')), findsNothing);
      }
    });

    testWidgets('HoldToPeekText reveals full text in opaque popover on long-press', (tester) async {
      const fullText = 'Pakistan Armwrestling League — National Championship Qualifier';
      await tester.pumpWidget(
        _themed(
          const Center(
            child: SizedBox(
              width: 120,
              child: HoldToPeekText(
                fullText,
                label: 'Event',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('hold_to_peek_popover')), findsNothing);
      await tester.longPress(find.byType(HoldToPeekText));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('hold_to_peek_popover')), findsOneWidget);
      expect(find.text('EVENT'), findsOneWidget);
    });

    testWidgets('StickyBottomActionBar renders crisp Apply to Compete & Update Division CTAs',
        (tester) async {
      for (final label in ['Apply to Compete', 'Update Division']) {
        await tester.pumpWidget(
          ProviderScope(
            child: _themed(
              StickyBottomActionBar(
                primaryActionLabel: label,
                primaryActionIcon: Icons.bolt_rounded,
                onPrimaryAction: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(label), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  });
}
