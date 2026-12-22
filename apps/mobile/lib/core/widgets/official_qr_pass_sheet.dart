import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/providers/auth_provider.dart';
import '../../features/tournament/services/tournament_offline_store.dart';
import '../../features/tournament/widgets/pkr_payment_widgets.dart';
import '../../features/verification/providers/verification_provider.dart';
import '../../features/verification/widgets/verification_status_widgets.dart';
import '../providers/athlete_provider.dart';
import '../providers/dependency_providers.dart';
import '../providers/tournament_provider.dart';
import '../storage/hive_storage.dart';
import '../theme/app_theme.dart';
import 'crystal_toast.dart';
import 'profile_qr_matrix_view.dart';

/// Minimal-PII offline QR credential cached for venue weigh-in and table check-in
/// when cellular reception drops inside indoor arenas.
class OfflineQrPassPayload {
  final String userId;
  final String displayName;
  final String qrPayload;
  final String verificationLabel;
  final bool officialEventEligible;
  final String? activeEventName;
  final String? activeDivisionLabel;
  final String? activePaymentStatusLabel;
  final bool activePaymentCleared;
  final int guestCount;
  final DateTime cachedAt;
  final DateTime expiresAt;
  final bool revoked;

  const OfflineQrPassPayload({
    required this.userId,
    required this.displayName,
    required this.qrPayload,
    required this.verificationLabel,
    required this.officialEventEligible,
    this.activeEventName,
    this.activeDivisionLabel,
    this.activePaymentStatusLabel,
    this.activePaymentCleared = true,
    this.guestCount = 0,
    required this.cachedAt,
    required this.expiresAt,
    this.revoked = false,
  });

  bool isExpired({DateTime? now}) {
    final reference = now ?? DateTime.now().toUtc();
    return reference.isAfter(expiresAt.toUtc());
  }

  /// Marks cached credentials older than 24 hours so athletes know to refresh online
  /// before weigh-in while still allowing emergency offline presentation.
  bool isStale({DateTime? now}) {
    final reference = now ?? DateTime.now().toUtc();
    return reference.difference(cachedAt.toUtc()) > const Duration(hours: 24);
  }

  bool isUsableOffline({DateTime? now}) => !revoked && !isExpired(now: now);

  OfflineQrPassPayload copyWith({
    bool? revoked,
    DateTime? expiresAt,
    DateTime? cachedAt,
  }) {
    return OfflineQrPassPayload(
      userId: userId,
      displayName: displayName,
      qrPayload: qrPayload,
      verificationLabel: verificationLabel,
      officialEventEligible: officialEventEligible,
      activeEventName: activeEventName,
      activeDivisionLabel: activeDivisionLabel,
      activePaymentStatusLabel: activePaymentStatusLabel,
      activePaymentCleared: activePaymentCleared,
      guestCount: guestCount,
      cachedAt: cachedAt ?? this.cachedAt,
      expiresAt: expiresAt ?? this.expiresAt,
      revoked: revoked ?? this.revoked,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'userId': userId,
        'displayName': displayName,
        'qrPayload': qrPayload,
        'verificationLabel': verificationLabel,
        'officialEventEligible': officialEventEligible,
        'activeEventName': activeEventName,
        'activeDivisionLabel': activeDivisionLabel,
        'activePaymentStatusLabel': activePaymentStatusLabel,
        'activePaymentCleared': activePaymentCleared,
        'guestCount': guestCount,
        'cachedAt': cachedAt.toUtc().toIso8601String(),
        'expiresAt': expiresAt.toUtc().toIso8601String(),
        'revoked': revoked,
      };

  static OfflineQrPassPayload? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final userId = map['userId']?.toString().trim() ?? '';
    final qrPayload = map['qrPayload']?.toString().trim() ?? '';
    if (userId.isEmpty || qrPayload.isEmpty) return null;
    final cachedAt =
        DateTime.tryParse(map['cachedAt']?.toString() ?? '')?.toUtc() ??
            DateTime.now().toUtc();
    final expiresAt =
        DateTime.tryParse(map['expiresAt']?.toString() ?? '')?.toUtc() ??
            cachedAt.add(const Duration(days: 14));
    return OfflineQrPassPayload(
      userId: userId,
      displayName: (map['displayName']?.toString().trim().isNotEmpty == true)
          ? map['displayName'].toString().trim()
          : 'Athlete',
      qrPayload: qrPayload,
      verificationLabel:
          map['verificationLabel']?.toString() ?? 'UNVERIFIED ATHLETE',
      officialEventEligible: map['officialEventEligible'] == true,
      activeEventName: map['activeEventName']?.toString(),
      activeDivisionLabel: map['activeDivisionLabel']?.toString(),
      activePaymentStatusLabel: map['activePaymentStatusLabel']?.toString(),
      activePaymentCleared: map['activePaymentCleared'] != false,
      guestCount: (map['guestCount'] as num?)?.toInt() ?? 0,
      cachedAt: cachedAt,
      expiresAt: expiresAt,
      revoked: map['revoked'] == true,
    );
  }
}

