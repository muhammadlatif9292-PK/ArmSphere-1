import 'dart:async';
import 'dart:math';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'dio_client.dart';
import '../storage/hive_storage.dart';

enum SyncItemStatus {
  pending,
  processing,
  completed,
  failed,
}

class OfflineSyncManager {
  final DioClient dioClient;
  final HiveStorage hiveStorage;
  bool _isSyncing = false;
  String? _activeUserId;
  String? _activeOrgId;
  StreamSubscription? _connectivitySubscription;
  final StreamController<Map<String, dynamic>> _syncEventController =
      StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get syncEvents => _syncEventController.stream;

  OfflineSyncManager({required this.dioClient, required this.hiveStorage});

  /// Records the active authenticated user/organization scope so automatic
  /// connectivity replays never transmit another account's queued changes.
  void setActiveScope({String? userId, String? orgId}) {
    if (userId != null) {
      _activeUserId = userId.trim().isEmpty ? null : userId.trim();
    }
    if (orgId != null) {
      _activeOrgId = orgId.trim().isEmpty ? null : orgId.trim();
    }
  }

  void clearActiveScope() {
    _activeUserId = null;
    _activeOrgId = null;
  }

  /// Starts listening to connectivity changes and triggers sync when online.
  /// Idempotent: safely replaces any existing connectivity subscription.
  void startListening() {
    _connectivitySubscription?.cancel();
    _connectivitySubscription =
        dioClient.connectivity.onConnectivityChanged.listen((result) {
      if (result != ConnectivityResult.none) {
        syncQueue();
      }
    });
  }

  void _emitEvent(Map<String, dynamic> event) {
    if (!_syncEventController.isClosed) {
      _syncEventController.add(event);
    }
  }

  /// Stops connectivity listening and clears the active account scope without
  /// closing the broadcast stream (safe across logout -> sign-in lifecycles).
  void stopListening() {
    _connectivitySubscription?.cancel();
    _connectivitySubscription = null;
    clearActiveScope();
  }

  void dispose() {
    stopListening();
    if (!_syncEventController.isClosed) {
      _syncEventController.close();
    }
  }

  /// Returns only queue items belonging to the currently active user/org scope.
  List<Map<String, dynamic>> visibleQueueItems({
    String? activeUserId,
    String? activeOrgId,
  }) {
    final effectiveUserId = (activeUserId ?? _activeUserId)?.trim() ?? '';
    final effectiveOrgId = (activeOrgId ?? _activeOrgId)?.trim() ?? '';
    return hiveStorage
        .getQueueItems()
        .where(
          (item) => _belongsToActiveScope(
            item,
            effectiveUserId: effectiveUserId,
            effectiveOrgId: effectiveOrgId,
          ),
        )
        .toList();
  }

  /// Resets a failed/conflicted item owned by the active scope back to PENDING and replays.
  Future<void> retryItem(String itemId) async {
    final target = visibleQueueItems()
        .where((e) => e['id']?.toString() == itemId)
        .firstOrNull;
    if (target == null) return;
    await hiveStorage.resetQueueItemForRetry(itemId);
    _emitEvent(<String, dynamic>{
      'event': 'QUEUED',
      'itemId': itemId,
    });
    await syncQueue();
  }

  /// Resets all failed items belonging to the current scope and replays.
  Future<void> retryAllFailed() async {
    for (final item in visibleQueueItems()) {
      if (item['status']?.toString() != 'FAILED_NEEDS_ATTENTION') continue;
      final id = item['id']?.toString() ?? '';
      if (id.isNotEmpty) {
        await hiveStorage.resetQueueItemForRetry(id);
      }
    }
    await syncQueue();
  }

  /// Explicitly discards a queued item belonging to the active scope only.
  Future<void> discardItem(String itemId) async {
    final target = visibleQueueItems()
        .where((e) => e['id']?.toString() == itemId)
        .firstOrNull;
    if (target == null) return;
    await hiveStorage.removeQueueItem(itemId);
    _emitEvent(<String, dynamic>{
      'event': 'DISCARDED',
      'itemId': itemId,
    });
  }

