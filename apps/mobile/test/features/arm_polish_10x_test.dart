import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/providers/organization_session_provider.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/core/widgets/hybrid_cradle_dock_painter.dart';
import 'package:mobile/core/widgets/premium_floating_nav_bar.dart';
import 'package:mobile/features/organization/screens/organization_onboarding_screen.dart';
import 'package:mobile/features/settings/screens/settings_hub_screens.dart';
import 'package:mobile/features/sharing/models/share_card_models.dart';

void main() {
  group('ARM-POLISH-10X — Pure helpers & visual contracts', () {
    test('ShareCardVisualStyle.classicTitanium renders concise Classic label', () {
      expect(ShareCardVisualStyle.classicTitanium.label, 'Classic');
      expect(ShareCardVisualStyle.forgedGold.label, 'Forged Gold');
      expect(ShareCardVisualStyle.noirAura.label, 'Noir Aura');
    });

    test('normalizeOrganizationSocialInput normalizes handles & domains and rejects unsafe schemes', () {
      expect(
        normalizeOrganizationSocialInput('tiktok', '@pal_official'),
        'https://www.tiktok.com/@pal_official',
      );
      expect(
        normalizeOrganizationSocialInput('youtube', '@pal_channel'),
        'https://www.youtube.com/@pal_channel',
      );
      expect(
        normalizeOrganizationSocialInput('instagram', '@pal_league'),
        'https://www.instagram.com/pal_league',
      );
      expect(
        normalizeOrganizationSocialInput('x', '@pal_x'),
        'https://x.com/pal_x',
      );
      expect(
        normalizeOrganizationSocialInput('website', 'armwrestling.pk'),
        'https://armwrestling.pk',
      );
      expect(
        normalizeOrganizationSocialInput('website', '   '),
        '',
      );
      expect(
        normalizeOrganizationSocialInput('website', 'javascript:alert(1)'),
        isNull,
      );
      expect(
        normalizeOrganizationSocialInput('instagram', 'data:text/html,evil'),
        isNull,
      );
      expect(
        normalizeOrganizationSocialInput('facebook', 'http://insecure.example.com'),
        isNull,
      );
    });

    test('OrganizationSessionState persists and filters only https socialLinks', () {
      final state = OrganizationSessionState.fromJson({
        'orgId': 'org_1',
        'orgName': 'Pakistan Armwrestling League',
        'socialLinks': {
          'tiktok': 'https://www.tiktok.com/@pal',
          'website': 'javascript:alert(1)',
          'instagram': 'https://www.instagram.com/pal',
        },
      });
      expect(state.socialLinks.keys.toSet(), {'tiktok', 'instagram'});
      expect(state.toJson()['socialLinks'], {
        'tiktok': 'https://www.tiktok.com/@pal',
        'instagram': 'https://www.instagram.com/pal',
      });
    });

    test('resolveSmartAccountRolesTile omits authorized roles subtitle/badge for multi-role and admin', () {
      final spec = resolveSmartAccountRolesTile(
        activeRole: 'ATHLETE',
        verifiedRoles: const ['ATHLETE', 'REFEREE', 'SYSTEM_ADMIN'],
        certifications: const [],
      );
      expect(spec.mode, SmartAccountRolesTileMode.multiRolePicker);
      expect(spec.title, 'Switch Role');
      expect(spec.subtitle, isNull);
      expect(spec.badgeCountLabel, isNull);
    });

    testWidgets('PremiumFloatingNavBar renders HybridCradleDockPainter with zero BackdropFilter', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeFor(ArmSphereVisualTheme.forgedMythic),
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: PremiumFloatingNavBar(
                currentIndex: 1,
                onTapTab: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(BackdropFilter), findsNothing);
      final paint = tester.widget<CustomPaint>(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is HybridCradleDockPainter,
        ),
      );
      expect((paint.painter! as HybridCradleDockPainter).normalizedIndex, closeTo(1.0, 0.01));
    });
  });
}