/// Manages local Hive + in-memory storage for the athlete's offline QR pass
/// with strict account scoping, expiry validation, and logout/switch revocation.
class OfflineQrPassCache {
  OfflineQrPassCache._();

  static const String cacheKey = 'offline_qr_pass_v1';
  static const Duration defaultTtl = Duration(days: 14);

  static OfflineQrPassPayload? _memoryCache;

  static Future<void> save(
    HiveStorage? hive,
    OfflineQrPassPayload payload,
  ) async {
    _memoryCache = payload;
    if (hive == null) return;
    try {
      await hive.cacheData(cacheKey, payload.toJson());
    } catch (_) {}
  }

  static OfflineQrPassPayload? load(
    HiveStorage? hive, {
    String? expectedUserId,
  }) {
    OfflineQrPassPayload? candidate = _memoryCache;
    if (candidate == null && hive != null) {
      try {
        candidate = OfflineQrPassPayload.fromJson(hive.getCachedData(cacheKey));
        if (candidate != null) {
          _memoryCache = candidate;
        }
      } catch (_) {}
    }
    if (candidate == null) return null;
    if (candidate.revoked) return null;
    if (expectedUserId != null &&
        expectedUserId.trim().isNotEmpty &&
        candidate.userId != expectedUserId.trim()) {
      return null;
    }
    return candidate;
  }

  static Future<void> revokeAndClear(HiveStorage? hive) async {
    _memoryCache = null;
    if (hive == null) return;
    try {
      await hive.evictCache(cacheKey);
    } catch (_) {}
  }

  static void clearMemoryCache() {
    _memoryCache = null;
  }
}

