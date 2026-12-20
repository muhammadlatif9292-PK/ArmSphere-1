import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../api/dio_client.dart';
import '../cache/mythic_swr_cache.dart';
import 'dependency_providers.dart';
import 'state_providers.dart';
import '../../features/athlete/models/physical_biometrics.dart';
import '../../features/auth/providers/auth_provider.dart';

/// Result returned by athlete profile photo upload or removal operations.
class AvatarUploadResult {
  final bool success;
  final String? photoUrl;
  final String? message;

  const AvatarUploadResult({
    required this.success,
    this.photoUrl,
    this.message,
  });
}

class AthleteProfileNotifier extends AutoDisposeAsyncNotifier<Map<String, dynamic>> {
  StreamSubscription<Map<String, dynamic>>? _syncSub;
  bool _disposed = false;

  @override
  Future<Map<String, dynamic>> build() async {
    _disposed = false;
    ref.keepAlive();
    ref.watch(authSessionScopeProvider);
    final authState = ref.watch(authProvider);
    final user = authState.userProfile;
    final athleteId = user?['id']?.toString() ?? 'self';
    final scope = resolveSwrUserScope(ref);
    final store = ref.read(mythicSwrStoreProvider);
    final cacheKey = MythicSwrKeys.arenaProfile(athleteId);
    final repo = ref.watch(athleteRepositoryProvider);

    ref.onDispose(() {
      _disposed = true;
      _syncSub?.cancel();
    });

    // Subscribe once to OfflineSyncManager events so completed or conflicted
    // offline biometrics updates refresh the profile & sync banner automatically.
    _syncSub?.cancel();
    try {
      final syncManager = ref.read(offlineSyncManagerProvider);
      _syncSub = syncManager.syncEvents.listen((event) async {
        final actionType = event['actionType']?.toString().toUpperCase() ?? '';
        if (actionType == 'UPDATE_BIOMETRICS') {
          ref.invalidate(pendingBiometricsSyncProvider);
          if (event['event'] == 'SYNCED' && !_disposed) {
            try {
              final fresh = await repo.getProfile(athleteId);
              if (!_disposed) {
                await store.writeRaw(scope, cacheKey, fresh);
                state = AsyncData(_overlayPendingBiometricsIfAny(fresh));
              }
            } catch (_) {}
          }
        }
      });
    } catch (_) {}

    // Cache-First SWR: render cached profile immediately on revisit and refresh
    // silently in the background without hiding current data.
    final cached = store.readRaw(scope, cacheKey);
    if (cached != null && cached.payload is Map) {
      final cachedMap = Map<String, dynamic>.from(cached.payload as Map);
      Future<void>.microtask(
        () => _revalidateInBackground(
          scope: scope,
          cacheKey: cacheKey,
          athleteId: athleteId,
        ),
      );
      return _overlayPendingBiometricsIfAny(cachedMap);
    }

    final profile = await repo.getProfile(athleteId);
    await store.writeRaw(scope, cacheKey, profile);
    return _overlayPendingBiometricsIfAny(profile);
  }

  Future<void> _revalidateInBackground({
    required String scope,
    required String cacheKey,
    required String athleteId,
  }) async {
    if (_disposed) return;
    ref.read(arenaSwrMetaProvider.notifier).state = ref
        .read(arenaSwrMetaProvider)
        .copyWith(isRefreshing: true, clearError: true);
    try {
      final repo = ref.read(athleteRepositoryProvider);
      final store = ref.read(mythicSwrStoreProvider);
      final fresh = await repo.getProfile(athleteId);
      if (_disposed) return;
      await store.writeRaw(scope, cacheKey, fresh);
      state = AsyncData(_overlayPendingBiometricsIfAny(fresh));
      ref.read(arenaSwrMetaProvider.notifier).state = SwrSurfaceMeta(
        isRefreshing: false,
        lastUpdatedAt: DateTime.now(),
      );
    } catch (e) {
      if (_disposed) return;
      // Non-destructive error: keep cached profile visible and surface retry banner.
      ref.read(arenaSwrMetaProvider.notifier).state = ref
          .read(arenaSwrMetaProvider)
          .copyWith(isRefreshing: false, staleError: e);
    }
  }

  /// Explicit non-destructive refresh / retry keeping cached profile visible.
  Future<void> refresh() async {
    final authState = ref.read(authProvider);
    final athleteId = authState.userProfile?['id']?.toString() ?? 'self';
    final scope = resolveSwrUserScope(ref);
    final cacheKey = MythicSwrKeys.arenaProfile(athleteId);

    if (!state.hasValue) {
      ref.invalidateSelf();
      return;
    }
    await _revalidateInBackground(
      scope: scope,
      cacheKey: cacheKey,
      athleteId: athleteId,
    );
  }