  bool _belongsToActiveScope(
    Map<String, dynamic> item, {
    required String effectiveUserId,
    required String effectiveOrgId,
  }) {
    final actionTypeUpper = item['actionType']?.toString().toUpperCase() ?? '';
    final itemEndpoint = item['endpoint']?.toString() ?? '';
    final itemOwner = item['ownerId']?.toString().trim() ?? '';

    if (actionTypeUpper == 'UPDATE_ORGANIZATION_PROFILE' &&
        itemEndpoint.startsWith('/organizations/')) {
      if (effectiveOrgId.isEmpty) return false;
      return itemEndpoint == '/organizations/$effectiveOrgId';
    }
    // Never allow unowned personal mutations to cross between athlete accounts.
    if (actionTypeUpper == 'UPDATE_BIOMETRICS' ||
        actionTypeUpper == 'SUBMIT_ATHLETE_APPLICATION' ||
        actionTypeUpper == 'REGISTER_ATHLETE' ||
        actionTypeUpper == 'UPDATE_ATHLETE_REGISTRATION') {
      if (itemOwner.isEmpty || effectiveUserId.isEmpty) return false;
      return itemOwner == effectiveUserId;
    }
    if (itemOwner.isNotEmpty) {
      if (effectiveUserId.isEmpty && effectiveOrgId.isEmpty) return false;
      return itemOwner == effectiveUserId || itemOwner == effectiveOrgId;
    }
    return true;
  }

  /// Iterates and replays cached offline actions securely.
  ///
  /// - Never silently deletes items after repeated failures; pauses them as
  ///   `FAILED_NEEDS_ATTENTION` so the user can review, retry, or discard.
  /// - Never sends another account's or organization's queued edits.
  Future<void> syncQueue({String? activeUserId, String? activeOrgId}) async {
    if (_isSyncing) return;
    _isSyncing = true;

    try {
      final effectiveUserId = (activeUserId ?? _activeUserId)?.trim() ?? '';
      final effectiveOrgId = (activeOrgId ?? _activeOrgId)?.trim() ?? '';
      if (activeUserId != null) {
        _activeUserId = effectiveUserId.isEmpty ? null : effectiveUserId;
      }
      if (activeOrgId != null) {
        _activeOrgId = effectiveOrgId.isEmpty ? null : effectiveOrgId;
      }

      final queue = hiveStorage.getQueueItems();
      if (queue.isEmpty) return;

      // Do not burn retry budgets when the device is genuinely offline.
      try {
        final conn = await dioClient.connectivity.checkConnectivity();
        if (conn == ConnectivityResult.none) return;
      } catch (_) {}

      for (final item in queue) {
        final itemId = item['id']?.toString() ?? '';
        final itemStatus = item['status']?.toString() ?? 'PENDING';
        if (itemStatus == 'CONFLICT_NEEDS_REVIEW' ||
            itemStatus == 'FAILED_NEEDS_ATTENTION') {
          // Paused awaiting explicit user decision (Retry / Resolve / Discard).
          continue;
        }

        if (!_belongsToActiveScope(
          item,
          effectiveUserId: effectiveUserId,
          effectiveOrgId: effectiveOrgId,
        )) {
          // Belongs to a different user or organization — keep safely queued.
          continue;
        }

        final retryCount = (item['retryCount'] as num?)?.toInt() ?? 0;

        // Never discard silently: pause for visible user review after 10 failures.
        if (retryCount >= 10) {
          await hiveStorage.markQueueItemFailed(
            itemId,
            errorReason:
                'Paused after 10 unsuccessful attempts. Tap Retry when connected.',
          );
          _emitEvent(<String, dynamic>{
            'event': 'FAILED',
            'actionType': item['actionType'],
            'itemId': itemId,
          });
          continue;
        }

        // Implement Exponential Backoff: delay retry if item failed previously
        if (retryCount > 0) {
          final backoffMs = min(1000 * pow(2, retryCount).toInt(), 30000); // max 30s
          final itemAgeMs = DateTime.now().millisecondsSinceEpoch - (item['timestamp'] as num).toInt();
          if (itemAgeMs < backoffMs) {
            continue; // skip this run, retry next connection tick
          }
        }

        final idempotencyKey = item['idempotencyKey']?.toString() ?? itemId;
        if (idempotencyKey.isNotEmpty &&
            hiveStorage.isIdempotencyKeyCompleted(idempotencyKey)) {
          await hiveStorage.removeQueueItem(itemId);
          continue;
        }

        final outcome = await _processQueueItem(itemId, item);
        if (outcome == _ProcessOutcome.synced) {
          if (idempotencyKey.isNotEmpty) {
            await hiveStorage.markIdempotencyKeyCompleted(idempotencyKey);
          }
          await hiveStorage.removeQueueItem(itemId);
          _emitEvent(<String, dynamic>{
            'event': 'SYNCED',
            'actionType': item['actionType'],
            'itemId': itemId,
            'idempotencyKey': idempotencyKey,
          });
        } else if (outcome == _ProcessOutcome.pausedConflict) {
          final refreshed = hiveStorage
              .getQueueItems()
              .where((e) => e['id']?.toString() == itemId)
              .firstOrNull;
          _emitEvent(<String, dynamic>{
            'event': 'CONFLICT',
            'actionType': item['actionType'],
            'itemId': itemId,
            'conflictPayload': refreshed?['conflictPayload'],
          });
          continue;
        } else if (outcome == _ProcessOutcome.pausedRejected) {
          _emitEvent(<String, dynamic>{
            'event': 'FAILED',
            'actionType': item['actionType'],
            'itemId': itemId,
          });
          continue;
        } else if (outcome == _ProcessOutcome.offlineDeferred) {
          // Pure network/timeout outage — pause flush without burning a retry count.
          break;
        } else {
          await hiveStorage.incrementRetryCount(itemId);
          // STRICT FIFO ORDERING: Stop flushing on temporary server/rate-limit failure
          break;
        }
      }
    } finally {
      _isSyncing = false;
    }
  }

