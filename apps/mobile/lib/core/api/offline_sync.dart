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
  StreamSubscription? _connectivitySubscription;
  final StreamController<Map<String, dynamic>> _syncEventController =
      StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get syncEvents => _syncEventController.stream;

  OfflineSyncManager({required this.dioClient, required this.hiveStorage});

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

  void dispose() {
    _connectivitySubscription?.cancel();
    _syncEventController.close();
  }

  /// Iterates and replays cached offline actions securely.
  ///
  /// When [activeOrgId] is provided, queued `UPDATE_ORGANIZATION_PROFILE` items
  /// belonging to a different organization are skipped without consuming retries
  /// or blocking the current organization's queue.
  Future<void> syncQueue({String? activeOrgId}) async {
    if (_isSyncing) return;
    _isSyncing = true;

    final queue = hiveStorage.getQueueItems();
    if (queue.isEmpty) {
      _isSyncing = false;
      return;
    }

    // Do not burn retry budgets when the device is genuinely offline.
    try {
      final conn = await dioClient.connectivity.checkConnectivity();
      if (conn == ConnectivityResult.none) {
        _isSyncing = false;
        return;
      }
    } catch (_) {}

    final trimmedActiveOrgId = activeOrgId?.trim() ?? '';

    for (final item in queue) {
      final itemId = item['id']?.toString() ?? '';
      final itemStatus = item['status']?.toString() ?? 'PENDING';
      if (itemStatus == 'CONFLICT_NEEDS_REVIEW') {
        // Paused awaiting explicit Referee review (Override / Next Round / Cancel).
        // Skip without blocking non-conflicting items or spinning in a retry loop.
        continue;
      }

      final actionTypeUpper = item['actionType']?.toString().toUpperCase() ?? '';
      final itemEndpoint = item['endpoint']?.toString() ?? '';
      if (trimmedActiveOrgId.isNotEmpty &&
          actionTypeUpper == 'UPDATE_ORGANIZATION_PROFILE' &&
          itemEndpoint.startsWith('/organizations/') &&
          itemEndpoint != '/organizations/$trimmedActiveOrgId') {
        // Belongs to a different organization session — defer until that org signs in.
        continue;
      }

      final retryCount = (item['retryCount'] as num?)?.toInt() ?? 0;

      // Poison pill eviction: if an item repeatedly fails 10 times, discard it
      // to avoid permanent queue blocking and resource exhaustion.
      if (retryCount >= 10) {
        await hiveStorage.removeQueueItem(itemId);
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

      final success = await _processQueueItem(itemId, item);
      if (success) {
        // Re-check if the item was paused into CONFLICT_NEEDS_REVIEW inside _processQueueItem
        final refreshed = hiveStorage
            .getQueueItems()
            .where((e) => e['id']?.toString() == itemId)
            .firstOrNull;
        if (refreshed != null &&
            refreshed['status']?.toString() == 'CONFLICT_NEEDS_REVIEW') {
          _syncEventController.add(<String, dynamic>{
            'event': 'CONFLICT',
            'actionType': item['actionType'],
            'itemId': itemId,
            'conflictPayload': refreshed['conflictPayload'],
          });
          continue;
        }
        if (idempotencyKey.isNotEmpty) {
          await hiveStorage.markIdempotencyKeyCompleted(idempotencyKey);
        }
        await hiveStorage.removeQueueItem(itemId);
        _syncEventController.add(<String, dynamic>{
          'event': 'SYNCED',
          'actionType': item['actionType'],
          'itemId': itemId,
          'idempotencyKey': idempotencyKey,
        });
      } else {
        await hiveStorage.incrementRetryCount(itemId);
        // STRICT FIFO ORDERING: Stop flushing the remaining queue on network/server failure
        // so later actions (e.g. Round 2 result or second match) never execute before earlier actions!
        break;
      }
    }

    _isSyncing = false;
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
  Future<bool> _processQueueItem(String itemId, Map<String, dynamic> item) async {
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
        return true;
      }

      // Conflict Resolution: if match submission or biometrics update conflicts, pause for explicit review
      if (response.statusCode == 409) {
        if ((_isMatchSubmissionItem(actionType, endpoint) ||
                _isBiometricsUpdateItem(actionType, endpoint)) &&
            response.data is Map) {
          await hiveStorage.markQueueItemConflict(
            itemId,
            Map<String, dynamic>.from(response.data as Map),
          );
        }
        return true;
      }
      return false;
    } on DioException catch (e) {
      int? statusCode = e.response?.statusCode;
      ApiException? apiErr;
      if (e.error is ApiException) {
        apiErr = e.error as ApiException;
        statusCode = apiErr.status;
      }

      // Pause queued match submission or biometrics update on HTTP 409 so user can resolve without silently overwriting newer server data
      if (statusCode == 409 &&
          (_isMatchSubmissionItem(actionType, endpoint) ||
              _isBiometricsUpdateItem(actionType, endpoint))) {
        final conflictMap = apiErr?.rawData ??
            (e.response?.data is Map
                ? Map<String, dynamic>.from(e.response!.data as Map)
                : <String, dynamic>{
                    'code': apiErr?.code ??
                        (_isBiometricsUpdateItem(actionType, endpoint)
                            ? 'BIOMETRICS_VERSION_CONFLICT'
                            : 'RECENT_MATCH_CONFLICT'),
                    'message': apiErr?.detail ?? 'Server conflict detected.',
                    if (_isMatchSubmissionItem(actionType, endpoint)) ...{
                      'canOverride': apiErr?.canOverride ?? true,
                      'canRecordNextRound': apiErr?.canRecordNextRound ?? false,
                      'existingMatch': apiErr?.existingMatch,
                    },
                  });
        await hiveStorage.markQueueItemConflict(itemId, conflictMap);
        return true;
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
        return true;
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
              fallbackRes.statusCode == 202 ||
              fallbackRes.statusCode == 409) {
            return true;
          }
        } catch (_) {}
      }

      // In case of client validation failure (400), unprocessable payload (422),
      // cooldown/cap block (429), or non-match processed duplicate (409),
      // drop the item from the queue so unrecoverable mutations don't choke sync.
      if (statusCode != null &&
          (statusCode == 400 ||
              statusCode == 422 ||
              statusCode == 429 ||
              statusCode == 409)) {
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }
}