  Map<String, dynamic> _overlayPendingBiometricsIfAny(Map<String, dynamic> profile) {
    try {
      final hive = ref.read(hiveStorageProvider);
      final pendingItems = hive.getQueueItemsByActionType('UPDATE_BIOMETRICS');
      if (pendingItems.isEmpty) return profile;
      final latest = pendingItems.last;
      final payload = latest['payload'] is Map
          ? Map<String, dynamic>.from(latest['payload'] as Map)
          : const <String, dynamic>{};
      final existingBio = profile['biometrics'] is Map
          ? Map<String, dynamic>.from(profile['biometrics'] as Map)
          : <String, dynamic>{};
      final mergedBio = <String, dynamic>{...existingBio};
      for (final spec in kPhysicalBiometricSpecs) {
        if (payload.containsKey(spec.apiKey)) {
          mergedBio[spec.apiKey] = payload[spec.apiKey];
        }
      }
      return <String, dynamic>{
        ...profile,
        'biometrics': mergedBio,
        'biometricsPendingSync': true,
        'biometricsSyncConflict': latest['status']?.toString() == 'CONFLICT_NEEDS_REVIEW',
      };
    } catch (_) {
      return profile;
    }
  }

  Future<bool> updateOnboarding(Map<String, dynamic> data) async {
    try {
      final repo = ref.read(athleteRepositoryProvider);
      final profile = await repo.submitOnboarding(data);
      state = AsyncData(profile);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> updateVisibility({
    required String profileVisibility,
    required bool isSearchable,
    String? locationVisibility,
  }) async {
    try {
      final repo = ref.read(athleteRepositoryProvider);
      final profile = await repo.updateVisibility(
        profileVisibility,
        isSearchable,
        locationVisibility: locationVisibility,
      );
      state = AsyncData(profile);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> updateLocationVisibility(String locationVisibility) async {
    final normalized = locationVisibility.trim().toUpperCase();
    if (normalized != 'AREA' && normalized != 'TRAVEL_ONLY' && normalized != 'GHOST') {
      return false;
    }
    try {
      final current = state.value ?? <String, dynamic>{};
      final profileVisibility =
          (current['profileVisibility']?.toString() ?? 'PUBLIC').toUpperCase();
      final isSearchable = current['isSearchable'] is bool
          ? current['isSearchable'] as bool
          : true;
      final repo = ref.read(athleteRepositoryProvider);
      final updated = await repo.updateVisibility(
        profileVisibility,
        isSearchable,
        locationVisibility: normalized,
      );
      state = AsyncData({
        ...current,
        ...updated,
        'locationVisibility': normalized,
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Backward-compatible boolean wrapper around [updateProfileAndBiometricsDetailed].
  Future<bool> updateProfileAndBiometrics({
    required String athleteId,
    required Map<String, dynamic> profileData,
    Map<String, dynamic>? biometricsData,
    int? expectedBiometricsVersion,
    String? clientUpdatedAt,
  }) async {
    final res = await updateProfileAndBiometricsDetailed(
      athleteId: athleteId,
      profileData: profileData,
      biometricsData: biometricsData,
      expectedBiometricsVersion: expectedBiometricsVersion,
      clientUpdatedAt: clientUpdatedAt,
    );
    return res.isSynced;
  }

  /// Detailed update flow distinguishing server-confirmed sync, offline pending-sync queueing,
  /// optimistic version conflicts, and validation/API errors.
  Future<BiometricsSaveResult> updateProfileAndBiometricsDetailed({
    required String athleteId,
    required Map<String, dynamic> profileData,
    Map<String, dynamic>? biometricsData,
    int? expectedBiometricsVersion,
    String? clientUpdatedAt,
  }) async {
    final repo = ref.read(athleteRepositoryProvider);
    final currentProfile = state.value ?? <String, dynamic>{};
    bool profileQueuedOffline = false;
    bool biometricsQueuedOffline = false;
    String? queueItemId;

    try {
      if (profileData.isNotEmpty) {
        try {
          await repo.updateProfile(athleteId, profileData);
        } on OfflineException {
          profileQueuedOffline = true;
          final hive = ref.read(hiveStorageProvider);
          await hive.enqueueAction(
            actionType: 'UPDATE_PROFILE',
            endpoint: '/athletes/$athleteId',
            method: 'PATCH',
            payload: <String, dynamic>{
              ...profileData,
              if (clientUpdatedAt != null) 'clientLastUpdated': clientUpdatedAt,
            },
          );
        }
      }

      if (biometricsData != null && biometricsData.isNotEmpty) {
        final bioRes = await repo.updateBiometricsDetails(
          biometricsData,
          expectedVersion: expectedBiometricsVersion,
          clientUpdatedAt: clientUpdatedAt,
        );
        if (bioRes['queuedOffline'] == true) {
          biometricsQueuedOffline = true;
          queueItemId = bioRes['queueItemId']?.toString();
        }
      }

      ref.invalidate(pendingBiometricsSyncProvider);

      if (profileQueuedOffline || biometricsQueuedOffline) {
        // Reflect locally pending values cleanly while flagging pending sync (NEVER claim synced!)
        final existingBio = currentProfile['biometrics'] is Map
            ? Map<String, dynamic>.from(currentProfile['biometrics'] as Map)
            : <String, dynamic>{};
        final nextBio = <String, dynamic>{
          ...existingBio,
          if (biometricsData != null) ...biometricsData,
        };
        state = AsyncData(<String, dynamic>{
          ...currentProfile,
          ...profileData,
          'biometrics': nextBio,
          'biometricsPendingSync': biometricsQueuedOffline,
          'biometricsSyncConflict': false,
        });
        return BiometricsSaveResult(
          status: BiometricsSaveStatus.queuedOffline,
          message: 'Saved locally (offline). Changes will sync automatically once reconnected.',
          queueItemId: queueItemId,
        );
      }

      final refreshed = await repo.getProfile(athleteId);
      final scope = resolveSwrUserScope(ref);
      final store = ref.read(mythicSwrStoreProvider);
      await MythicSwrInvalidation.afterProfileOrBiometricsUpdate(ref);
      await store.writeRaw(
        scope,
        MythicSwrKeys.arenaProfile(athleteId),
        refreshed,
      );
      state = AsyncData(refreshed);
      ref.invalidate(biometricsHistoryProvider(athleteId));
      return const BiometricsSaveResult(
        status: BiometricsSaveStatus.synced,
        message: 'Profile and physical measurements saved and synced.',
      );
    } on BiometricsConflictException catch (conflict) {
      ref.invalidate(pendingBiometricsSyncProvider);
      return BiometricsSaveResult(
        status: BiometricsSaveStatus.conflict,
        message: conflict.message,
        serverBiometrics: conflict.serverBiometrics,
        serverVersion: conflict.serverVersion,
      );
    } on ApiException catch (e) {
      return BiometricsSaveResult(
        status: BiometricsSaveStatus.failed,
        message: e.detail,
      );
    } catch (e) {
      return BiometricsSaveResult(
        status: BiometricsSaveStatus.failed,
        message: 'Could not update profile measurements: ${e.toString()}',
      );
    }
  }

  /// Validates (<= 2MB, JPEG/PNG/WebP), uploads via `POST /athletes/upload`, persists
  /// `profilePhoto` via `PATCH /athletes/:id`, and refreshes the athlete profile state.
  Future<AvatarUploadResult> uploadAndSaveProfilePhoto({
    required String athleteId,
    required String fileName,
    required String mimeType,
    required List<int> bytes,
  }) async {
    const int maxBytes = 2 * 1024 * 1024;
    if (bytes.isEmpty) {
      return const AvatarUploadResult(
        success: false,
        message: 'Selected image file is empty.',
      );
    }
    if (bytes.length > maxBytes) {
      return const AvatarUploadResult(
        success: false,
        message: 'Profile photo must be 2 MB or smaller.',
      );
    }
    final normalizedMime = mimeType.trim().toLowerCase();
    if (normalizedMime != 'image/jpeg' &&
        normalizedMime != 'image/jpg' &&
        normalizedMime != 'image/png' &&
        normalizedMime != 'image/webp') {
      return const AvatarUploadResult(
        success: false,
        message: 'Please choose a JPEG, PNG, or WebP photo.',
      );
    }

    final canonicalMime =
        normalizedMime == 'image/jpg' ? 'image/jpeg' : normalizedMime;
    final defaultExt = canonicalMime == 'image/png'
        ? 'png'
        : (canonicalMime == 'image/webp' ? 'webp' : 'jpg');

    try {
      final repo = ref.read(athleteRepositoryProvider);
      final uploaded = await repo.uploadAvatarDirect(
        fileName: fileName.trim().isEmpty
            ? 'avatar.$defaultExt'
            : fileName.trim(),
        mimeType: canonicalMime,
        base64Data: base64Encode(bytes),
      );
      final fileKey = uploaded['fileKey']?.toString().trim() ?? '';
      if (fileKey.isEmpty) {
        return const AvatarUploadResult(
          success: false,
          message: 'Upload completed without a valid photo key. Please retry.',
        );
      }

      final updated = await repo.updateProfile(
        athleteId,
        <String, dynamic>{'profilePhoto': fileKey},
      );
      final refreshed = updated.isNotEmpty
          ? updated
          : await repo.getProfile(athleteId);
      final scope = resolveSwrUserScope(ref);
      final store = ref.read(mythicSwrStoreProvider);
      await MythicSwrInvalidation.afterProfileOrBiometricsUpdate(ref);
      await store.writeRaw(
        scope,
        MythicSwrKeys.arenaProfile(athleteId),
        refreshed,
      );
      state = AsyncData(_overlayPendingBiometricsIfAny(refreshed));
      final signedUrl = refreshed['profilePhoto']?.toString().trim();
      return AvatarUploadResult(
        success: true,
        photoUrl: (signedUrl != null && signedUrl.isNotEmpty) ? signedUrl : null,
        message: 'Profile photo updated.',
      );
    } on OfflineException {
      return const AvatarUploadResult(
        success: false,
        message: 'Photo upload requires an active internet connection.',
      );
    } on ApiException catch (e) {
      return AvatarUploadResult(
        success: false,
        message: e.detail,
      );
    } catch (e) {
      return AvatarUploadResult(
        success: false,
        message: 'Could not upload profile photo: $e',
      );
    }
  }

  /// Clears the athlete's stored `profilePhoto` on the server so the fighter
  /// silhouette fallback is restored cleanly across all views.
  Future<AvatarUploadResult> removeProfilePhoto({
    required String athleteId,
  }) async {
    try {
      final repo = ref.read(athleteRepositoryProvider);
      final updated = await repo.updateProfile(
        athleteId,
        <String, dynamic>{'profilePhoto': ''},
      );
      final refreshed = <String, dynamic>{
        ...(state.value ?? const <String, dynamic>{}),
        ...updated,
        'profilePhoto': null,
      };
      final scope = resolveSwrUserScope(ref);
      final store = ref.read(mythicSwrStoreProvider);
      await MythicSwrInvalidation.afterProfileOrBiometricsUpdate(ref);
      await store.writeRaw(
        scope,
        MythicSwrKeys.arenaProfile(athleteId),
        refreshed,
      );
      state = AsyncData(_overlayPendingBiometricsIfAny(refreshed));
      return const AvatarUploadResult(
        success: true,
        photoUrl: null,
        message: 'Profile photo removed.',
      );
    } on OfflineException {
      return const AvatarUploadResult(
        success: false,
        message: 'Removing profile photo requires an active internet connection.',
      );
    } on ApiException catch (e) {
      return AvatarUploadResult(
        success: false,
        message: e.detail,
      );
    } catch (e) {
      return AvatarUploadResult(
        success: false,
        message: 'Could not remove profile photo: $e',
      );
    }
  }

  /// Manually trigger retry of queued offline biometrics edits via OfflineSyncManager.
  Future<BiometricsSaveResult> retryPendingBiometricsSync(String athleteId) async {
    final syncManager = ref.read(offlineSyncManagerProvider);
    final hive = ref.read(hiveStorageProvider);
    await syncManager.syncQueue();
    ref.invalidate(pendingBiometricsSyncProvider);

    final remaining = hive.getQueueItemsByActionType('UPDATE_BIOMETRICS');
    final conflicted = remaining
        .where((i) => i['status']?.toString() == 'CONFLICT_NEEDS_REVIEW')
        .firstOrNull;
    if (conflicted != null) {
      final cp = conflicted['conflictPayload'] is Map
          ? Map<String, dynamic>.from(conflicted['conflictPayload'] as Map)
          : const <String, dynamic>{};
      final details = cp['details'] is Map
          ? Map<String, dynamic>.from(cp['details'] as Map)
          : const <String, dynamic>{};
      final serverBio = details['serverBiometrics'] is Map
          ? Map<String, dynamic>.from(details['serverBiometrics'] as Map)
          : const <String, dynamic>{};
      final serverVer = (details['serverVersion'] as num?)?.toInt() ?? 1;
      return BiometricsSaveResult(
        status: BiometricsSaveStatus.conflict,
        message: cp['detail']?.toString() ??
            cp['message']?.toString() ??
            'Server contains newer physical measurements.',
        serverBiometrics: serverBio,
        serverVersion: serverVer,
        queueItemId: conflicted['id']?.toString(),
      );
    }

    if (remaining.isNotEmpty) {
      return const BiometricsSaveResult(
        status: BiometricsSaveStatus.queuedOffline,
        message: 'Still offline — measurements remain safely queued for sync.',
      );
    }

    final repo = ref.read(athleteRepositoryProvider);
    final refreshed = await repo.getProfile(athleteId);
    state = AsyncData(refreshed);
    ref.invalidate(biometricsHistoryProvider(athleteId));
    return const BiometricsSaveResult(
      status: BiometricsSaveStatus.synced,
      message: 'Pending measurements synchronized with server.',
    );
  }

  /// Discards local conflicted queue item and reloads the newer server biometrics.
  Future<void> resolveBiometricsConflictKeepServer({
    required String athleteId,
    required String queueItemId,
  }) async {
    final hive = ref.read(hiveStorageProvider);
    await hive.removeQueueItem(queueItemId);
    ref.invalidate(pendingBiometricsSyncProvider);
    final repo = ref.read(athleteRepositoryProvider);
    final refreshed = await repo.getProfile(athleteId);
    state = AsyncData(refreshed);
  }

  /// Resolves a biometrics conflict by applying the athlete's local values on top
  /// of the latest confirmed `serverVersion` (explicit user confirmation).
  Future<BiometricsSaveResult> resolveBiometricsConflictUseLocal({
    required String athleteId,
    required String queueItemId,
    required Map<String, dynamic> localBiometrics,
    required int latestServerVersion,
  }) async {
    final hive = ref.read(hiveStorageProvider);
    final newIdemKey = 'biometrics_resolved_${DateTime.now().millisecondsSinceEpoch}';
    final updatedPayload = <String, dynamic>{
      ...localBiometrics,
      'expectedVersion': latestServerVersion,
      'idempotencyKey': newIdemKey,
    };
    await hive.updateQueueItemForResolution(
      queueItemId,
      updatedPayload,
      newIdempotencyKey: newIdemKey,
    );
    return retryPendingBiometricsSync(athleteId);
  }
}

final athleteProfileProvider =
    AsyncNotifierProvider.autoDispose<AthleteProfileNotifier, Map<String, dynamic>>(() {
  return AthleteProfileNotifier();
});

/// Exposes any queued or conflicted `UPDATE_BIOMETRICS` offline items from the shared Hive outbox.
final pendingBiometricsSyncProvider = Provider<List<Map<String, dynamic>>>((ref) {
  try {
    final hive = ref.watch(hiveStorageProvider);
    return hive.getQueueItemsByActionType('UPDATE_BIOMETRICS');
  } catch (_) {
    return const <Map<String, dynamic>>[];
  }
});

final biometricsHistoryProvider =
    FutureProvider.autoDispose.family<List<BiometricHistoryEntry>, String>((ref, athleteId) async {
  final repo = ref.watch(athleteRepositoryProvider);
  final rawList = await repo.getBiometricsHistory(athleteId);
  return rawList.map(BiometricHistoryEntry.fromMap).toList();
});

final athleteSearchQueryProvider = StateProvider.autoDispose<String>((ref) => '');

final athleteSearchProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  final query = ref.watch(athleteSearchQueryProvider);
  if (query.isEmpty) return [];
  final repo = ref.watch(athleteRepositoryProvider);
  return repo.searchAthletes(query);
});

final clubsProvider = FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
  ref.keepAlive();
  ref.watch(authSessionScopeProvider);
  final repo = ref.watch(athleteRepositoryProvider);
  return repo.getClubs();
});

final publicAthleteProfileProvider =
    FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, athleteId) async {
  ref.keepAlive();
  ref.watch(authSessionScopeProvider);
  final repo = ref.watch(athleteRepositoryProvider);
  return repo.getProfile(athleteId);
});

final trainingLogProvider =
    FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, athleteId) async {
  ref.keepAlive();
  ref.watch(authSessionScopeProvider);
  final repo = ref.watch(athleteRepositoryProvider);
  return repo.getTrainingLog(athleteId);
});

final trainingLogPRsProvider =
    FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, athleteId) async {
  ref.keepAlive();
  ref.watch(authSessionScopeProvider);
  final repo = ref.watch(athleteRepositoryProvider);
  return repo.getTrainingLogPRs(athleteId);
});

final athleteMatchesProvider =
    FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, athleteId) async {
  ref.keepAlive();
  ref.watch(authSessionScopeProvider);
  final repo = ref.watch(matchRepositoryProvider);
  return repo.getMatchHistory(athleteId);
});