  /// Additive helper for queueing offline spatial profile or entity mutations
  /// with validated `latitude`, `longitude`, and `locationVisibility` fields.
  Future<Map<String, dynamic>> enqueueSpatialMutation({
    required String actionType,
    required String endpoint,
    required String method,
    required Map<String, dynamic> payload,
    double? latitude,
    double? longitude,
    String? locationVisibility,
    String? idempotencyKey,
  }) {
    final enriched = Map<String, dynamic>.from(payload);
    if (latitude != null && latitude.isFinite && latitude >= -90 && latitude <= 90) {
      enriched['latitude'] = latitude;
    }
    if (longitude != null && longitude.isFinite && longitude >= -180 && longitude <= 180) {
      enriched['longitude'] = longitude;
    }
    if (locationVisibility != null && locationVisibility.trim().isNotEmpty) {
      final normalized = locationVisibility.trim().toUpperCase();
      if (normalized == 'AREA' || normalized == 'TRAVEL_ONLY' || normalized == 'GHOST') {
        enriched['locationVisibility'] = normalized;
      }
    }
    return hiveStorage.enqueueAction(
      actionType: actionType,
      endpoint: endpoint,
      method: method,
      payload: enriched,
      idempotencyKey: idempotencyKey,
    );
  }

  static const Set<String> _matchSubmissionActionTypes = <String>{
    'MATCH_SUBMISSION',
    'SUBMIT_MATCH',
    'SUBMIT_REFEREE_MATCH_RESULT',
    'OVERRIDE_REFEREE_MATCH_RESULT',
  };

  bool _isMatchSubmissionItem(String actionType, String endpoint) {
    if (_matchSubmissionActionTypes.contains(actionType.toUpperCase())) {
      return true;
    }
    return endpoint.contains('/matches');
  }

  bool _isBiometricsUpdateItem(String actionType, String endpoint) {
    return actionType.toUpperCase() == 'UPDATE_BIOMETRICS' ||
        endpoint.contains('/athletes/biometrics');
  }

