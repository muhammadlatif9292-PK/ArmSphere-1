import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/core/widgets/official_qr_pass_sheet.dart';
import 'package:mobile/features/tournament/services/tournament_offline_store.dart';
import 'package:mobile/features/verification/widgets/verification_status_widgets.dart';

void main() {
  group('WO-05 — Official Offline QR Pass & Credential Lifecycle', () {
    tearDown(() {
      OfflineQrPassCache.clearMemoryCache();
    });

    test('produces exact scanner-compatible ARMSPHERE-ATHLETE-QR payload', () {
      final derived = TournamentOfflineStore.buildSettingsIdentityQr({
        'id': 'ath_12345',
        'displayName': 'Sher Khan',
      });
      expect(derived, 'ARMSPHERE-ATHLETE-QR:ath_12345');

      final persisted = TournamentOfflineStore.buildSettingsIdentityQr({
        'id': 'ath_12345',
        'profileQrCode': 'ARMSPHERE-ATHLETE-QR:server-canonical-99',
      });
      expect(persisted, 'ARMSPHERE-ATHLETE-QR:server-canonical-99');
    });

    test('caches minimal-PII credential and enforces account-scoping + revocation', () async {
      final now = DateTime.utc(2026, 12, 12, 10, 0);
      final payload = OfflineQrPassPayload(
        userId: 'user_A',
        displayName: 'Bilal Ahmad',
        qrPayload: 'ARMSPHERE-ATHLETE-QR:user_A',
        verificationLabel: 'TIER 2 SANCTIONED',
        officialEventEligible: true,
        activeEventName: 'KPK Open Championship',
        activeDivisionLabel: 'SENIOR • 85kg • RIGHT',
        guestCount: 2,
        cachedAt: now,
        expiresAt: now.add(const Duration(days: 14)),
      );

      await OfflineQrPassCache.save(null, payload);

      // Loads for matching user
      final loaded = OfflineQrPassCache.load(null, expectedUserId: 'user_A');
      expect(loaded, isNotNull);
      expect(loaded!.qrPayload, 'ARMSPHERE-ATHLETE-QR:user_A');
      expect(loaded.guestCount, 2);
      expect(loaded.isUsableOffline(now: now.add(const Duration(hours: 2))), isTrue);
      expect(loaded.isStale(now: now.add(const Duration(hours: 2))), isFalse);

      // Rejects mismatched user (account switch isolation)
      expect(OfflineQrPassCache.load(null, expectedUserId: 'user_B'), isNull);

      // Stale after 24h, expired after 14d
      expect(loaded.isStale(now: now.add(const Duration(hours: 25))), isTrue);
      expect(loaded.isExpired(now: now.add(const Duration(days: 15))), isTrue);
      expect(loaded.isUsableOffline(now: now.add(const Duration(days: 15))), isFalse);

      // Purge on logout clears credential completely
      await OfflineQrPassCache.revokeAndClear(null);
      expect(OfflineQrPassCache.load(null, expectedUserId: 'user_A'), isNull);
    });

    test('JSON round-trip preserves fields and omits sensitive tokens/CNIC', () {
      final now = DateTime.utc(2026, 12, 12, 12, 0);
      final original = OfflineQrPassPayload(
        userId: 'user_77',
        displayName: 'Usman Ali',
        qrPayload: 'ARMSPHERE-ATHLETE-QR:user_77',
        verificationLabel: 'PHONE VERIFIED • ID NEEDED',
        officialEventEligible: false,
        cachedAt: now,
        expiresAt: now.add(const Duration(days: 14)),
      );
      final json = original.toJson();
      expect(json.containsKey('accessToken'), isFalse);
      expect(json.containsKey('cnic'), isFalse);
      expect(json.containsKey('phone'), isFalse);

      final restored = OfflineQrPassPayload.fromJson(json);
      expect(restored, isNotNull);
      expect(restored!.userId, original.userId);
      expect(restored.qrPayload, original.qrPayload);
      expect(restored.officialEventEligible, isFalse);
    });

    test(
      'resolveOfficialQrPassCredential prioritizes users.id over athletes.id for scanner compatibility',
      () {
        const badge = AthleteVerificationBadgeInfo(
          label: 'TIER 2 SANCTIONED',
          semanticLabel: 'Verified athlete',
          color: Colors.green,
          icon: Icons.verified,
          isTier2Sanctioned: true,
          requiresAction: false,
        );
        final resolved = resolveOfficialQrPassCredential(
          authUserProfile: {'id': 'user_canonical_1', 'displayName': 'Sher Khan'},
          athleteProfile: {'id': 'athlete_row_999', 'userId': 'user_canonical_1'},
          badge: badge,
          registrations: const [],
          tournaments: const [],
          hasLiveServerData: true,
          now: DateTime.utc(2026, 12, 12, 14, 0),
        );

        expect(resolved.payload.userId, 'user_canonical_1');
        expect(
          resolved.payload.qrPayload,
          'ARMSPHERE-ATHLETE-QR:user_canonical_1',
        );
        expect(resolved.payload.officialEventEligible, isTrue);
        expect(resolved.shouldPersistCache, isTrue);
      },
    );

    test(
      'resolveOfficialQrPassCredential excludes cancelled, withdrawn, revoked, and completed registrations',
      () {
        const badge = AthleteVerificationBadgeInfo(
          label: 'TIER 2 SANCTIONED',
          semanticLabel: 'Verified athlete',
          color: Colors.green,
          icon: Icons.verified,
          isTier2Sanctioned: true,
          requiresAction: false,
        );
        final resolved = resolveOfficialQrPassCredential(
          authUserProfile: {'id': 'user_2', 'displayName': 'Bilal Ahmad'},
          athleteProfile: {'id': 'ath_2', 'userId': 'user_2'},
          badge: badge,
          registrations: const [
            {
              'id': 'reg_cancelled',
              'eventId': 'evt_1',
              'eventName': 'Cancelled Open',
              'status': 'CANCELLED',
              'division': 'SENIOR',
            },
            {
              'id': 'reg_revoked',
              'eventId': 'evt_2',
              'eventName': 'Revoked Open',
              'status': 'REVOKED',
              'division': 'SENIOR',
            },
            {
              'id': 'reg_past',
              'eventId': 'evt_done',
              'eventName': 'Past Championship',
              'status': 'CONFIRMED',
              'division': 'SENIOR',
            },
          ],
          tournaments: const [
            {'id': 'evt_1', 'name': 'Cancelled Open', 'status': 'UPCOMING'},
            {'id': 'evt_2', 'name': 'Revoked Open', 'status': 'UPCOMING'},
            {'id': 'evt_done', 'name': 'Past Championship', 'status': 'COMPLETED'},
          ],
          hasLiveServerData: true,
          now: DateTime.utc(2026, 12, 12, 14, 0),
        );

        expect(resolved.payload.activeEventName, isNull);
        expect(resolved.payload.activeDivisionLabel, isNull);
        expect(resolved.payload.guestCount, 0);
      },
    );

    test(
      'resolveOfficialQrPassCredential targets preferredEventId / preferredRegistrationId when multiple entries exist',
      () {
        const badge = AthleteVerificationBadgeInfo(
          label: 'TIER 2 SANCTIONED',
          semanticLabel: 'Verified athlete',
          color: Colors.green,
          icon: Icons.verified,
          isTier2Sanctioned: true,
          requiresAction: false,
        );
        final resolved = resolveOfficialQrPassCredential(
          authUserProfile: {'id': 'user_3', 'displayName': 'Tariq'},
          athleteProfile: {'id': 'ath_3', 'userId': 'user_3'},
          badge: badge,
          registrations: const [
            {
              'id': 'reg_first',
              'eventId': 'evt_first',
              'eventName': 'Lahore Open',
              'status': 'CONFIRMED',
              'division': 'SENIOR',
              'weightClass': '85kg',
              'arm': 'RIGHT',
              'guestCount': 1,
            },
            {
              'id': 'reg_second',
              'eventId': 'evt_second',
              'eventName': 'KPK Open',
              'status': 'APPROVED',
              'division': 'PRO',
              'weightClass': '95kg',
              'arm': 'LEFT',
              'guestCount': 3,
            },
          ],
          tournaments: const [
            {'id': 'evt_first', 'name': 'Lahore Open', 'status': 'UPCOMING'},
            {'id': 'evt_second', 'name': 'KPK Open', 'status': 'UPCOMING'},
          ],
          hasLiveServerData: true,
          preferredEventId: 'evt_second',
          now: DateTime.utc(2026, 12, 12, 14, 0),
        );

        expect(resolved.payload.activeEventName, 'KPK Open');
        expect(resolved.payload.activeDivisionLabel, 'PRO • 95kg • LEFT');
        expect(resolved.payload.guestCount, 3);
      },
    );

    test(
      'resolveOfficialQrPassCredential preserves cachedAt/expiresAt offline so staleness and expiry evaluate truthfully',
      () {
        const badge = AthleteVerificationBadgeInfo(
          label: 'TIER 2 SANCTIONED',
          semanticLabel: 'Verified athlete',
          color: Colors.green,
          icon: Icons.verified,
          isTier2Sanctioned: true,
          requiresAction: false,
        );
        final cachedAt = DateTime.utc(2026, 11, 20, 10, 0);
        final existingCached = OfflineQrPassPayload(
          userId: 'user_4',
          displayName: 'Cached Athlete',
          qrPayload: 'ARMSPHERE-ATHLETE-QR:user_4',
          verificationLabel: 'TIER 2 SANCTIONED',
          officialEventEligible: true,
          activeEventName: 'Islamabad Cup',
          cachedAt: cachedAt,
          expiresAt: cachedAt.add(const Duration(days: 14)),
        );

        final resolved = resolveOfficialQrPassCredential(
          authUserProfile: {'id': 'user_4', 'displayName': 'Cached Athlete'},
          athleteProfile: null,
          badge: badge,
          registrations: const [],
          tournaments: const [],
          hasLiveServerData: false,
          existingCached: existingCached,
          now: DateTime.utc(2026, 12, 12, 14, 0),
        );

        expect(resolved.shouldPersistCache, isFalse);
        expect(resolved.payload.cachedAt, cachedAt);
        expect(
          resolved.payload.isExpired(now: DateTime.utc(2026, 12, 12, 14, 0)),
          isTrue,
        );
        expect(
          resolved.payload.isStale(now: DateTime.utc(2026, 12, 12, 14, 0)),
          isTrue,
        );
      },
    );
  });
}
