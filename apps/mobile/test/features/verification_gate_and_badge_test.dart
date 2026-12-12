import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/theme/app_theme.dart';
import 'package:mobile/features/verification/models/verification_models.dart';
import 'package:mobile/features/verification/widgets/verification_status_widgets.dart';

void main() {
  group('WO-02 Unified Verification Badge Truthfulness', () {
    test('never reports Tier 2 Sanctioned when Tier 1 WhatsApp is unverified', () {
      final info = resolveAthleteVerificationBadge(
        status: VerificationStatusSummary.unverified(),
        isSelf: true,
      );
      expect(info.isTier2Sanctioned, isFalse);
      expect(info.label, 'VERIFY IDENTITY');
      expect(info.color, AppTheme.warning);
      expect(info.requiresAction, isTrue);
    });

    test('shows Tier 1 WhatsApp status (not green Verified) when CNIC is unverified', () {
      const summary = VerificationStatusSummary(
        phoneVerificationStatus: PhoneVerificationStatus.verified,
        identityVerificationStatus: IdentityVerificationStatus.unverified,
        officialEventEligible: false,
      );
      final info = resolveAthleteVerificationBadge(status: summary, isSelf: true);
      expect(info.isTier2Sanctioned, isFalse);
      expect(info.label, 'TIER 1 • VERIFY ID');
      expect(info.color, isNot(AppTheme.emerald));
      expect(info.requiresAction, isTrue);
    });

    test('shows Pending Review when CNIC is awaiting admin review', () {
      const summary = VerificationStatusSummary(
        phoneVerificationStatus: PhoneVerificationStatus.verified,
        identityVerificationStatus: IdentityVerificationStatus.pendingReview,
        officialEventEligible: false,
      );
      final info = resolveAthleteVerificationBadge(status: summary, isSelf: true);
      expect(info.isTier2Sanctioned, isFalse);
      expect(info.label, 'PENDING REVIEW');
      expect(info.color, AppTheme.warning);
    });

    test('shows crimson resubmission prompt on self profile when needs resubmission', () {
      const summary = VerificationStatusSummary(
        phoneVerificationStatus: PhoneVerificationStatus.verified,
        identityVerificationStatus: IdentityVerificationStatus.needsResubmission,
        officialEventEligible: false,
      );
      final selfInfo = resolveAthleteVerificationBadge(status: summary, isSelf: true);
      final publicInfo = resolveAthleteVerificationBadge(status: summary, isSelf: false);

      expect(selfInfo.label, 'RESUBMIT ID');
      expect(selfInfo.color, AppTheme.crimson);
      expect(selfInfo.requiresAction, isTrue);

      expect(publicInfo.label, 'UNVERIFIED');
      expect(publicInfo.requiresAction, isFalse);
    });

    test('shows emerald Tier 2 Sanctioned ONLY when both Tier 1 and Tier 2 are verified', () {
      const summary = VerificationStatusSummary(
        phoneVerificationStatus: PhoneVerificationStatus.verified,
        identityVerificationStatus: IdentityVerificationStatus.verified,
        officialEventEligible: true,
      );
      final info = resolveAthleteVerificationBadge(status: summary, isSelf: true);
      expect(info.isTier2Sanctioned, isTrue);
      expect(info.label, 'TIER 2 SANCTIONED');
      expect(info.color, AppTheme.emerald);
      expect(info.requiresAction, isFalse);
    });

    test('resolves identically from backend athlete profile map across Arena, Passport, and Dossier', () {
      final unverifiedProfile = <String, dynamic>{
        'phoneVerificationStatus': 'UNVERIFIED',
        'identityVerificationStatus': 'UNVERIFIED',
        'officialEventEligible': false,
      };
      final verifiedProfile = <String, dynamic>{
        'phoneVerificationStatus': 'VERIFIED',
        'identityVerificationStatus': 'VERIFIED',
        'officialEventEligible': true,
      };

      expect(
        resolveAthleteVerificationBadge(profileMap: unverifiedProfile, isSelf: false).isTier2Sanctioned,
        isFalse,
      );
      expect(
        resolveAthleteVerificationBadge(profileMap: verifiedProfile, isSelf: false).isTier2Sanctioned,
        isTrue,
      );
      expect(
        resolveAthleteVerificationBadge(profileMap: verifiedProfile, isSelf: false).label,
        'TIER 2 SANCTIONED',
      );
    });

    testWidgets('AthleteVerificationBadge renders tappable action on unverified self', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AthleteVerificationBadge.fromStatus(
              status: VerificationStatusSummary.unverified(),
              isSelf: true,
              onTap: () => tapped = true,
            ),
          ),
        ),
      );

      expect(find.text('VERIFY IDENTITY'), findsOneWidget);
      await tester.tap(find.text('VERIFY IDENTITY'));
      await tester.pumpAndSettle();
      expect(tapped, isTrue);
    });
  });
}