  /// Processes individual transaction with conflict resolution, /sync/queue envelope support, and replay safety
  Future<_ProcessOutcome> _processQueueItem(String itemId, Map<String, dynamic> item) async {
    final String endpoint = item['endpoint']?.toString() ?? '/sync/queue';
    final String method = item['method']?.toString().toUpperCase() ?? 'POST';
    final String actionType = item['actionType']?.toString() ?? 'GENERIC_MUTATION';
    final Map<String, dynamic> rawPayload = Map<String, dynamic>.from(item['payload'] ?? {});
    final String idempotencyKey = item['idempotencyKey']?.toString() ?? itemId;

    // Normalize optional spatial fields (latitude, longitude, locationVisibility) if present
    // so queued profile/club/event/venue mutations preserve exact numeric types on replay.
    if (rawPayload['latitude'] != null) {
      final parsedLat = rawPayload['latitude'] is num
          ? (rawPayload['latitude'] as num).toDouble()
          : double.tryParse(rawPayload['latitude'].toString());
      if (parsedLat != null && parsedLat.isFinite && parsedLat >= -90 && parsedLat <= 90) {
        rawPayload['latitude'] = parsedLat;
      } else {
        rawPayload.remove('latitude');
      }
    }
    if (rawPayload['longitude'] != null) {
      final parsedLng = rawPayload['longitude'] is num
          ? (rawPayload['longitude'] as num).toDouble()
          : double.tryParse(rawPayload['longitude'].toString());
      if (parsedLng != null && parsedLng.isFinite && parsedLng >= -180 && parsedLng <= 180) {
        rawPayload['longitude'] = parsedLng;
      } else {
        rawPayload.remove('longitude');
      }
    }
    if (rawPayload['locationVisibility'] != null) {
      final normalizedVis = rawPayload['locationVisibility'].toString().trim().toUpperCase();
      if (normalizedVis == 'AREA' ||
          normalizedVis == 'TRAVEL_ONLY' ||
          normalizedVis == 'GHOST') {
        rawPayload['locationVisibility'] = normalizedVis;
      } else {
        rawPayload.remove('locationVisibility');
      }
    }

    // Idempotency and Replay Protection: pass item ID as request header/key
    rawPayload['idempotencyKey'] = idempotencyKey;
    rawPayload['offlineTimestamp'] = item['timestamp'];

    final Map<String, dynamic> requestBody = endpoint == '/sync/queue'
        ? <String, dynamic>{
            'idempotencyKey': idempotencyKey,
            'actionType': actionType,
            'payload': rawPayload,
          }
        : rawPayload;

    try {
      Response response;
      if (method == 'POST') {
        response = await dioClient.dio.post(
          endpoint,
          data: requestBody,
          options: Options(headers: {'X-Idempotency-Key': idempotencyKey}),
        );
      } else if (method == 'PUT') {
        response = await dioClient.dio.put(
          endpoint,
          data: requestBody,
          options: Options(headers: {'X-Idempotency-Key': idempotencyKey}),
        );
      } else if (method == 'PATCH') {
        response = await dioClient.dio.patch(
          endpoint,
          data: requestBody,
          options: Options(headers: {'X-Idempotency-Key': idempotencyKey}),
        );
      } else {
        response = await dioClient.dio.delete(
          endpoint,
          data: requestBody,
          options: Options(headers: {'X-Idempotency-Key': idempotencyKey}),
        );
      }

      if (response.statusCode == 200 || response.statusCode == 201 || response.statusCode == 202) {
        return _ProcessOutcome.synced;
      }

      // Conflict Resolution: pause for explicit user review (never silently drop!)
      if (response.statusCode == 409) {
        final conflictData = response.data is Map
            ? Map<String, dynamic>.from(response.data as Map)
            : <String, dynamic>{
                'message': 'Conflict detected on server. Tap to review.',
              };
        await hiveStorage.markQueueItemConflict(itemId, conflictData);
        return _ProcessOutcome.pausedConflict;
      }
      if (response.statusCode == 400 || response.statusCode == 422) {
        final msg = (response.data is Map
                ? (response.data['detail'] ?? response.data['message'] ?? response.data['error'])
                : null)
            ?.toString()
            .trim();
        await hiveStorage.markQueueItemFailed(
          itemId,
          errorReason: (msg != null && msg.isNotEmpty)
              ? msg
              : 'Server rejected this change (HTTP ${response.statusCode}).',
          statusCode: response.statusCode,
        );
        return _ProcessOutcome.pausedRejected;
      }
      return _ProcessOutcome.retryableFailure;
    } on DioException catch (e) {
      if (e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.sendTimeout ||
          e.type == DioExceptionType.receiveTimeout) {
        return _ProcessOutcome.offlineDeferred;
      }

      int? statusCode = e.response?.statusCode;
      ApiException? apiErr;
      if (e.error is ApiException) {
        apiErr = e.error as ApiException;
        statusCode = apiErr.status;
      }

      // Pause queued match submission, biometrics update, or any other HTTP 409 conflict
      if (statusCode == 409) {
        final conflictMap = apiErr?.rawData ??
            (e.response?.data is Map
                ? Map<String, dynamic>.from(e.response!.data as Map)
                : <String, dynamic>{
                    'code': apiErr?.code ??
                        (_isBiometricsUpdateItem(actionType, endpoint)
                            ? 'BIOMETRICS_VERSION_CONFLICT'
                            : (_isMatchSubmissionItem(actionType, endpoint)
                                ? 'RECENT_MATCH_CONFLICT'
                                : 'SERVER_CONFLICT')),
                    'message': apiErr?.detail ?? 'Server conflict detected.',
                    if (_isMatchSubmissionItem(actionType, endpoint)) ...{
                      'canOverride': apiErr?.canOverride ?? true,
                      'canRecordNextRound': apiErr?.canRecordNextRound ?? false,
                      'existingMatch': apiErr?.existingMatch,
                    },
                  });
        await hiveStorage.markQueueItemConflict(itemId, conflictMap);
        return _ProcessOutcome.pausedConflict;
      }

      // Pause cross-org unauthorized org profile edits so they cannot block later orgs.
      if ((statusCode == 401 || statusCode == 403) &&
          actionType.toUpperCase() == 'UPDATE_ORGANIZATION_PROFILE') {
        await hiveStorage.markQueueItemConflict(
          itemId,
          <String, dynamic>{
            'code': 'ORGANIZATION_AUTH_REQUIRED',
            'message':
                'Sign back into the original organization to replay this edit.',
            'endpoint': endpoint,
          },
        );
        return _ProcessOutcome.pausedConflict;
      }

      // Fallback to unified /sync/queue endpoint if direct route returned 404/405
      if (endpoint != '/sync/queue' && (statusCode == 404 || statusCode == 405)) {
        try {
          final fallbackRes = await dioClient.dio.post(
            '/sync/queue',
            data: <String, dynamic>{
              'idempotencyKey': idempotencyKey,
              'actionType': actionType,
              'payload': rawPayload,
            },
            options: Options(headers: {'X-Idempotency-Key': idempotencyKey}),
          );
          if (fallbackRes.statusCode == 200 ||
              fallbackRes.statusCode == 201 ||
              fallbackRes.statusCode == 202) {
            return _ProcessOutcome.synced;
          }
          if (fallbackRes.statusCode == 409) {
            await hiveStorage.markQueueItemConflict(
              itemId,
              fallbackRes.data is Map
                  ? Map<String, dynamic>.from(fallbackRes.data as Map)
                  : <String, dynamic>{'message': 'Conflict on replay.'},
            );
            return _ProcessOutcome.pausedConflict;
          }
        } catch (_) {}
      }

      // HTTP 429 is temporary (rate limit / cooldown) — keep pending and retry with backoff.
      if (statusCode == 429) {
        return _ProcessOutcome.retryableFailure;
      }

      // Client validation rejections (400 / 422): NEVER mark as synced or drop silently!
      // Pause visibly so the user can inspect, retry, or discard explicitly.
      if (statusCode == 400 || statusCode == 422) {
        final serverMsg = (apiErr?.detail ??
                (e.response?.data is Map
                    ? (e.response!.data['detail'] ??
                        e.response!.data['message'] ??
                        e.response!.data['error'])
                    : null))
            ?.toString()
            .trim();
        await hiveStorage.markQueueItemFailed(
          itemId,
          errorReason: (serverMsg != null && serverMsg.isNotEmpty)
              ? serverMsg
              : 'Server rejected this change (HTTP $statusCode).',
          statusCode: statusCode,
        );
        return _ProcessOutcome.pausedRejected;
      }
      return _ProcessOutcome.retryableFailure;
    } catch (_) {
      return _ProcessOutcome.retryableFailure;
    }
  }
}

enum _ProcessOutcome {
  synced,
  pausedConflict,
  pausedRejected,
  offlineDeferred,
  retryableFailure,
}