/// Pure, unit-testable resolver for the Official Athlete QR Pass credential.
///
/// Guarantees:
/// 1. Canonical scanner compatibility: `ARMSPHERE-ATHLETE-QR:<userId>` (or
///    server-persisted `profileQrCode`) always uses the account `users.id`,
///    never clobbered by `athletes.id`.
/// 2. Revoked/withdrawn/cancelled/completed registrations are never displayed
///    as active competition credentials.
/// 3. Offline / error states preserve the cached `cachedAt` and `expiresAt`
///    timestamps so 24h staleness and 14-day expiry evaluate truthfully.
({OfflineQrPassPayload payload, bool shouldPersistCache})
    resolveOfficialQrPassCredential({
  required Map<String, dynamic>? authUserProfile,
  required Map<String, dynamic>? athleteProfile,
  required AthleteVerificationBadgeInfo badge,
  required List<Map<String, dynamic>> registrations,
  required List<Map<String, dynamic>> tournaments,
  required bool hasLiveServerData,
  OfflineQrPassPayload? existingCached,
  String? preferredEventId,
  String? preferredRegistrationId,
  DateTime? now,
}) {
  final referenceNow = (now ?? DateTime.now()).toUtc();

  // Strictly prioritize users.id over athletes.id so scanner lookups match backend `ARMSPHERE-ATHLETE-QR:<user.id>`.
  final accountUserId = (authUserProfile?['id'] ??
          authUserProfile?['userId'] ??
          athleteProfile?['userId'] ??
          authUserProfile?['sub'] ??
          athleteProfile?['id'] ??
          '')
      .toString()
      .trim();

  // If live data is unavailable (offline / network error) and we have an
  // account-scoped cached credential, return it untouched so `cachedAt` and
  // `expiresAt` reflect real cache age and expiry.
  if (!hasLiveServerData && existingCached != null) {
    if (accountUserId.isEmpty || existingCached.userId == accountUserId) {
      return (payload: existingCached, shouldPersistCache: false);
    }
  }

  final displayName = (athleteProfile?['displayName'] ??
          authUserProfile?['displayName'] ??
          authUserProfile?['fullName'] ??
          athleteProfile?['fullName'] ??
          authUserProfile?['name'] ??
          authUserProfile?['username'] ??
          '')
      .toString()
      .trim();

  final persistedQr = (authUserProfile?['profileQrCode'] ??
          athleteProfile?['profileQrCode'])
      ?.toString()
      .trim();

  final qrPayload = (persistedQr != null && persistedQr.isNotEmpty)
      ? persistedQr
      : TournamentOfflineStore.buildSettingsAthleteIdentityQr(
          athleteId: accountUserId,
        );

  final Map<String, Map<String, dynamic>> eventsById = {
    for (final t in tournaments)
      if ((t['id']?.toString().trim() ?? '').isNotEmpty)
        t['id'].toString().trim(): t,
  };

  // Strictly filter out withdrawn, cancelled, rejected, revoked, disqualified, or completed event entries.
  const inactiveRegStatuses = <String>{
    'CANCELLED',
    'CANCELED',
    'WITHDRAWN',
    'REJECTED',
    'REVOKED',
    'DISQUALIFIED',
  };
  const finishedEventStatuses = <String>{
    'COMPLETED',
    'FINISHED',
    'CANCELLED',
    'CANCELED',
  };

  final activeRegs = registrations.where((r) {
    final st = (r['status'] ?? '').toString().trim().toUpperCase();
    if (inactiveRegStatuses.contains(st)) return false;
    final evtId = r['eventId']?.toString().trim() ?? '';
    final evt = eventsById[evtId];
    final evtSt = (evt?['status'] ?? '').toString().trim().toUpperCase();
    if (finishedEventStatuses.contains(evtSt)) return false;
    return true;
  }).toList();

  String? activeEventName;
  String? activeDivisionLabel;
  String? activePaymentStatusLabel;
  bool activePaymentCleared = true;
  int guestCount = 0;

  if (activeRegs.isNotEmpty) {
    Map<String, dynamic> selectedReg = activeRegs.first;
    final prefRegId = preferredRegistrationId?.trim() ?? '';
    final prefEvtId = preferredEventId?.trim() ?? '';
    if (prefRegId.isNotEmpty) {
      final byReg = activeRegs.where(
        (r) => (r['id'] ?? r['registrationId'])?.toString().trim() == prefRegId,
      );
      if (byReg.isNotEmpty) {
        selectedReg = byReg.first;
      }
    } else if (prefEvtId.isNotEmpty) {
      final byEvt = activeRegs.where(
        (r) => r['eventId']?.toString().trim() == prefEvtId,
      );
      if (byEvt.isNotEmpty) {
        selectedReg = byEvt.first;
      }
    }

    final eventId = selectedReg['eventId']?.toString().trim() ?? '';
    final matchedEvent = eventsById[eventId];
    activeEventName =
        (selectedReg['eventName'] ?? matchedEvent?['name'])?.toString().trim();
    if (activeEventName != null && activeEventName.isEmpty) {
      activeEventName = null;
    }

    final parts = <String>[
      if ((selectedReg['division']?.toString() ?? '').trim().isNotEmpty)
        selectedReg['division'].toString().trim(),
      if ((selectedReg['weightClass'] ??
              selectedReg['weightCategory'] ??
              selectedReg['registeredWeightLabel']) !=
          null)
        (selectedReg['weightClass'] ??
                selectedReg['weightCategory'] ??
                selectedReg['registeredWeightLabel'])
            .toString()
            .trim(),
      if ((selectedReg['arm']?.toString() ?? '').trim().isNotEmpty)
        selectedReg['arm'].toString().trim(),
    ].where((p) => p.isNotEmpty).toList();
    if (parts.isNotEmpty) {
      activeDivisionLabel = parts.join(' • ');
    }
    guestCount = (selectedReg['guestCount'] as num?)?.toInt() ??
        (selectedReg['guests'] is List
            ? (selectedReg['guests'] as List).length
            : 0);

    final paymentState = resolveRegistrationPaymentState(
      selectedReg,
      event: matchedEvent,
    );
    if (paymentState.status != PkrPaymentUiStatus.free) {
      activePaymentStatusLabel = paymentState.chipLabel;
      activePaymentCleared = paymentState.isWeighInCleared;
    }
  }

  final livePayload = OfflineQrPassPayload(
    userId: accountUserId.isEmpty ? 'ath-local' : accountUserId,
    displayName: displayName.isNotEmpty ? displayName : 'ArmSphere Athlete',
    qrPayload: qrPayload,
    verificationLabel: badge.label,
    officialEventEligible: badge.isTier2Sanctioned,
    activeEventName: activeEventName,
    activeDivisionLabel: activeDivisionLabel,
    activePaymentStatusLabel: activePaymentStatusLabel,
    activePaymentCleared: activePaymentCleared,
    guestCount: guestCount,
    cachedAt: referenceNow,
    expiresAt: referenceNow.add(OfflineQrPassCache.defaultTtl),
  );

  final shouldPersist = hasLiveServerData && accountUserId.isNotEmpty;
  return (payload: livePayload, shouldPersistCache: shouldPersist);
}

