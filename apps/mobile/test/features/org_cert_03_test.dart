import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/features/admin/utils/admin_console_helpers.dart';

void main() {
  group('ORG-CERT-03 — Issuer-Based Referee Helpers & Filters', () {
    test('kAdminRefereeIssuerFilters exposes issuer categories instead of legacy tiers', () {
      expect(
        kAdminRefereeIssuerFilters,
        equals(['', 'ARMSPHERE', 'ORGANIZATION', 'TEAM', 'REVOKED']),
      );
      expect(kAdminRefereeTierFilters, equals(kAdminRefereeIssuerFilters));
    });

    test('resolveRefereeIssuerType maps explicit issuerType and org/team fallbacks cleanly', () {
      expect(
        resolveRefereeIssuerType({'issuerType': 'ARMSPHERE'}),
        equals('ARMSPHERE'),
      );
      expect(
        resolveRefereeIssuerType({'issuerType': 'organization'}),
        equals('ORGANIZATION'),
      );
      expect(
        resolveRefereeIssuerType({'issuerType': 'TEAM'}),
        equals('TEAM'),
      );
      expect(
        resolveRefereeIssuerType({'issuingOrganizationId': 'org-pal-1'}),
        equals('ORGANIZATION'),
      );
      expect(
        resolveRefereeIssuerType({'issuingTeamId': 'team-1'}),
        equals('TEAM'),
      );
    });

    test('isRefereeCertificationRevoked detects revoked status accurately', () {
      expect(
        isRefereeCertificationRevoked({'certificationStatus': 'REVOKED'}),
        isTrue,
      );
      expect(
        isRefereeCertificationRevoked({'status': 'ACTIVE'}),
        isFalse,
      );
    });

    test('matchesRefereeIssuerFilter filters ARMSPHERE, ORGANIZATION, TEAM, REVOKED, and ALL', () {
      final armSphereRef = {
        'issuerType': 'ARMSPHERE',
        'certificationStatus': 'ACTIVE',
      };
      final orgRef = {
        'issuerType': 'ORGANIZATION',
        'issuingOrganizationName': 'Pakistan Armwrestling League',
        'certificationStatus': 'ACTIVE',
      };
      final teamRef = {
        'issuerType': 'TEAM',
        'issuingTeamName': 'Iron Grip Lahore',
        'certificationStatus': 'ACTIVE',
      };
      final revokedRef = {
        'issuerType': 'ORGANIZATION',
        'certificationStatus': 'REVOKED',
      };

      expect(matchesRefereeIssuerFilter(armSphereRef, ''), isTrue);
      expect(matchesRefereeIssuerFilter(armSphereRef, 'ARMSPHERE'), isTrue);
      expect(matchesRefereeIssuerFilter(armSphereRef, 'ORGANIZATION'), isFalse);

      expect(matchesRefereeIssuerFilter(orgRef, 'ORGANIZATION'), isTrue);
      expect(matchesRefereeIssuerFilter(orgRef, 'TEAM'), isFalse);

      expect(matchesRefereeIssuerFilter(teamRef, 'TEAM'), isTrue);
      expect(matchesRefereeIssuerFilter(teamRef, 'ARMSPHERE'), isFalse);

      expect(matchesRefereeIssuerFilter(revokedRef, 'REVOKED'), isTrue);
      expect(matchesRefereeIssuerFilter(orgRef, 'REVOKED'), isFalse);
    });

    test('resolveRefereeIssuerBadge formats badge labels without fake PROVINCIAL fallbacks', () {
      expect(
        resolveRefereeIssuerBadge({'badgeLabel': 'Certified by PAL'}),
        equals('Certified by PAL'),
      );
      expect(
        resolveRefereeIssuerBadge({'issuerType': 'ARMSPHERE'}),
        contains('ArmSphere'),
      );
      expect(
        resolveRefereeIssuerBadge({
          'issuerType': 'ORGANIZATION',
          'issuerDisplayName': 'Pakistan Armwrestling League',
        }),
        contains('Pakistan Armwrestling League'),
      );
      expect(
        resolveRefereeIssuerBadge({
          'issuerType': 'TEAM',
          'issuerDisplayName': 'Iron Grip Lahore',
        }),
        contains('Iron Grip Lahore'),
      );
      final uncertified = resolveRefereeIssuerBadge({});
      expect(uncertified.toUpperCase(), isNot(contains('PROVINCIAL')));
    });
  });
}
