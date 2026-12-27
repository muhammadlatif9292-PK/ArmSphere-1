import 'package:hive_flutter/hive_flutter.dart';

class HiveStorage {
  static const String _syncQueueBoxName = 'offline_sync_queue';
  static const String _cacheBoxName = 'local_data_cache';
  static const String _themeEntitlementsBoxName = 'theme_entitlements_v1';

  bool _isInitialized = false;
  late final Box<Map<dynamic, dynamic>> _syncQueueBox;
  late final Box<dynamic> _cacheBox;
  late final Box<dynamic> _themeEntitlementsBox;

  Future<void> initialize() async {
    if (_isInitialized) return;
    await Hive.initFlutter();
    _syncQueueBox = await Hive.openBox<Map<dynamic, dynamic>>(_syncQueueBoxName);
    _cacheBox = await Hive.openBox<dynamic>(_cacheBoxName);
    _themeEntitlementsBox = await Hive.openBox<dynamic>(_themeEntitlementsBoxName);
    _isInitialized = true;
  }

  // Cache Operations
  Future<void> cacheData(String key, dynamic value) async {
    if (!_isInitialized) return;
    await _cacheBox.put(key, value);
  }

  dynamic getCachedData(String key) {
    if (!_isInitialized) return null;
    return _cacheBox.get(key);
  }

  Future<void> evictCache(String key) async {
    if (!_isInitialized) return;
    await _cacheBox.delete(key);
  }

  /// Alias for evictCache for backward-compatibility with repository calls
  Future<void> deleteCachedData(String key) async {
    await evictCache(key);
  }

  /// Evicts all cached entries whose string keys start with [prefix].
  /// Used for targeted cache invalidation across admin mutations,
  /// session teardown, and role switching.
  Future<void> evictByPrefix(String prefix) async {
    if (!_isInitialized) return;
    final keysToDelete = <dynamic>[];
    for (final key in _cacheBox.keys) {
      if (key is String && key.startsWith(prefix)) {
        keysToDelete.add(key);
      }
    }
    for (final key in keysToDelete) {
      await _cacheBox.delete(key);
    }
  }

  Future<void> clearAllCaches() async {
    if (!_isInitialized) return;
    await _cacheBox.clear();
  }

  /// Stores the last server-verified theme entitlement payload in an isolated
  /// per-user box so offline saved-account switches retain prior verified access.
  Future<void> cacheThemeEntitlements(String userId, dynamic value) async {
    if (!_isInitialized) return;
    await _themeEntitlementsBox.put(userId, value);
  }

  dynamic getCachedThemeEntitlements(String userId) {
    if (!_isInitialized) return null;
    return _themeEntitlementsBox.get(userId);
  }

  Future<void> evictThemeEntitlements(String userId) async {
    if (!_isInitialized) return;
    await _themeEntitlementsBox.delete(userId);
  }

  int _sequenceCounter = 0;
  static const String _completedIdempotencyCacheKey =
      'completed_sync_idempotency_keys_v1';
  final Set<String> _completedIdempotencyKeys = <String>{};

  static const Set<String> _coalescibleActionTypes = <String>{
    'SAVE_TOURNAMENT_DRAFT',
    'UPDATE_RELEASED_TOURNAMENT',
    'UPDATE_SPECTATOR_GATE_CONFIG',
    'UPDATE_BIOMETRICS',
    'UPDATE_ORGANIZATION_PROFILE',
  };

  Set<String> _loadCompletedIdempotencyKeys() {
    if (_completedIdempotencyKeys.isNotEmpty) {
      return _completedIdempotencyKeys;
    }
    if (!_isInitialized) return _completedIdempotencyKeys;
    try {
      final raw = _cacheBox.get(_completedIdempotencyCacheKey);
      if (raw is List) {
        _completedIdempotencyKeys.addAll(raw.map((e) => e.toString()));
      }
    } catch (_) {}
    return _completedIdempotencyKeys;
  }

  Future<void> markIdempotencyKeyCompleted(String idempotencyKey) async {
    if (idempotencyKey.trim().isEmpty) return;
    final set = _loadCompletedIdempotencyKeys();
    set.add(idempotencyKey.trim());
    if (_isInitialized) {
      try {
        await _cacheBox.put(_completedIdempotencyCacheKey, set.toList());
      } catch (_) {}
    }
  }