/// Official Titanium QR Pass bottom sheet used across Passport, Arena, Settings,
/// and My Competitions. Produces the exact scanner-compatible `ARMSPHERE-ATHLETE-QR:<userId>`
/// (or server-persisted `profileQrCode`) payload and works seamlessly offline.
class OfficialQrPassSheet extends ConsumerStatefulWidget {
  final String? preferredEventId;
  final String? preferredRegistrationId;
  final VoidCallback? onScanOpponent;

  const OfficialQrPassSheet({
    super.key,
    this.preferredEventId,
    this.preferredRegistrationId,
    this.onScanOpponent,
  });

  static Future<void> show({
    required BuildContext context,
    WidgetRef? ref,
    String? preferredEventId,
    String? preferredRegistrationId,
    VoidCallback? onScanOpponent,
  }) {
    HapticFeedback.mediumImpact();
    return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0xD904060B),
      builder: (_) => OfficialQrPassSheet(
        preferredEventId: preferredEventId,
        preferredRegistrationId: preferredRegistrationId,
        onScanOpponent: onScanOpponent,
      ),
    );
  }

  @override
  ConsumerState<OfficialQrPassSheet> createState() =>
      _OfficialQrPassSheetState();
}

class _OfficialQrPassSheetState extends ConsumerState<OfficialQrPassSheet>
    with SingleTickerProviderStateMixin {
  AnimationController? _sheenController;
  bool _entered = false;
  String? _lastPersistedSignature;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final disableAnimations = MediaQuery.disableAnimationsOf(context);
      setState(() => _entered = true);
      if (!disableAnimations) {
        _sheenController = AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 2600),
        )..repeat();
      }
    });
  }

  @override
  void dispose() {
    _sheenController?.dispose();
    super.dispose();
  }

  void _scheduleCachePersist(HiveStorage? hive, OfflineQrPassPayload payload) {
    final sig =
        '${payload.userId}|${payload.qrPayload}|${payload.verificationLabel}|${payload.officialEventEligible}|${payload.activeEventName}|${payload.activeDivisionLabel}|${payload.guestCount}';
    if (_lastPersistedSignature == sig) return;
    _lastPersistedSignature = sig;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      OfflineQrPassCache.save(hive, payload);
    });
  }

  void _copyAthleteId(String userId) {
    HapticFeedback.heavyImpact();
    Clipboard.setData(ClipboardData(text: userId));
    final tokens = ArmSphereThemeTokens.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      CrystalSnackBar(
        content: const Text('Athlete ID copied to clipboard'),
        backgroundColor: tokens.semanticEmerald,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    final tokens = ArmSphereThemeTokens.of(context);
    final auth = ref.watch(authProvider);
    final profileAsync = ref.watch(athleteProfileProvider);
    final verificationAsync = ref.watch(verificationStatusProvider);
    final verificationStatus = verificationAsync.valueOrNull;
    final regsAsync = ref.watch(myRegistrationsProvider);
    final regs = regsAsync.valueOrNull ?? const <Map<String, dynamic>>[];
    final tournaments = ref.watch(tournamentProvider).valueOrNull ??
        const <Map<String, dynamic>>[];

    HiveStorage? hive;
    try {
      hive = ref.read(hiveStorageProvider);
    } catch (_) {
      hive = null;
    }

    final accountUserId = (auth.userProfile?['id'] ??
            auth.userProfile?['userId'] ??
            profileAsync.valueOrNull?['userId'] ??
            '')
        .toString()
        .trim();

    final cachedCredential = OfflineQrPassCache.load(
      hive,
      expectedUserId: accountUserId.isNotEmpty ? accountUserId : null,
    );

    final mergedProfile = <String, dynamic>{
      ...?auth.userProfile,
      if (profileAsync.valueOrNull != null) ...profileAsync.valueOrNull!,
    };

    final badge = resolveAthleteVerificationBadge(
      status: verificationStatus,
      profileMap: mergedProfile,
    );

    final bool hasLiveServerData =
        (profileAsync.hasValue && !profileAsync.hasError) ||
            (verificationAsync.hasValue && !verificationAsync.hasError);

    final resolved = resolveOfficialQrPassCredential(
      authUserProfile: auth.userProfile,
      athleteProfile: profileAsync.valueOrNull,
      badge: badge,
      registrations: regs,
      tournaments: tournaments,
      hasLiveServerData: hasLiveServerData,
      existingCached: cachedCredential,
      preferredEventId: widget.preferredEventId,
      preferredRegistrationId: widget.preferredRegistrationId,
    );

    final credential = resolved.payload;
    if (resolved.shouldPersistCache) {
      _scheduleCachePersist(hive, credential);
    }

    // An account-scoped cached pass whose 14-day validity lapsed blocks the QR
    // matrix until a successful refresh re-mints it, even when fresh server
    // data is available in this build — a lapsed offline credential must never
    // be presented at venue check-in.
    final bool cachedPassExpired = cachedCredential != null &&
        accountUserId.isNotEmpty &&
        cachedCredential.userId == accountUserId &&
        cachedCredential.isExpired();
    final bool expired =
        credential.isExpired() || credential.revoked || cachedPassExpired;
    final bool stale = !expired && credential.isStale();
    final Color statusColor = expired
        ? tokens.combatCrimson
        : (stale ? tokens.semanticAmber : tokens.semanticEmerald);
    final String statusText = expired
        ? 'EXPIRED — RECONNECT'
        : (stale ? 'CACHED • REFRESH ONLINE' : 'OFFLINE READY');

    final Widget sheetBody = SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        decoration: BoxDecoration(
          color: tokens.modalSurface,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: tokens.primaryAccent.withValues(alpha: 0.62),
            width: 1.3,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.72),
              blurRadius: 30,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Drag Handle
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: tokens.textMuted.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Header row: Athlete Full Name + Offline badge + Close
              Row(
                children: [
                  Expanded(
                    child: Text(
                      credential.displayName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: tokens.textPure,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: statusColor.withValues(alpha: 0.55),
                      ),
                    ),
                    child: Text(
                      statusText,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                        color: statusColor,
                      ),
                    ),
                  ),
                  if (widget.onScanOpponent != null) ...[
                    const SizedBox(width: 4),
                    Semantics(
                      button: true,
                      label: 'Scan Opponent QR',
                      child: IconButton(
                        key: const ValueKey<String>('qr_pass_scan_opponent_btn'),
                        tooltip: 'Scan Opponent',
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          final callback = widget.onScanOpponent;
                          Navigator.of(context).pop();
                          callback?.call();
                        },
                        icon: Icon(
                          Icons.qr_code_scanner_rounded,
                          size: 20,
                          color: tokens.primaryAccent,
                        ),
                      ),
                    ),
                  ],
                  IconButton(
                    tooltip: 'Close QR Pass',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Single unified Verification CTA when unverified, or Sanctioned Tier badge when cleared
              if (badge.isTier2Sanctioned)
                AthleteVerificationBadge(info: badge)
              else
                InkWell(
                  key: const ValueKey<String>('qr_pass_verification_banner'),
                  onTap: () {
                    HapticFeedback.selectionClick();
                    Navigator.of(context).pop();
                    context.push('/verification');
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.semanticAmber.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: tokens.semanticAmber.withValues(alpha: 0.48),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.verified_user_outlined,
                          size: 16,
                          color: tokens.semanticAmber,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Verify Identity →',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: tokens.semanticAmber,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 16,
                          color: tokens.semanticAmber,
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 16),

              // High-Contrast Pure White QR Plate inside Obsidian-Steel & Champagne-Gold Foil Frame
              Center(
                child: expired
                    ? Container(
                        width: 230,
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: tokens.canvas,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: tokens.combatCrimson.withValues(alpha: 0.65),
                            width: 1.3,
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.gpp_maybe_rounded,
                              size: 38,
                              color: tokens.combatCrimson,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'OFFLINE PASS EXPIRED',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                                color: tokens.textPure,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Reconnect to the internet to refresh your official weigh-in QR credential.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: tokens.textSecondary,
                                height: 1.35,
                              ),
                            ),
                            const SizedBox(height: 12),
                            ElevatedButton.icon(
                              onPressed: () {
                                HapticFeedback.selectionClick();
                                ref.invalidate(athleteProfileProvider);
                                ref.invalidate(verificationStatusProvider);
                                ref.invalidate(myRegistrationsProvider);
                                // Re-mint the offline pass immediately so a
                                // successful refresh lifts the expiry block
                                // on the next rebuild.
                                if (accountUserId.isNotEmpty &&
                                    credential.userId == accountUserId) {
                                  OfflineQrPassCache.save(hive, credential);
                                }
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: tokens.primaryAccent,
                                foregroundColor: Colors.black,
                              ),
                              icon: const Icon(Icons.refresh_rounded, size: 16),
                              label: const Text(
                                'REFRESH PASS',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 11.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    : Semantics(
                        label:
                            'Official ArmSphere QR code for ${credential.displayName}',
                        child: _MetallicQrFrame(
                          controller: _sheenController,
                          disableAnimations: disableAnimations,
                          child: ArmSphereQrMatrixView(
                            payload: credential.qrPayload,
                            size: 224,
                          ),
                        ),
                      ),
              ),
              const SizedBox(height: 14),

              // Compact registered event tag (shown ONLY when athlete has an active registration)
              if (credential.activeEventName != null &&
                  credential.activeEventName!.trim().isNotEmpty) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.canvas,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: tokens.cardBorder),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.emoji_events_rounded,
                        size: 16,
                        color: tokens.primaryAccent,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              credential.activeEventName!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                color: tokens.textPure,
                              ),
                            ),
                            if (credential.activeDivisionLabel != null) ...[
                              const SizedBox(height: 1),
                              Text(
                                '${credential.activeDivisionLabel}'
                                '${credential.guestCount > 0 ? ' • +${credential.guestCount} Guest${credential.guestCount == 1 ? '' : 's'}' : ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: tokens.textSecondary,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (credential.activePaymentStatusLabel != null &&
                          credential.activePaymentStatusLabel!
                              .trim()
                              .isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: (credential.activePaymentCleared
                                    ? tokens.semanticEmerald
                                    : (credential.activePaymentStatusLabel!
                                            .contains('REJECTED')
                                        ? tokens.combatCrimson
                                        : tokens.semanticAmber))
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: (credential.activePaymentCleared
                                      ? tokens.semanticEmerald
                                      : (credential.activePaymentStatusLabel!
                                              .contains('REJECTED')
                                          ? tokens.combatCrimson
                                          : tokens.semanticAmber))
                                  .withValues(alpha: 0.5),
                            ),
                          ),
                          child: Text(
                            credential.activePaymentStatusLabel!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: credential.activePaymentCleared
                                  ? tokens.semanticEmerald
                                  : (credential.activePaymentStatusLabel!
                                          .contains('REJECTED')
                                      ? tokens.combatCrimson
                                      : tokens.semanticAmber),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],

              // Single Compact Footer Pill: Athlete ID + Copy ID
              InkWell(
                key: const ValueKey<String>('qr_pass_copy_id_pill'),
                onTap: () => _copyAthleteId(credential.userId),
                onLongPress: () => _copyAthleteId(credential.userId),
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.cardSurface,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: tokens.cardBorder),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.fingerprint_rounded,
                        size: 16,
                        color: tokens.primaryAccent,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Text(
                            'ID: ${credential.userId}',
                            maxLines: 1,
                            style: TextStyle(
                              fontFamily: AppTheme.fontMono,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: tokens.textPrimary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Copy ID',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                              color: tokens.primaryAccent,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.copy_rounded,
                            size: 13.5,
                            color: tokens.primaryAccent,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (disableAnimations) return sheetBody;

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      opacity: _entered ? 1.0 : 0.0,
      child: AnimatedScale(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        scale: _entered ? 1.0 : 0.96,
        child: sheetBody,
      ),
    );
  }
}