  bool isIdempotencyKeyCompleted(String idempotencyKey) {
    if (idempotencyKey.trim().isEmpty) return false;
    return _loadCompletedIdempotencyKeys().contains(idempotencyKey.trim());
  }

  // Sync Queue Operations (Strict Chronological FIFO + Idempotency Deduplication)
  Future<Map<String, dynamic>> enqueueAction({
    required String actionType,
    required String endpoint,
    required Map<String, dynamic> payload,
    required String method,
    String? idempotencyKey,
    String? ownerId,
  }) async {
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    _sequenceCounter++;
    final resolvedIdempotencyKey = (idempotencyKey ??
            payload['idempotencyKey']?.toString() ??
            'idem_${actionType}_${timestamp}_$_sequenceCounter')
        .trim();
    final trimmedOwner = ownerId?.trim() ?? '';

    // 1. Guard against already-completed non-coalescible idempotency keys
    if (!_coalescibleActionTypes.contains(actionType) &&
        isIdempotencyKeyCompleted(resolvedIdempotencyKey)) {
      return <String, dynamic>{
        'id': 'dedup_completed_$resolvedIdempotencyKey',
        'idempotencyKey': resolvedIdempotencyKey,
        'actionType': actionType,
        'endpoint': endpoint,
        'payload': payload,
        'method': method,
        'timestamp': timestamp,
        'sequence': _sequenceCounter,
        'retryCount': 0,
        'alreadyCompleted': true,
      };
    }

    // 2. Check if an item with the same idempotencyKey is already queued in the outbox
    if (_isInitialized) {
      for (final key in _syncQueueBox.keys) {
        final existing = _syncQueueBox.get(key);
        if (existing != null &&
            existing['idempotencyKey']?.toString() == resolvedIdempotencyKey) {
          final existingMap = Map<String, dynamic>.from(existing);
          if (_coalescibleActionTypes.contains(actionType)) {
            final updatedItem = <String, dynamic>{
              ...existingMap,
              'payload': {
                ...payload,
                'idempotencyKey': resolvedIdempotencyKey,
              },
            };
            await _syncQueueBox.put(existingMap['id'], updatedItem);
            return updatedItem;
          }
          // Non-coalescible action (e.g. referee result, athlete apply): return existing FIFO item without duplicating
          return existingMap;
        }
      }
    }

    final queueItem = <String, dynamic>{
      'id': '${actionType}_${timestamp}_$_sequenceCounter',
      'idempotencyKey': resolvedIdempotencyKey,
      'actionType': actionType,
      'endpoint': endpoint,
      'payload': {
        ...payload,
        'idempotencyKey': resolvedIdempotencyKey,
      },
      'method': method,
      'timestamp': timestamp,
      'sequence': _sequenceCounter,
      'retryCount': 0,
      'status': 'PENDING',
      if (trimmedOwner.isNotEmpty) 'ownerId': trimmedOwner,
    };
    if (_isInitialized) {
      await _syncQueueBox.put(queueItem['id'], queueItem);
    }
    return queueItem;
  }

  List<Map<String, dynamic>> getQueueItems() {
    if (!_isInitialized) return const <Map<String, dynamic>>[];
    return _syncQueueBox.values
        .map((e) => Map<String, dynamic>.from(e))
        .toList()
      ..sort((a, b) {
        final cmp = (a['timestamp'] as num).compareTo(b['timestamp'] as num);
        if (cmp != 0) return cmp;
        return ((a['sequence'] as num?) ?? 0).compareTo((b['sequence'] as num?) ?? 0);
      });
  }

  int getPendingQueueCount() {
    if (!_isInitialized) return 0;
    return _syncQueueBox.length;
  }

  Future<void> removeQueueItem(String id) async {
    if (!_isInitialized) return;
    await _syncQueueBox.delete(id);
  }

  Future<void> incrementRetryCount(String id) async {
    if (!_isInitialized) return;
    final item = _syncQueueBox.get(id);
    if (item != null) {
      final updated = Map<dynamic, dynamic>.from(item);
      updated['retryCount'] = ((updated['retryCount'] as num?)?.toInt() ?? 0) + 1;
      await _syncQueueBox.put(id, updated);
    }
  }