class _MetallicQrFrame extends StatefulWidget {
  final AnimationController? controller;
  final bool disableAnimations;
  final Widget child;

  const _MetallicQrFrame({
    required this.controller,
    required this.disableAnimations,
    required this.child,
  });

  @override
  State<_MetallicQrFrame> createState() => _MetallicQrFrameState();
}

class _MetallicQrFrameState extends State<_MetallicQrFrame> {
  double _dragSheenOffset = 0.0;

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final outerShell = BoxDecoration(
      color: tokens.cardSurface,
      borderRadius: BorderRadius.circular(23),
      border: Border.all(color: tokens.cardBorder, width: 1.0),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.45),
          blurRadius: 18,
          offset: const Offset(0, 8),
        ),
      ],
    );

    if (widget.disableAnimations || widget.controller == null) {
      return Container(
        key: const ValueKey<String>('qr_foil_frame_static'),
        padding: const EdgeInsets.all(4),
        decoration: outerShell,
        child: Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                tokens.primaryAccentDeep,
                tokens.primaryAccentLight,
                tokens.primaryAccent,
                tokens.primaryAccentDeep,
              ],
            ),
          ),
          child: widget.child,
        ),
      );
    }

    // Outer-bezel drag-reactive metallic sheen ONLY — inner black-on-white QR
    // matrix stays 100% flat, locked, crisp, and scannable at all times.
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanUpdate: (details) {
        setState(() {
          _dragSheenOffset =
              (_dragSheenOffset + details.delta.dx * 0.008).clamp(-1.0, 1.0);
        });
      },
      onPanEnd: (_) => setState(() => _dragSheenOffset = 0.0),
      onPanCancel: () => setState(() => _dragSheenOffset = 0.0),
      child: Container(
        key: const ValueKey<String>('qr_foil_frame_animated'),
        padding: const EdgeInsets.all(4),
        decoration: outerShell,
        child: AnimatedBuilder(
          animation: widget.controller!,
          builder: (_, __) {
            final t = (widget.controller!.value + _dragSheenOffset) % 1.0;
            return Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: LinearGradient(
                  begin: Alignment(-1.4 + t * 2.8, -1.0),
                  end: Alignment(0.4 + t * 2.8, 1.0),
                  colors: [
                    tokens.primaryAccentDeep,
                    tokens.primaryAccentLight,
                    tokens.primaryAccent,
                    tokens.primaryAccentDeep,
                  ],
                ),
              ),
              child: widget.child,
            );
          },
        ),
      ),
    );
  }
}