  /// Marks an offline queue item as paused due to an HTTP 409 match conflict so
  /// the background loop skips it and the Referee UI can prompt for Override / Next Round / Cancel.
  Future<void> markQueueItemConflict(
    String id,
    Map<String, dynamic> conflictPayload,
  ) async {
    if (!_isInitialized) return;
    final item = _syncQueueBox.get(id);
    if (item != null) {
      final updated = Map<String, dynamic>.from(item);
      updated['status'] = 'CONFLICT_NEEDS_REVIEW';
      updated['conflictPayload'] = conflictPayload;
      updated['conflictDetectedAt'] = DateTime.now().millisecondsSinceEpoch;
      await _syncQueueBox.put(id, updated);
    }
  }

  /// Updates a conflicted queue item with the referee's chosen resolution payload
  /// (e.g. submissionMode: 'OVERRIDE' or 'NEXT_ROUND') and resumes it for sync.
  Future<void> updateQueueItemForResolution(
    String id,
    Map<String, dynamic> updatedPayload, {
    String? newIdempotencyKey,
  }) async {
    if (!_isInitialized) return;
    final item = _syncQueueBox.get(id);
    if (item != null) {
      final updated = Map<String, dynamic>.from(item);
      final resolvedKey =
          (newIdempotencyKey ?? updatedPayload['idempotencyKey']?.toString() ?? updated['idempotencyKey']?.toString() ?? id).trim();
      updated['status'] = 'PENDING';
      updated.remove('conflictPayload');
      updated['retryCount'] = 0;
      updated['idempotencyKey'] = resolvedKey;
      updated['payload'] = <String, dynamic>{
        ...updatedPayload,
        'idempotencyKey': resolvedKey,
      };
      await _syncQueueBox.put(id, updated);
    }
  }

  List<Map<String, dynamic>> getConflictedQueueItems() {
    if (!_isInitialized) return const <Map<String, dynamic>>[];
    return getQueueItems()
        .where((item) => item['status']?.toString() == 'CONFLICT_NEEDS_REVIEW')
        .toList();
  }

  List<Map<String, dynamic>> getQueueItemsByActionType(String actionType) {
    if (!_isInitialized) return const <Map<String, dynamic>>[];
    final target = actionType.trim().toUpperCase();
    return getQueueItems()
        .where((item) => (item['actionType']?.toString() ?? '').toUpperCase() == target)
        .toList();
  }

  Future<void> markQueueItemFailed(
    String id, {
    required String errorReason,
    int? statusCode,
  }) async {
    if (!_isInitialized) return;
    final item = _syncQueueBox.get(id);
    if (item != null) {
      final updated = Map<String, dynamic>.from(item);
      updated['status'] = 'FAILED_NEEDS_ATTENTION';
      updated['lastError'] = errorReason;
      if (statusCode != null) {
        updated['lastStatusCode'] = statusCode;
      }
      updated['failedAt'] = DateTime.now().millisecondsSinceEpoch;
      await _syncQueueBox.put(id, updated);
    }
  }

  Future<void> resetQueueItemForRetry(String id) async {
    if (!_isInitialized) return;
    final item = _syncQueueBox.get(id);
    if (item != null) {
      final updated = Map<String, dynamic>.from(item);
      updated['status'] = 'PENDING';
      updated['retryCount'] = 0;
      updated.remove('lastError');
      updated.remove('lastStatusCode');
      updated.remove('failedAt');
      updated.remove('conflictPayload');
      updated.remove('conflictDetectedAt');
      await _syncQueueBox.put(id, updated);
    }
  }

  List<Map<String, dynamic>> getFailedQueueItems() {
    if (!_isInitialized) return const <Map<String, dynamic>>[];
    return getQueueItems()
        .where((item) => item['status']?.toString() == 'FAILED_NEEDS_ATTENTION')
        .toList();
  }

  Future<void> clearQueueForOwner(String ownerId) async {
    if (!_isInitialized) return;
    final target = ownerId.trim();
    if (target.isEmpty) return;
    final toDelete = <dynamic>[];
    for (final key in _syncQueueBox.keys) {
      final item = _syncQueueBox.get(key);
      if (item != null && item['ownerId']?.toString().trim() == target) {
        toDelete.add(key);
      }
    }
    for (final key in toDelete) {
      await _syncQueueBox.delete(key);
    }
  }

  Future<void> clearQueue() async {
    if (!_isInitialized) return;
    await _syncQueueBox.clear();
  }
}
