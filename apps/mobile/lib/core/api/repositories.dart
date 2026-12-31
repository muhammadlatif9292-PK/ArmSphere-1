import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'dio_client.dart';
import '../storage/hive_storage.dart';
import '../utils/error_formatter.dart';
import '../../features/athlete/models/physical_biometrics.dart';
import '../../features/tournament/services/tournament_offline_store.dart';
import '../../features/match/models/match_dossier_models.dart';
import '../cache/mythic_swr_cache.dart';
import '../widgets/official_qr_pass_sheet.dart';

/// Base Repository with support for retries, cancellation, and offline fallback
abstract class BaseRepository {
  final DioClient dioClient;
  final HiveStorage hiveStorage;

  BaseRepository({required this.dioClient, required this.hiveStorage});

  /// Executes a request with retry logic, cancellation support, and offline fallback.
  Future<T> executeRequest<T>({
    required Future<Response> Function(CancelToken? cancelToken) request,
    required T Function(dynamic data) parse,
    required String cacheKey,
    CancelToken? cancelToken,
    int maxRetries = 3,
    Duration retryDelay = const Duration(seconds: 2),
    bool isMutation = false,
  }) async {
    int attempts = 0;
    final effectiveRetries = isMutation ? 1 : maxRetries;
    while (attempts < effectiveRetries) {
      try {
        attempts++;
        final response = await request(cancelToken);
        
        // Success - cache the response data and return parsed object
        if (response.statusCode == 200 || response.statusCode == 201) {
          if (!isMutation) {
            await hiveStorage.cacheData(cacheKey, response.data);
          }
          return parse(response.data);
        }
      } on DioException catch (e) {
        final isNetworkError = e.type == DioExceptionType.connectionError ||
            e.type == DioExceptionType.connectionTimeout ||
            e.type == DioExceptionType.sendTimeout ||
            e.type == DioExceptionType.receiveTimeout ||
            e.error is OfflineException;

        // If it's a structural 4xx or 5xx API exception, handle it or rethrow
        if (e.error is ApiException) {
          final apiException = e.error as ApiException;
          // RFC-7807 error is bubble-raised directly to user interface
          throw apiException;
        }

        // If network error and we have offline cached fallback, return cache
        if (isNetworkError) {
          if (isMutation) {
            throw OfflineException('Network error: Unable to complete server mutation while offline.');
          }
          final cached = hiveStorage.getCachedData(cacheKey);
          if (cached != null) {
            return parse(cached);
          }
          if (attempts >= effectiveRetries) {
            throw OfflineException('No connection. No offline cache available.');
          }
        }

        // If cancelled, throw immediate error
        if (e.type == DioExceptionType.cancel) {
          throw Exception('Request cancelled by user.');
        }

        // Wait before retrying
        if (attempts < effectiveRetries && isNetworkError) {
          await Future.delayed(retryDelay * attempts);
          continue;
        }

        rethrow;
      } catch (e) {
        if (attempts >= effectiveRetries) {
          rethrow;
        }
      }
    }
    throw Exception('Request execution failed after $effectiveRetries retries.');
  }
}

class AuthRepository extends BaseRepository {
  AuthRepository({required super.dioClient, required super.hiveStorage});

  /// Unwraps the `{ success, data: ... }` envelope used by the auth API.
  Map<String, dynamic> _unwrap(dynamic data) {
    if (data is Map && data['data'] is Map) {
      return Map<String, dynamic>.from(data['data'] as Map);
    }
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }

  /// Surfaces interceptor-produced exceptions as-is so the UI shows the
  /// real problem (invalid credentials, offline, session expired).
  Never _rethrowAuthError(DioException e) {
    final inner = e.error;
    if (inner is ApiException) throw inner;
    if (inner is OfflineException) throw inner;
    final message = AppErrorFormatter.format(e);
    throw ApiException(
      type: 'auth:network-error',
      title: 'Authentication Error',
      status: e.response?.statusCode ?? 400,
      detail: message,
    );
  }

  /// Credential flows never go through [BaseRepository.executeRequest]:
  /// that helper caches successful payloads into plaintext Hive, which must
  /// never hold bearer tokens. Session persistence is owned by AuthNotifier.
  Future<Map<String, dynamic>> register(
    String email,
    String password,
    String fullName, {
    String? username,
    CancelToken? cancelToken,
  }) async {
    final sanitizedUsername = (username != null && username.trim().isNotEmpty)
        ? username.trim()
        : () {
            final raw = email.split('@').first.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '');
            return raw.length >= 3 ? raw : '${raw}arm'.padRight(3, '0');
          }();

    try {
      final response = await dioClient.dio.post('/auth/register', data: {
        'email': email,
        'username': sanitizedUsername,
        'password': password,
        'fullName': fullName,
      }, cancelToken: cancelToken);
      return _unwrap(response.data);
    } on DioException catch (e) {
      _rethrowAuthError(e);
    }
  }

  Future<Map<String, dynamic>> login(String email, String password, {CancelToken? cancelToken}) async {
    try {
      final response = await dioClient.dio.post('/auth/login', data: {
        'email': email,
        'password': password,
      }, cancelToken: cancelToken);
      return _unwrap(response.data);
    } on DioException catch (e) {
      _rethrowAuthError(e);
    }
  }

  Future<Map<String, dynamic>> verifyMfa(String code, {required String userId, CancelToken? cancelToken}) async {
    try {
      final response = await dioClient.dio.post('/auth/mfa/verify', data: {
        'userId': userId,
        'code': code,
      }, cancelToken: cancelToken);
      return _unwrap(response.data);
    } on DioException catch (e) {
      _rethrowAuthError(e);
    }
  }

  Future<void> requestPasswordReset(String email, {CancelToken? cancelToken}) async {
    await dioClient.dio.post(
      '/auth/password-reset/request',
      data: {'email': email},
      cancelToken: cancelToken,
    );
  }

  Future<void> resetPassword(String token, String password, {CancelToken? cancelToken}) async {
    await dioClient.dio.post(
      '/auth/password-reset/reset',
      data: {'token': token, 'password': password},
      cancelToken: cancelToken,
    );
  }

  Future<void> _evictUserSessionCaches() async {
    const keys = <String>[
      'auth_session_user',
      'auth_role_intent',
      'auth_active_role',
      'local_created_organizations',
      'local_my_registrations',
      'local_lifecycle_notifications',
      'local_conversations_list',
      'athlete_profile_self',
      'athlete_biometrics_self',
      'tournaments_list',
      'brackets_list',
      'notifications_list',
      'my_teams',
      'blocked_users_list',
      'user_communication_preferences',
      'my_tickets_list',
      'disputes_list',
      'organizations_featured',
    ];
    OfflineQrPassCache.clearMemoryCache();
    MythicSwrStore.clearGlobalMemoryCache();
    TournamentOfflineStore.clearUserSessionMemory();
    BoutCelebrationTracker.clearMemory();
    for (final k in keys) {
      try {
        await hiveStorage.evictCache(k);
      } catch (_) {}
    }
    try {
      await hiveStorage.evictByPrefix('local_my_registrations_');
      await hiveStorage.evictByPrefix('my_event_registrations_');
      await hiveStorage.evictByPrefix('global_released_tournaments_');
      await hiveStorage.evictByPrefix('operator_step1_tournaments_');
    } catch (_) {}
    try {
      await hiveStorage.clearAllCaches();
    } catch (_) {}
    // Unsent offline queue items remain preserved under their own ownerId
    // and are never sent under a different account.
  }

  Future<void> logout({CancelToken? cancelToken}) async {
    try {
      await dioClient.dio.post('/auth/logout', cancelToken: cancelToken);
    } catch (_) {
      // Best-effort remote revocation: network/server failures must never
      // prevent local credential and session cleanup.
    } finally {
      await dioClient.secureStorage.clearSession();
      await _evictUserSessionCaches();
    }
  }

  Future<void> deleteAccount({CancelToken? cancelToken}) async {
    try {
      await dioClient.dio.delete('/auth/me', cancelToken: cancelToken);
    } finally {
      await dioClient.secureStorage.clearSession();
      await _evictUserSessionCaches();
    }
  }

  Future<Map<String, dynamic>> getUserRoles({CancelToken? cancelToken}) async {
    try {
      final response = await dioClient.dio.get('/auth/roles', cancelToken: cancelToken);
      return _unwrap(response.data);
    } on DioException catch (e) {
      _rethrowAuthError(e);
    }
  }

  Future<Map<String, dynamic>> applyForRole({
    required String role,
    String? targetIssuerType,
    String? targetOrganizationId,
    String? targetTeamId,
    String? experienceDetails,
    String? certificationNumber,
    dynamic documents,
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await dioClient.dio.post('/auth/roles/apply', data: {
        'role': role,
        if (targetIssuerType != null && targetIssuerType.trim().isNotEmpty)
          'targetIssuerType': targetIssuerType.trim().toUpperCase(),
        if (targetOrganizationId != null && targetOrganizationId.trim().isNotEmpty)
          'targetOrganizationId': targetOrganizationId.trim(),
        if (targetTeamId != null && targetTeamId.trim().isNotEmpty)
          'targetTeamId': targetTeamId.trim(),
        if (experienceDetails != null) 'experienceDetails': experienceDetails,
        if (certificationNumber != null) 'certificationNumber': certificationNumber,
        if (documents != null) 'documents': documents,
      }, cancelToken: cancelToken);
      return _unwrap(response.data);
    } on DioException catch (e) {
      _rethrowAuthError(e);
    }
  }

  Future<List<Map<String, dynamic>>> getRoleApplications({CancelToken? cancelToken}) async {
    try {
      final response = await dioClient.dio.get('/auth/roles/applications', cancelToken: cancelToken);
      final raw = response.data;
      if (raw is Map && raw['data'] is List) {
        return (raw['data'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      }
      if (raw is List) {
        return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      }
      return const [];
    } on DioException catch (e) {
      _rethrowAuthError(e);
    }
  }

  /// Validates and rotates a saved account's refresh token via a clean
  /// standalone request (does not rely on or overwrite active interceptor state).
  ///
  /// Returns `{accessToken, refreshToken}` on HTTP 200, or `null` when the
  /// server explicitly rejects the token (401/403). Rethrows on transient
  /// network/offline errors so callers can distinguish expired vs. offline.
  Future<Map<String, String>?> refreshSessionTokens(String refreshToken) async {
    final trimmed = refreshToken.trim();
    if (trimmed.isEmpty) return null;
    final refreshDio = Dio(BaseOptions(
      baseUrl: dioClient.dio.options.baseUrl,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 15),
      sendTimeout: const Duration(seconds: 15),
      contentType: 'application/json',
    ));
    try {
      final response = await refreshDio.post('/auth/refresh', data: {
        'refreshToken': trimmed,
      });
      if (response.statusCode == 200 && response.data is Map) {
        final payload = Map<String, dynamic>.from(response.data as Map);
        final tokenMap = payload['data'] is Map
            ? Map<String, dynamic>.from(payload['data'] as Map)
            : payload;
        final newAccess = tokenMap['accessToken']?.toString().trim() ?? '';
        final newRefresh = tokenMap['refreshToken']?.toString().trim() ?? '';
        if (newAccess.isNotEmpty) {
          return <String, String>{
            'accessToken': newAccess,
            'refreshToken': newRefresh.isNotEmpty ? newRefresh : trimmed,
          };
        }
      }
      return null;
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 401 || status == 403 || status == 400) {
        return null;
      }
      rethrow;
    }
  }
}

class AthleteRepository extends BaseRepository {
  AthleteRepository({required super.dioClient, required super.hiveStorage});

  Future<Map<String, dynamic>> getProfile(String athleteId, {CancelToken? cancelToken}) async {
    final isSelf = athleteId.isEmpty || athleteId == 'self' || athleteId == 'me';
    final endpoint = isSelf ? '/athletes/me' : '/athletes/$athleteId';
    final key = isSelf ? 'athlete_profile_self' : 'athlete_profile_$athleteId';

    return executeRequest(
      cacheKey: key,
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(endpoint, cancelToken: token),
      parse: (data) {
        final payload = (data is Map && data['data'] is Map) ? data['data'] : data;
        return Map<String, dynamic>.from(payload as Map);
      },
    );
  }

  Future<Map<String, dynamic>> updateProfile(
    String athleteId,
    Map<String, dynamic> data, {
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'athlete_profile_$athleteId',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.patch(
        '/athletes/$athleteId',
        data: data,
        cancelToken: token,
      ),
      parse: (res) {
        final payload = (res is Map && res['data'] is Map) ? res['data'] : res;
        return Map<String, dynamic>.from(payload as Map);
      },
    );
  }

  /// Uploads a sanitized JPEG/PNG athlete avatar directly to `POST /athletes/upload`
  /// (`fileType: 'AVATAR'`, max 2MB) and returns the server storage descriptor (`fileKey`).
  Future<Map<String, dynamic>> uploadAvatarDirect({
    required String fileName,
    required String mimeType,
    required String base64Data,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'athlete_avatar_upload',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/athletes/upload',
        data: <String, dynamic>{
          'fileType': 'AVATAR',
          'fileName': fileName,
          'mimeType': mimeType,
          'base64Data': base64Data,
        },
        cancelToken: token,
      ),
      parse: (res) {
        final payload = (res is Map && res['data'] is Map) ? res['data'] : res;
        return Map<String, dynamic>.from(payload as Map);
      },
    );
  }

  /// Persists the 6 canonical physical-biometrics measurements (in cm) with
  /// idempotency protection, optimistic version conflict detection, and reliable
  /// offline queueing via the shared HiveStorage outbox.
  Future<Map<String, dynamic>> updateBiometricsDetails(
    Map<String, dynamic> data, {
    int? expectedVersion,
    String? clientUpdatedAt,
    String? idempotencyKey,
    CancelToken? cancelToken,
  }) async {
    final resolvedIdemKey = (idempotencyKey != null && idempotencyKey.trim().isNotEmpty)
        ? idempotencyKey.trim()
        : 'biometrics_self_${DateTime.now().millisecondsSinceEpoch}';

    final payload = <String, dynamic>{
      ...data,
      if (expectedVersion != null) 'expectedVersion': expectedVersion,
      if (clientUpdatedAt != null && clientUpdatedAt.trim().isNotEmpty)
        'clientUpdatedAt': clientUpdatedAt.trim(),
      'idempotencyKey': resolvedIdemKey,
    };

    try {
      final result = await executeRequest(
        cacheKey: 'athlete_biometrics_self',
        cancelToken: cancelToken,
        isMutation: true,
        request: (token) => dioClient.dio.post(
          '/athletes/biometrics',
          data: payload,
          options: Options(headers: {'X-Idempotency-Key': resolvedIdemKey}),
          cancelToken: token,
        ),
        parse: (res) {
          final unwrapped = (res is Map && res['data'] is Map) ? res['data'] : res;
          return Map<String, dynamic>.from(unwrapped as Map);
        },
      );
      await hiveStorage.markIdempotencyKeyCompleted(resolvedIdemKey);
      return <String, dynamic>{
        ...result,
        'queuedOffline': false,
      };
    } on OfflineException {
      // Scope offline biometrics edits strictly to the signed-in athlete so they
      // can never be replayed or coalesced across different accounts.
      String? ownerId;
      try {
        final cachedUser = hiveStorage.getCachedData('auth_session_user');
        if (cachedUser is Map) {
          final uid = (cachedUser['id'] ?? cachedUser['userId'])?.toString().trim();
          if (uid != null && uid.isNotEmpty) ownerId = uid;
        }
      } catch (_) {}
      final existingQueued = hiveStorage
          .getQueueItemsByActionType('UPDATE_BIOMETRICS')
          .where((item) =>
              ownerId != null && item['ownerId']?.toString().trim() == ownerId)
          .toList();
      final existingFirst = existingQueued.isNotEmpty ? existingQueued.first : null;
      final existingKey = existingFirst?['idempotencyKey']?.toString();
      final preservedVersion =
          (existingFirst?['payload'] is Map ? (existingFirst!['payload'] as Map)['expectedVersion'] : null) ??
              expectedVersion;

      final queued = await hiveStorage.enqueueAction(
        actionType: 'UPDATE_BIOMETRICS',
        endpoint: '/athletes/biometrics',
        method: 'POST',
        idempotencyKey: existingKey ?? resolvedIdemKey,
        ownerId: ownerId,
        payload: <String, dynamic>{
          ...data,
          if (preservedVersion != null) 'expectedVersion': preservedVersion,
          if (clientUpdatedAt != null && clientUpdatedAt.trim().isNotEmpty)
            'clientUpdatedAt': clientUpdatedAt.trim(),
        },
      );
      return <String, dynamic>{
        ...data,
        'queuedOffline': true,
        'queueItemId': queued['id'],
        'idempotencyKey': queued['idempotencyKey'],
      };
    } on ApiException catch (e) {
      if (e.status == 409) {
        final raw = e.rawData ?? const <String, dynamic>{};
        final details = raw['details'] is Map
            ? Map<String, dynamic>.from(raw['details'] as Map)
            : const <String, dynamic>{};
        final serverBio = details['serverBiometrics'] is Map
            ? Map<String, dynamic>.from(details['serverBiometrics'] as Map)
            : <String, dynamic>{};
        final serverVer = (details['serverVersion'] as num?)?.toInt() ??
            (serverBio['version'] as num?)?.toInt() ??
            1;
        throw BiometricsConflictException(
          message: e.detail,
          serverBiometrics: serverBio,
          serverVersion: serverVer,
        );
      }
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> getBiometricsHistory(
    String athleteId, {
    CancelToken? cancelToken,
  }) async {
    final isSelf = athleteId.isEmpty || athleteId == 'self' || athleteId == 'me';
    final endpoint =
        isSelf ? '/athletes/me/biometrics/history' : '/athletes/$athleteId/biometrics/history';
    final key = isSelf ? 'athlete_biometrics_history_self' : 'athlete_biometrics_history_$athleteId';

    return executeRequest(
      cacheKey: key,
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(endpoint, cancelToken: token),
      parse: (res) {
        final payload = (res is Map && res['data'] is List) ? res['data'] : res;
        if (payload is List) {
          return payload
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
        return const <Map<String, dynamic>>[];
      },
    );
  }

  /// Authorized ArmSphere official verification of anthropometric measurements.
  Future<Map<String, dynamic>> verifyBiometricsByOfficial(
    String athleteId,
    Map<String, dynamic> data, {
    String? eventId,
    CancelToken? cancelToken,
  }) async {
    final body = <String, dynamic>{
      ...data,
      if (eventId != null && eventId.trim().isNotEmpty) 'eventId': eventId.trim(),
    };
    return executeRequest(
      cacheKey: 'athlete_biometrics_verify_$athleteId',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/athletes/$athleteId/biometrics/verify',
        data: body,
        cancelToken: token,
      ),
      parse: (res) {
        final payload = (res is Map && res['data'] is Map) ? res['data'] : res;
        return Map<String, dynamic>.from(payload as Map);
      },
    );
  }

  Future<Map<String, dynamic>> submitOnboarding(Map<String, dynamic> data, {CancelToken? cancelToken}) async {
    final weight = (data['weightKg'] as num?)?.toDouble() ?? 75.0;
    final arm = (data['armDominance']?.toString() ?? 'RIGHT').toUpperCase();
    final handedness = arm == 'AMBIDEXTROUS' ? 'AMBIDEXTROUS' : (arm == 'LEFT' ? 'LEFT' : 'RIGHT');
    final dominantArm = (arm == 'LEFT') ? 'LEFT' : 'RIGHT';

    DateTime parsedDob;
    if (data['dateOfBirth'] is DateTime) {
      parsedDob = data['dateOfBirth'] as DateTime;
    } else if (data['dateOfBirth'] is String && (data['dateOfBirth'] as String).isNotEmpty) {
      parsedDob = DateTime.tryParse(data['dateOfBirth'] as String) ?? DateTime(2000, 1, 1);
    } else {
      parsedDob = DateTime(2000, 1, 1);
    }
    final dateOfBirthIso = parsedDob.toUtc().toIso8601String();

    final mappedPayload = <String, dynamic>{
      'displayName': data['displayName'] ?? 'Athlete',
      'biography': 'Professional Athlete',
      'province': data['province'] ?? 'Punjab',
      'city': data['city'] ?? 'Lahore',
      'handedness': handedness,
      'dominantArm': dominantArm,
      'dateOfBirth': dateOfBirthIso,
      'gender': (data['gender']?.toString() ?? 'MALE').toUpperCase(),
      'weightClass': 'OPEN',
      'height': (data['heightCm'] as num?)?.toDouble() ?? 175.0,
      'weight': weight,
      'reach': (data['reachCm'] as num?)?.toDouble() ?? 175.0,
      if (data['latitude'] is num) 'latitude': (data['latitude'] as num).toDouble(),
      if (data['longitude'] is num) 'longitude': (data['longitude'] as num).toDouble(),
      if (data['locationVisibility'] != null &&
          data['locationVisibility'].toString().trim().isNotEmpty)
        'locationVisibility': data['locationVisibility'].toString().trim().toUpperCase(),
    };

    return executeRequest(
      cacheKey: 'athlete_profile_self',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.post('/athletes', data: mappedPayload, cancelToken: token),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload);
      },
    );
  }

  Future<List<Map<String, dynamic>>> searchAthletes(
    String query, {
    String? province,
    String? weightClass,
    String? verificationStatus,
    int? limit,
    int? offset,
    CancelToken? cancelToken,
  }) async {
    final trimmedQuery = query.trim();
    final trimmedProvince = province?.trim();
    final trimmedWeight = weightClass?.trim();
    final trimmedVerification = verificationStatus?.trim().toUpperCase();
    final queryParams = <String, dynamic>{
      if (trimmedQuery.isNotEmpty) 'displayName': trimmedQuery,
      if (trimmedProvince != null && trimmedProvince.isNotEmpty)
        'province': trimmedProvince,
      if (trimmedWeight != null &&
          trimmedWeight.isNotEmpty &&
          trimmedWeight.toUpperCase() != 'ALL')
        'weightClass': trimmedWeight,
      if (trimmedVerification != null && trimmedVerification.isNotEmpty)
        'verificationStatus': trimmedVerification,
      if (limit != null) 'limit': limit,
      if (offset != null) 'offset': offset,
    };

    return executeRequest(
      cacheKey:
          'athlete_search_${trimmedQuery}_${trimmedProvince ?? 'all'}_${trimmedWeight ?? 'all'}_${trimmedVerification ?? 'all'}_${limit ?? 50}_${offset ?? 0}',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/athletes/search',
        queryParameters: queryParams,
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }

  Future<List<Map<String, dynamic>>> getClubs({CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'athlete_clubs',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get('/athletes/clubs', cancelToken: token),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }

  Future<Map<String, dynamic>> createClub({
    required String name,
    required String city,
    required String province,
    double? latitude,
    double? longitude,
    CancelToken? cancelToken,
  }) async {
    final body = <String, dynamic>{
      'name': name,
      'city': city,
      'province': province,
      if (latitude != null) 'latitude': latitude,
      if (longitude != null) 'longitude': longitude,
    };
    try {
      return await executeRequest(
        cacheKey: 'create_club_${DateTime.now().millisecondsSinceEpoch}',
        cancelToken: cancelToken,
        isMutation: true,
        request: (token) => dioClient.dio.post(
          '/athletes/clubs',
          data: body,
          cancelToken: token,
        ),
        parse: (data) {
          final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
          return Map<String, dynamic>.from(payload as Map);
        },
      );
    } on OfflineException {
      final queued = await hiveStorage.enqueueAction(
        actionType: 'CREATE_CLUB',
        endpoint: '/athletes/clubs',
        method: 'POST',
        payload: body,
      );
      return <String, dynamic>{
        'id': queued['id'],
        ...body,
        'queuedOffline': true,
      };
    }
  }

  // Removed legacy unused `updateBiometrics(athleteId, weight)` method that
  // previously sent an unsupported `weight` field to `/athletes/biometrics`.
  // Physical measurements use `updateBiometricsDetails(...)`, self-reported body
  // weight uses `updateProfile(...)`, and official event weigh-ins use
  // `TournamentRepository.recordWeighIn(...)`.

  Future<Map<String, dynamic>> updateVisibility(
    String profileVisibility,
    bool isSearchable, {
    String? locationVisibility,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'athlete_profile_self',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.patch('/athletes/me/visibility', data: {
        'profileVisibility': profileVisibility,
        'isSearchable': isSearchable,
        if (locationVisibility != null && locationVisibility.trim().isNotEmpty)
          'locationVisibility': locationVisibility.trim().toUpperCase(),
      }, cancelToken: token),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload);
      },
    );
  }

  Future<Map<String, dynamic>> compareAthletes({
    required String athlete1Id,
    required String athlete2Id,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'athlete_compare_${athlete1Id}_$athlete2Id',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get('/athletes/compare', queryParameters: {
        'id1': athlete1Id,
        'id2': athlete2Id,
      }, cancelToken: token),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload);
      },
    );
  }

  Future<List<Map<String, dynamic>>> getTrainingLog(String athleteId, {String? exerciseType, CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'training_log_${athleteId}_${exerciseType ?? ''}',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/athletes/$athleteId/training-log',
        queryParameters: {
          if (exerciseType != null) 'exerciseType': exerciseType,
        },
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }

  Future<List<Map<String, dynamic>>> getTrainingLogPRs(String athleteId, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'training_log_prs_$athleteId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/athletes/$athleteId/training-log/prs',
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }
}

class MatchRepository extends BaseRepository {
  MatchRepository({required super.dioClient, required super.hiveStorage});

  Future<List<Map<String, dynamic>>> getMatchHistory(String athleteId, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'match_history_$athleteId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get('/athletes/$athleteId/matches', cancelToken: token),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }

  Future<List<Map<String, dynamic>>> getRecentMatches({int? limit, int? offset, CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'recent_matches_v2_${limit ?? 20}_${offset ?? 0}',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/matches/recent',
        queryParameters: {
          if (limit != null) 'limit': limit,
          if (offset != null) 'offset': offset,
        },
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }

  Future<Map<String, dynamic>> getMatchById(
    String matchId, {
    CancelToken? cancelToken,
    bool forceRefresh = false,
  }) async {
    if (forceRefresh) {
      await hiveStorage.evictCache('match_detail_$matchId');
    }
    return executeRequest(
      cacheKey: 'match_detail_$matchId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get('/matches/$matchId', cancelToken: token),
      parse: (data) {
        final payload = (data is Map && data['data'] is Map) ? data['data'] : data;
        if (payload is Map) {
          return Map<String, dynamic>.from(payload);
        }
        return <String, dynamic>{};
      },
    );
  }

  Future<Map<String, dynamic>> verifyMatch(
    String matchId, {
    CancelToken? cancelToken,
  }) async {
    final response = await dioClient.dio.post('/matches/$matchId/verify', cancelToken: cancelToken);
    await hiveStorage.evictCache('match_detail_$matchId');
    await hiveStorage.evictCache('admin_matches_list');
    await hiveStorage.evictCache('athlete_profile_self');
    await hiveStorage.evictCache('notifications_list');
    await hiveStorage.evictByPrefix('recent_matches_');
    await hiveStorage.evictByPrefix('match_history_');
    await hiveStorage.evictByPrefix('athlete_profile_');
    await hiveStorage.evictByPrefix('leaderboards_');
    await hiveStorage.evictByPrefix('athlete_compare_');
    final data = response.data;
    return Map<String, dynamic>.from(
      data is Map && data['data'] is Map ? data['data'] as Map : (data is Map ? data : <String, dynamic>{}),
    );
  }

  Future<Map<String, dynamic>> getPeerEligibility({
    required String opponentId,
    String arm = 'RIGHT',
    CancelToken? cancelToken,
  }) async {
    final response = await dioClient.dio.get(
      '/matches/peer/eligibility',
      queryParameters: {
        'opponentId': opponentId,
        'arm': arm.toUpperCase(),
      },
      cancelToken: cancelToken,
    );
    final data = response.data;
    return Map<String, dynamic>.from(
      data is Map && data['data'] is Map
          ? data['data'] as Map
          : (data is Map ? data : <String, dynamic>{}),
    );
  }

  Future<List<Map<String, dynamic>>> getPendingPeerMatches({
    CancelToken? cancelToken,
  }) async {
    final response = await dioClient.dio.get(
      '/matches/peer/pending',
      cancelToken: cancelToken,
    );
    final data = response.data;
    final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
    if (payload is List) {
      return payload
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return <Map<String, dynamic>>[];
  }

  Future<void> _evictPeerCaches({String? matchId}) async {
    if (matchId != null && matchId.isNotEmpty) {
      await hiveStorage.evictCache('match_detail_$matchId');
    }
    await hiveStorage.evictCache('athlete_profile_self');
    await hiveStorage.evictCache('notifications_list');
    await hiveStorage.evictByPrefix('recent_matches_');
    await hiveStorage.evictByPrefix('match_history_');
    await hiveStorage.evictByPrefix('athlete_profile_');
    await hiveStorage.evictByPrefix('leaderboards_');
  }

  Future<Map<String, dynamic>> proposePeerMatch({
    required String opponentId,
    required String arm,
    required String scoreLine,
    String? winnerId,
    String? winnerSide,
    String scorePerspective = 'CORNER_ORDERED',
    int? formatRounds,
    String? note,
    String? idempotencyKey,
    CancelToken? cancelToken,
  }) async {
    final response = await dioClient.dio.post(
      '/matches/peer',
      data: {
        'opponentId': opponentId,
        'arm': arm.toUpperCase(),
        'scoreLine': scoreLine,
        'scorePerspective': scorePerspective,
        if (winnerId != null && winnerId.isNotEmpty) 'winnerId': winnerId,
        if (winnerSide != null && winnerSide.isNotEmpty) 'winnerSide': winnerSide,
        if (formatRounds != null) 'formatRounds': formatRounds,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
        if (idempotencyKey != null && idempotencyKey.trim().isNotEmpty)
          'idempotencyKey': idempotencyKey.trim(),
      },
      options: idempotencyKey != null && idempotencyKey.trim().isNotEmpty
          ? Options(headers: {'X-Idempotency-Key': idempotencyKey.trim()})
          : null,
      cancelToken: cancelToken,
    );
    await _evictPeerCaches();
    final data = response.data;
    return Map<String, dynamic>.from(
      data is Map && data['data'] is Map
          ? data['data'] as Map
          : (data is Map ? data : <String, dynamic>{}),
    );
  }

  Future<Map<String, dynamic>> confirmPeerMatch(
    String matchId, {
    CancelToken? cancelToken,
  }) async {
    final response = await dioClient.dio.post(
      '/matches/peer/$matchId/confirm',
      cancelToken: cancelToken,
    );
    await _evictPeerCaches(matchId: matchId);
    final data = response.data;
    return Map<String, dynamic>.from(
      data is Map && data['data'] is Map
          ? data['data'] as Map
          : (data is Map ? data : <String, dynamic>{}),
    );
  }

  Future<Map<String, dynamic>> counterPeerMatch(
    String matchId, {
    required String scoreLine,
    String? arm,
    String? winnerId,
    String? winnerSide,
    String scorePerspective = 'CORNER_ORDERED',
    int? formatRounds,
    String? note,
    CancelToken? cancelToken,
  }) async {
    final response = await dioClient.dio.post(
      '/matches/peer/$matchId/counter',
      data: {
        'scoreLine': scoreLine,
        'scorePerspective': scorePerspective,
        if (arm != null && arm.isNotEmpty) 'arm': arm.toUpperCase(),
        if (winnerId != null && winnerId.isNotEmpty) 'winnerId': winnerId,
        if (winnerSide != null && winnerSide.isNotEmpty) 'winnerSide': winnerSide,
        if (formatRounds != null) 'formatRounds': formatRounds,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      },
      cancelToken: cancelToken,
    );
    await _evictPeerCaches(matchId: matchId);
    final data = response.data;
    return Map<String, dynamic>.from(
      data is Map && data['data'] is Map
          ? data['data'] as Map
          : (data is Map ? data : <String, dynamic>{}),
    );
  }

  Future<Map<String, dynamic>> declinePeerMatch(
    String matchId, {
    CancelToken? cancelToken,
  }) async {
    final response = await dioClient.dio.post(
      '/matches/peer/$matchId/decline',
      cancelToken: cancelToken,
    );
    await _evictPeerCaches(matchId: matchId);
    final data = response.data;
    return Map<String, dynamic>.from(
      data is Map && data['data'] is Map
          ? data['data'] as Map
          : (data is Map ? data : <String, dynamic>{}),
    );
  }

  Future<Map<String, dynamic>> disputeMatch(
    String matchId,
    String reason, {
    CancelToken? cancelToken,
  }) async {
    final response = await dioClient.dio.post(
      '/matches/$matchId/dispute',
      data: {'reason': reason},
      cancelToken: cancelToken,
    );
    await hiveStorage.evictCache('match_detail_$matchId');
    await hiveStorage.evictCache('admin_matches_list');
    await hiveStorage.evictByPrefix('recent_matches_');
    await hiveStorage.evictByPrefix('match_history_');
    final data = response.data;
    return Map<String, dynamic>.from(
      data is Map && data['data'] is Map ? data['data'] as Map : (data is Map ? data : <String, dynamic>{}),
    );
  }

  Future<Map<String, dynamic>> submitMatchResult(
    Map<String, dynamic> payload, {
    CancelToken? cancelToken,
  }) async {
    final normalizedPayload = Map<String, dynamic>.from(payload);
    final idempotencyKey = (normalizedPayload['idempotencyKey']?.toString() ??
            'idem_match_${normalizedPayload['challengerId']}_${normalizedPayload['opponentId']}_${normalizedPayload['arm'] ?? 'RIGHT'}_${normalizedPayload['submissionMode'] ?? 'NORMAL'}_${DateTime.now().millisecondsSinceEpoch}')
        .trim();
    normalizedPayload['idempotencyKey'] = idempotencyKey;
    if (normalizedPayload['scorePerspective'] == null) {
      normalizedPayload['scorePerspective'] = 'CORNER_ORDERED';
    }

    // If offline, enqueue transaction to offline sync manager
    try {
      final response = await dioClient.dio.post(
        '/matches',
        data: normalizedPayload,
        options: Options(headers: {'X-Idempotency-Key': idempotencyKey}),
        cancelToken: cancelToken,
      );
      final rawMap = response.data is Map
          ? Map<String, dynamic>.from(response.data as Map)
          : <String, dynamic>{};
      final dataMap = rawMap['data'] is Map
          ? Map<String, dynamic>.from(rawMap['data'] as Map)
          : rawMap;
      final matchId = dataMap['id']?.toString();
      final matchStatus = (dataMap['status'] ?? rawMap['status'])?.toString().toUpperCase();
      if (matchId != null && matchId.isNotEmpty && matchStatus != 'VERIFIED') {
        try {
          await dioClient.dio.post('/matches/$matchId/verify', cancelToken: cancelToken);
        } catch (_) {
          // If caller role or jurisdiction defers verification, preserve the created match record cleanly.
        }
      }
      final challengerId = normalizedPayload['challengerId']?.toString();
      final opponentId = normalizedPayload['opponentId']?.toString();
      await hiveStorage.evictCache('athlete_profile_self');
      await hiveStorage.evictCache('admin_matches_list');
      await hiveStorage.evictCache('admin_audit_logs');
      await hiveStorage.evictCache('admin_disputes_list');
      await hiveStorage.evictCache('notifications_list');
      await hiveStorage.evictByPrefix('recent_matches_');
      await hiveStorage.evictByPrefix('leaderboards_');
      await hiveStorage.evictByPrefix('athlete_compare_');
      await hiveStorage.evictByPrefix('admin_audit_');
      if (matchId != null && matchId.isNotEmpty) {
        await hiveStorage.evictCache('match_detail_$matchId');
      }
      if (challengerId != null && challengerId.isNotEmpty) {
        await hiveStorage.evictCache('athlete_profile_$challengerId');
        await hiveStorage.evictCache('match_history_$challengerId');
      }
      if (opponentId != null && opponentId.isNotEmpty) {
        await hiveStorage.evictCache('athlete_profile_$opponentId');
        await hiveStorage.evictCache('match_history_$opponentId');
      }
      if (normalizedPayload['teamChallengeBoutId'] != null ||
          normalizedPayload['matchContext']?.toString().toUpperCase() == 'TEAM_CHALLENGE') {
        await hiveStorage.evictCache('my_teams_list');
        await hiveStorage.evictCache('referee_club_war_assignments');
        await hiveStorage.evictByPrefix('explore_teams_');
        await hiveStorage.evictByPrefix('team_detail_');
        await hiveStorage.evictByPrefix('team_challenges_');
        await hiveStorage.evictByPrefix('team_challenge_detail_');
      }
      return rawMap;
    } on DioException catch (e) {
      if (e.error is OfflineException || e.type == DioExceptionType.connectionError) {
        await hiveStorage.enqueueAction(
          actionType: 'MATCH_SUBMISSION',
          endpoint: '/matches',
          payload: normalizedPayload,
          method: 'POST',
          idempotencyKey: idempotencyKey,
        );
        throw OfflineException('Submission queued offline. Will sync automatically when back online.');
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> certifyMatchResult(
    String matchId,
    String refereeId,
    String winner,
    int score, {
    CancelToken? cancelToken,
  }) async {
    final result = await executeRequest(
      cacheKey: 'certify_match_$matchId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.post('/matches/$matchId/verify', cancelToken: token),
      parse: (data) => Map<String, dynamic>.from(data is Map && data['data'] is Map ? data['data'] : data),
    );
    await hiveStorage.evictCache('match_detail_$matchId');
    await hiveStorage.evictCache('admin_matches_list');
    await hiveStorage.evictByPrefix('recent_matches_');
    await hiveStorage.evictByPrefix('leaderboards_');
    await hiveStorage.evictByPrefix('athlete_compare_');
    return result;
  }
}

class TournamentRepository extends BaseRepository {
  TournamentRepository({required super.dioClient, required super.hiveStorage});

  static Map<String, dynamic> _unwrapMap(dynamic data) {
    final payload = (data is Map && data.containsKey('data') && data['data'] is Map)
        ? data['data']
        : data;
    if (payload is Map) {
      return Map<String, dynamic>.from(payload);
    }
    return <String, dynamic>{};
  }

  static List<Map<String, dynamic>> _unwrapList(dynamic data) {
    final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
    if (payload is List) {
      return payload.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    }
    return <Map<String, dynamic>>[];
  }

  Future<List<Map<String, dynamic>>> getTournaments({CancelToken? cancelToken}) async {
    final list = await executeRequest(
      cacheKey: 'tournaments_list',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get('/tournaments/events', cancelToken: token),
      parse: _unwrapList,
    );
    return list.where((t) {
      final id = (t['id'] ?? '').toString();
      if (TournamentOfflineStore.isTournamentDeleted(id)) return false;
      final status = (t['status'] ?? '').toString().toUpperCase();
      return status != 'CANCELLED' && status != 'DELETED';
    }).toList();
  }

  Future<Map<String, dynamic>> deleteEvent({
    required String eventId,
    CancelToken? cancelToken,
  }) async {
    await hiveStorage.evictCache('tournaments_list');
    await hiveStorage.evictCache('event_detail_$eventId');
    try {
      final cached = hiveStorage.getCachedData('tournaments_list');
      if (cached is List) {
        final filtered = cached
            .where((e) => e is Map && e['id']?.toString() != eventId)
            .toList();
        await hiveStorage.cacheData('tournaments_list', filtered);
      }
    } catch (_) {}

    try {
      final response = await dioClient.dio.delete(
        '/tournaments/events/$eventId',
        cancelToken: cancelToken,
      );
      return _unwrapMap(response.data);
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        try {
          final res2 = await dioClient.dio.delete(
            '/tournaments/$eventId',
            cancelToken: cancelToken,
          );
          return _unwrapMap(res2.data);
        } catch (_) {}
      }
      return {'id': eventId, 'status': 'DELETED_LOCAL'};
    } catch (_) {
      return {'id': eventId, 'status': 'DELETED_LOCAL'};
    }
  }

  Future<Map<String, dynamic>> getEventById({
    required String eventId,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'event_detail_$eventId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get('/tournaments/events/$eventId', cancelToken: token),
      parse: _unwrapMap,
    );
  }

  Future<Map<String, dynamic>> downloadDocument(
    String tournamentId,
    String documentId, {
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'tournament_document_${tournamentId}_$documentId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/tournaments/events/$tournamentId/documents/$documentId',
        cancelToken: token,
      ),
      parse: _unwrapMap,
    );
  }

  Future<Map<String, dynamic>> registerAthlete({
    required String eventId,
    required String athleteId,
    required String division,
    required String weightClass,
    required String arm,
    String? divisionId,
    String? notes,
    int? guestCount,
    String? paymentMethod,
    bool allowUpdate = true,
    CancelToken? cancelToken,
  }) async {
    final payload = <String, dynamic>{
      'eventId': eventId,
      'athleteId': athleteId,
      'division': division,
      'weightClass': weightClass,
      'arm': arm,
      if (divisionId != null && divisionId.trim().isNotEmpty)
        'divisionId': divisionId.trim(),
      'allowUpdate': allowUpdate,
      if (notes != null) 'notes': notes,
      if (guestCount != null) 'guestCount': guestCount.clamp(0, 3),
      if (paymentMethod != null && paymentMethod.trim().isNotEmpty)
        'paymentMethod': paymentMethod.trim(),
    };
    try {
      final result = await executeRequest(
        cacheKey: 'tournament_reg_$eventId',
        cancelToken: cancelToken,
        isMutation: true,
        request: (token) => dioClient.dio.post('/tournaments/registrations', data: payload, cancelToken: token),
        parse: _unwrapMap,
      );
      await hiveStorage.evictCache('tournaments_list');
      await hiveStorage.evictCache('event_detail_$eventId');
      return result;
    } on OfflineException catch (_) {
      await hiveStorage.evictCache('tournaments_list');
      await hiveStorage.evictCache('event_detail_$eventId');
      final queued = await hiveStorage.enqueueAction(
        actionType: 'SUBMIT_ATHLETE_APPLICATION',
        endpoint: '/tournaments/registrations',
        payload: payload,
        method: 'POST',
      );
      return <String, dynamic>{
        'id': 'local_reg_${DateTime.now().millisecondsSinceEpoch}',
        ...payload,
        'status': 'PENDING',
        'offlineQueued': true,
        'idempotencyKey': queued['idempotencyKey'],
        'statusMessage': 'Saved / Sent — Queued for automatic sync',
      };
    }
  }

  Future<Map<String, dynamic>> getBracket(String bracketId, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'bracket_detail_$bracketId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get('/tournaments/brackets/$bracketId', cancelToken: token),
      parse: _unwrapMap,
    );
  }

  Future<List<Map<String, dynamic>>> listBrackets({CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'brackets_list',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get('/tournaments/brackets', cancelToken: token),
      parse: _unwrapList,
    );
  }

  Future<Map<String, dynamic>> createEvent({
    required Map<String, dynamic> data,
    CancelToken? cancelToken,
  }) async {
    String? sessionUserId;
    try {
      final sessionUser = hiveStorage.getCachedData('auth_session_user');
      if (sessionUser is Map) {
        sessionUserId = (sessionUser['id'] ?? sessionUser['userId'])?.toString().trim();
      }
    } catch (_) {}

    final payload = Map<String, dynamic>.from(data);
    final rawOrganizerId = payload['organizerId']?.toString().trim();
    final uuidPattern = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    );
    if (rawOrganizerId != null && !uuidPattern.hasMatch(rawOrganizerId)) {
      payload.remove('organizerId');
    }

    try {
      final result = await executeRequest(
        cacheKey: 'event_create_${DateTime.now().millisecondsSinceEpoch}',
        cancelToken: cancelToken,
        isMutation: true,
        request: (token) => dioClient.dio.post('/tournaments/events', data: payload, cancelToken: token),
        parse: _unwrapMap,
      );
      await hiveStorage.evictCache('tournaments_list');
      final effectiveOrganizerId =
          (result['organizerId'] ?? rawOrganizerId ?? sessionUserId)?.toString().trim();
      if (effectiveOrganizerId != null &&
          effectiveOrganizerId.isNotEmpty &&
          result['organizerId'] == null) {
        return {...result, 'organizerId': effectiveOrganizerId};
      }
      return result;
    } on OfflineException catch (_) {
      final queued = await hiveStorage.enqueueAction(
        actionType: 'SAVE_TOURNAMENT_DRAFT',
        endpoint: '/tournaments/events',
        payload: payload,
        method: 'POST',
      );
      final effectiveOrganizerId = (rawOrganizerId ?? sessionUserId ?? 'local_operator').toString().trim();
      final optimistic = <String, dynamic>{
        'id': payload['id']?.toString() ?? 'local_evt_${DateTime.now().millisecondsSinceEpoch}',
        ...payload,
        'organizerId': effectiveOrganizerId,
        'status': payload['status']?.toString() ?? 'DRAFT',
        'offlineQueued': true,
        'idempotencyKey': queued['idempotencyKey'],
        'statusMessage': 'Saved / Done — Queued for automatic sync',
      };
      return optimistic;
    }
  }

  Future<Map<String, dynamic>> patchEvent({
    required String eventId,
    required Map<String, dynamic> data,
    CancelToken? cancelToken,
  }) async {
    try {
      final result = await executeRequest(
        cacheKey: 'event_patch_$eventId',
        cancelToken: cancelToken,
        isMutation: true,
        request: (token) => dioClient.dio.patch('/tournaments/events/$eventId', data: data, cancelToken: token),
        parse: _unwrapMap,
      );
      await hiveStorage.evictCache('tournaments_list');
      await hiveStorage.evictCache('event_detail_$eventId');
      return result;
    } on OfflineException catch (_) {
      final queued = await hiveStorage.enqueueAction(
        actionType: 'UPDATE_RELEASED_TOURNAMENT',
        endpoint: '/tournaments/events/$eventId',
        payload: data,
        method: 'PATCH',
      );
      return <String, dynamic>{
        'id': eventId,
        ...data,
        'offlineQueued': true,
        'idempotencyKey': queued['idempotencyKey'],
        'statusMessage': 'Saved / Done — Queued for automatic sync',
      };
    }
  }

  Future<Map<String, dynamic>> publishEvent({
    required String eventId,
    CancelToken? cancelToken,
  }) async {
    try {
      final result = await executeRequest(
        cacheKey: 'event_publish_$eventId',
        cancelToken: cancelToken,
        isMutation: true,
        request: (token) => dioClient.dio.post('/tournaments/events/$eventId/publish', cancelToken: token),
        parse: _unwrapMap,
      );
      await hiveStorage.evictCache('tournaments_list');
      await hiveStorage.evictCache('event_detail_$eventId');
      return result;
    } on OfflineException catch (_) {
      final queued = await hiveStorage.enqueueAction(
        actionType: 'RELEASE_TOURNAMENT',
        endpoint: '/tournaments/events/$eventId/publish',
        payload: {'eventId': eventId, 'status': 'PUBLISHED'},
        method: 'POST',
      );
      return <String, dynamic>{
        'id': eventId,
        'status': 'PUBLISHED',
        'isReleased': true,
        'offlineQueued': true,
        'idempotencyKey': queued['idempotencyKey'],
        'statusMessage': 'Released & Scheduled — Queued for automatic sync',
      };
    }
  }

  Future<Map<String, dynamic>> cancelEvent({
    required String eventId,
    String? reason,
    CancelToken? cancelToken,
  }) async {
    final result = await executeRequest(
      cacheKey: 'event_cancel_$eventId',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/tournaments/events/$eventId/cancel',
        data: {if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim()},
        cancelToken: token,
      ),
      parse: _unwrapMap,
    );
    await hiveStorage.evictCache('tournaments_list');
    await hiveStorage.evictCache('event_detail_$eventId');
    return result;
  }

  Future<Map<String, dynamic>> completeEvent({
    required String eventId,
    CancelToken? cancelToken,
  }) async {
    final result = await executeRequest(
      cacheKey: 'event_complete_$eventId',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post('/tournaments/events/$eventId/complete', cancelToken: token),
      parse: _unwrapMap,
    );
    await hiveStorage.evictCache('tournaments_list');
    await hiveStorage.evictCache('event_detail_$eventId');
    return result;
  }

  Future<Map<String, dynamic>> confirmManualPayment({
    required String registrationId,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'confirm_manual_payment_$registrationId',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post('/tournaments/registrations/$registrationId/confirm-manual-payment', cancelToken: token),
      parse: _unwrapMap,
    );
  }

  // ===========================================================================
  // MANUAL PKR TOURNAMENT PAYMENTS (v1)
  // ===========================================================================

  Future<Map<String, dynamic>> getEventPaymentConfig({
    required String eventId,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'event_pkr_payment_config_$eventId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/tournaments/events/$eventId/payment-config',
        cancelToken: token,
      ),
      parse: _unwrapMap,
    );
  }

  Future<Map<String, dynamic>> updateEventPaymentConfig({
    required String eventId,
    required Map<String, dynamic> data,
    CancelToken? cancelToken,
  }) async {
    final result = await executeRequest(
      cacheKey: 'update_event_pkr_payment_config_$eventId',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.put(
        '/tournaments/events/$eventId/payment-config',
        data: data,
        cancelToken: token,
      ),
      parse: _unwrapMap,
    );
    await hiveStorage.evictCache('event_pkr_payment_config_$eventId');
    await hiveStorage.evictCache('event_pkr_payment_options_$eventId');
    await hiveStorage.evictCache('event_detail_$eventId');
    return result;
  }

  Future<Map<String, dynamic>> updateOrganizationPaymentConfig({
    required String orgId,
    required Map<String, dynamic> data,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'update_org_pkr_payment_config_$orgId',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.put(
        '/tournaments/organizations/$orgId/payment-config',
        data: data,
        cancelToken: token,
      ),
      parse: _unwrapMap,
    );
  }

  Future<Map<String, dynamic>> getAthletePaymentOptions({
    required String eventId,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'event_pkr_payment_options_$eventId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/tournaments/events/$eventId/payment-options',
        cancelToken: token,
      ),
      parse: _unwrapMap,
    );
  }

  Future<Map<String, dynamic>> submitManualPkrPayment({
    required String eventId,
    required String registrationId,
    required String paymentMethod,
    String? transactionReference,
    String? receiptImageBase64,
    String? receiptMimeType,
    String? receiptFileName,
    String? athleteNote,
    CancelToken? cancelToken,
  }) async {
    final payload = <String, dynamic>{
      'registrationId': registrationId,
      'paymentMethod': paymentMethod,
      if (transactionReference != null && transactionReference.trim().isNotEmpty)
        'transactionReference': transactionReference.trim(),
      if (receiptImageBase64 != null && receiptImageBase64.trim().isNotEmpty)
        'receiptImageBase64': receiptImageBase64.trim(),
      if (receiptMimeType != null && receiptMimeType.trim().isNotEmpty)
        'receiptMimeType': receiptMimeType.trim(),
      if (receiptFileName != null && receiptFileName.trim().isNotEmpty)
        'receiptFileName': receiptFileName.trim(),
      if (athleteNote != null && athleteNote.trim().isNotEmpty)
        'athleteNote': athleteNote.trim(),
    };
    final result = await executeRequest(
      cacheKey: 'submit_pkr_payment_${eventId}_$registrationId',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/tournaments/events/$eventId/payments/submit',
        data: payload,
        cancelToken: token,
      ),
      parse: _unwrapMap,
    );
    await hiveStorage.evictCache('event_pkr_payment_options_$eventId');
    await hiveStorage.evictCache('event_regs_$eventId');
    await hiveStorage.evictCache('event_detail_$eventId');
    return result;
  }

  Future<Map<String, dynamic>> listEventPkrPayments({
    required String eventId,
    String? status,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'event_pkr_payments_${eventId}_${status ?? "ALL"}',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/tournaments/events/$eventId/payments',
        queryParameters: {
          if (status != null && status.trim().isNotEmpty) 'status': status.trim(),
        },
        cancelToken: token,
      ),
      parse: _unwrapMap,
    );
  }

  Future<Map<String, dynamic>> getPkrReceiptPreviewUrl({
    required String submissionId,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'pkr_receipt_url_$submissionId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/tournaments/payments/$submissionId/receipt-url',
        cancelToken: token,
      ),
      parse: _unwrapMap,
    );
  }

  Future<Map<String, dynamic>> reviewPkrPaymentSubmission({
    required String submissionId,
    required String decision,
    String? rejectionReason,
    int? expectedVersion,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'review_pkr_payment_$submissionId',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/tournaments/payments/$submissionId/review',
        data: {
          'decision': decision,
          if (rejectionReason != null && rejectionReason.trim().isNotEmpty)
            'rejectionReason': rejectionReason.trim(),
          if (expectedVersion != null) 'expectedVersion': expectedVersion,
        },
        cancelToken: token,
      ),
      parse: _unwrapMap,
    );
  }

  Future<Map<String, dynamic>> confirmCashAtVenuePayment({
    required String submissionId,
    int? expectedVersion,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'confirm_cash_pkr_payment_$submissionId',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/tournaments/payments/$submissionId/confirm-cash',
        data: {
          if (expectedVersion != null) 'expectedVersion': expectedVersion,
        },
        cancelToken: token,
      ),
      parse: _unwrapMap,
    );
  }

  Future<List<Map<String, dynamic>>> getEventRegistrations({
    required String eventId,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'event_regs_$eventId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get('/tournaments/events/$eventId/registrations', cancelToken: token),
      parse: _unwrapList,
    );
  }

  Future<Map<String, dynamic>> getEventStats({
    required String eventId,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'event_stats_$eventId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get('/tournaments/events/$eventId/stats', cancelToken: token),
      parse: _unwrapMap,
    );
  }

  Future<Map<String, dynamic>> getAwards({
    required String eventId,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'event_awards_$eventId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get('/tournaments/events/$eventId/awards', cancelToken: token),
      parse: _unwrapMap,
    );
  }

  Future<Map<String, dynamic>> approveRegistration({
    required String registrationId,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'approve_reg_$registrationId',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post('/tournaments/registrations/$registrationId/approve', cancelToken: token),
      parse: _unwrapMap,
    );
  }

  Future<Map<String, dynamic>> recordWeighIn({
    required String registrationId,
    required double weightKg,
    CancelToken? cancelToken,
  }) async {
    final payload = <String, dynamic>{
      'registrationId': registrationId,
      'weight': weightKg,
    };
    try {
      return await executeRequest(
        cacheKey: 'weighin_$registrationId',
        cancelToken: cancelToken,
        isMutation: true,
        request: (token) => dioClient.dio.post('/tournaments/weighins', data: payload, cancelToken: token),
        parse: _unwrapMap,
      );
    } on OfflineException catch (_) {
      final queued = await hiveStorage.enqueueAction(
        actionType: 'VERIFY_WEIGH_IN',
        endpoint: '/tournaments/weighins',
        payload: payload,
        method: 'POST',
      );
      return <String, dynamic>{
        'id': registrationId,
        'registrationId': registrationId,
        'weight': weightKg,
        'status': 'WEIGHED',
        'offlineQueued': true,
        'idempotencyKey': queued['idempotencyKey'],
        'statusMessage': 'Saved / Done — Weigh-in saved locally & queued for auto-sync',
      };
    }
  }

  Future<Map<String, dynamic>> certifyWeighIn({
    required String registrationId,
    CancelToken? cancelToken,
  }) async {
    final payload = <String, dynamic>{
      'registrationId': registrationId,
      'status': 'PASSED',
    };
    try {
      return await executeRequest(
        cacheKey: 'certify_weighin_$registrationId',
        cancelToken: cancelToken,
        isMutation: true,
        request: (token) => dioClient.dio.post('/tournaments/registrations/$registrationId/certify', cancelToken: token),
        parse: _unwrapMap,
      );
    } on OfflineException catch (_) {
      final queued = await hiveStorage.enqueueAction(
        actionType: 'CERTIFY_WEIGH_IN',
        endpoint: '/tournaments/registrations/$registrationId/certify',
        payload: payload,
        method: 'POST',
      );
      return <String, dynamic>{
        'id': registrationId,
        'registrationId': registrationId,
        'status': 'PASSED',
        'offlineQueued': true,
        'idempotencyKey': queued['idempotencyKey'],
        'statusMessage': 'Saved / Done — Weigh-in certified locally & queued for auto-sync',
      };
    }
  }

  Future<Map<String, dynamic>> reassignRegistration({
    required String registrationId,
    required String newDivision,
    required String newWeightClass,
    String? newArm,
    String? assignedOpponentId,
    String? assignedOpponentName,
    CancelToken? cancelToken,
  }) async {
    final payload = <String, dynamic>{
      'registrationId': registrationId,
      'newDivision': newDivision,
      'newWeightClass': newWeightClass,
      if (newArm != null) 'newArm': newArm,
      if (assignedOpponentId != null) 'assignedOpponentId': assignedOpponentId,
      if (assignedOpponentName != null) 'assignedOpponentName': assignedOpponentName,
    };
    try {
      return await executeRequest(
        cacheKey: 'reassign_$registrationId',
        cancelToken: cancelToken,
        isMutation: true,
        request: (token) => dioClient.dio.post('/tournaments/registrations/reassign', data: payload, cancelToken: token),
        parse: _unwrapMap,
      );
    } on OfflineException catch (_) {
      final queued = await hiveStorage.enqueueAction(
        actionType: 'RESOLVE_UNMATCH_ATHLETE',
        endpoint: '/tournaments/registrations/reassign',
        payload: payload,
        method: 'POST',
      );
      return <String, dynamic>{
        'id': registrationId,
        ...payload,
        'status': 'VERIFIED',
        'offlineQueued': true,
        'idempotencyKey': queued['idempotencyKey'],
        'statusMessage': 'Saved / Done — Category move & opponent assignment queued for auto-sync',
      };
    }
  }

  Future<Map<String, dynamic>> createBracket({
    required String eventId,
    required String name,
    required String format,
    required String division,
    required String weightClass,
    required String arm,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'create_bracket_$eventId',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post('/tournaments/brackets', data: {
        'eventId': eventId,
        'name': name,
        'format': format,
        'division': division,
        'weightClass': weightClass,
        'arm': arm,
      }, cancelToken: token),
      parse: _unwrapMap,
    );
  }

  /// Returns the generated seed rows: [{bracketId, athleteId, seedPosition, isManualOverride}]
  Future<List<Map<String, dynamic>>> generateSeeds({
    required String bracketId,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'generate_seeds_$bracketId',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post('/tournaments/brackets/$bracketId/seeds', cancelToken: token),
      parse: _unwrapList,
    );
  }

  Future<Map<String, dynamic>> lockSeeds({
    required String bracketId,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'lock_seeds_$bracketId',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post('/tournaments/brackets/$bracketId/seeds/lock', cancelToken: token),
      parse: _unwrapMap,
    );
  }

  Future<Map<String, dynamic>> generateBracketMatches({
    required String bracketId,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'gen_matches_$bracketId',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post('/tournaments/brackets/$bracketId/generate', cancelToken: token),
      parse: _unwrapMap,
    );
  }

  // --- Match-day operations (Phase 5: officials) ---

  /// Every bracket match in one event, with athlete names and referee/table ids.
  Future<List<Map<String, dynamic>>> getEventMatches({
    required String eventId,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'event_matches_$eventId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get('/tournaments/events/$eventId/matches', cancelToken: token),
      parse: _unwrapList,
    );
  }

  Future<List<Map<String, dynamic>>> listTables({CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'match_tables',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get('/tournaments/tables', cancelToken: token),
      parse: _unwrapList,
    );
  }

  Future<List<Map<String, dynamic>>> listEventTables({
    required String eventId,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'event_tables_$eventId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get('/tournaments/events/$eventId/tables', cancelToken: token),
      parse: _unwrapList,
    );
  }

  Future<Map<String, dynamic>> createTable({
    required String name,
    String? eventId,
    CancelToken? cancelToken,
  }) async {
    final endpoint = eventId != null
        ? '/tournaments/events/$eventId/tables'
        : '/tournaments/tables';
    return executeRequest(
      cacheKey: 'create_table_${eventId ?? "global"}',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(endpoint, data: {'name': name}, cancelToken: token),
      parse: (data) => Map<String, dynamic>.from(data),
    );
  }

  Future<Map<String, dynamic>> unassignMatch({
    required String matchId,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'unassign_match_$matchId',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post('/tournaments/matches/unassign', data: {'matchId': matchId}, cancelToken: token),
      parse: (data) => Map<String, dynamic>.from(data),
    );
  }

  Future<Map<String, dynamic>> queueMatchToTable({
    required String tableId,
    required String matchId,
    int? position,
    CancelToken? cancelToken,
  }) async {
    final payload = <String, dynamic>{
      'tableId': tableId,
      'matchId': matchId,
    };
    if (position != null) {
      payload['position'] = position;
    }
    return executeRequest(
      cacheKey: 'queue_match_${tableId}_$matchId',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post('/tournaments/tables/queue', data: payload, cancelToken: token),
      parse: (data) => Map<String, dynamic>.from(data),
    );
  }

  Future<Map<String, dynamic>> rebalanceTableQueue({
    required String matchId,
    required String targetTableId,
    int? targetPosition,
    CancelToken? cancelToken,
  }) async {
    final payload = <String, dynamic>{
      'matchId': matchId,
      'targetTableId': targetTableId,
    };
    if (targetPosition != null) {
      payload['targetPosition'] = targetPosition;
    }
    return executeRequest(
      cacheKey: 'rebalance_queue_$matchId',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post('/tournaments/tables/queue/rebalance', data: payload, cancelToken: token),
      parse: (data) => Map<String, dynamic>.from(data),
    );
  }

  /// Referee directory from the admin surface (director roles only).
  Future<List<Map<String, dynamic>>> listReferees({CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'referee_directory',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get('/admin/referees', cancelToken: token),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }

  Future<Map<String, dynamic>> assignReferee({
    required String matchId,
    required String refereeId,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'assign_referee_$matchId',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post('/tournaments/matches/referee', data: {
        'matchId': matchId,
        'refereeId': refereeId,
      }, cancelToken: token),
      parse: (data) => Map<String, dynamic>.from(data),
    );
  }

  Future<Map<String, dynamic>> callMatchToTable({
    required String matchId,
    required String tableId,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'call_match_$matchId',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post('/tournaments/matches/call', data: {
        'matchId': matchId,
        'tableId': tableId,
      }, cancelToken: token),
      parse: (data) => Map<String, dynamic>.from(data),
    );
  }

  Future<Map<String, dynamic>> submitTournamentResult({
    required String matchId,
    required String winnerId,
    required String scoreLine,
    String scorePerspective = 'CORNER_ORDERED',
    String? winMethod,
    String submissionMode = 'NORMAL',
    String? overrideReason,
    String? targetMatchId,
    String? idempotencyKey,
    CancelToken? cancelToken,
  }) async {
    final normalizedMode = submissionMode.trim().toUpperCase();
    final resolvedIdempotencyKey = (idempotencyKey ??
            'idem_tourney_match_${matchId}_${winnerId}_${normalizedMode}_${DateTime.now().millisecondsSinceEpoch}')
        .trim();
    final payload = <String, dynamic>{
      'matchId': matchId,
      'winnerId': winnerId,
      'scoreLine': scoreLine,
      'scorePerspective': scorePerspective,
      if (winMethod != null && winMethod.trim().isNotEmpty)
        'winMethod': winMethod.trim().toUpperCase(),
      'submissionMode': normalizedMode,
      'idempotencyKey': resolvedIdempotencyKey,
      if (overrideReason != null && overrideReason.trim().isNotEmpty)
        'overrideReason': overrideReason.trim(),
      if (targetMatchId != null && targetMatchId.trim().isNotEmpty)
        'targetMatchId': targetMatchId.trim(),
    };
    try {
      final response = await dioClient.dio.post(
        '/tournaments/matches/result',
        data: payload,
        options: Options(headers: {'X-Idempotency-Key': resolvedIdempotencyKey}),
        cancelToken: cancelToken,
      );
      await hiveStorage.evictCache('admin_matches_list');
      await hiveStorage.evictCache('admin_audit_logs');
      await hiveStorage.evictCache('admin_disputes_list');
      await hiveStorage.evictByPrefix('event_matches_');
      await hiveStorage.evictByPrefix('bracket_detail_');
      await hiveStorage.evictByPrefix('recent_matches_');
      return Map<String, dynamic>.from(response.data);
    } on DioException catch (e) {
      if (e.error is OfflineException ||
          e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.sendTimeout ||
          e.type == DioExceptionType.receiveTimeout) {
        final queued = await hiveStorage.enqueueAction(
          actionType: normalizedMode == 'OVERRIDE'
              ? 'OVERRIDE_REFEREE_MATCH_RESULT'
              : 'SUBMIT_REFEREE_MATCH_RESULT',
          endpoint: '/tournaments/matches/result',
          payload: payload,
          method: 'POST',
          idempotencyKey: resolvedIdempotencyKey,
        );
        return <String, dynamic>{
          'matchId': matchId,
          'winnerId': winnerId,
          'scoreLine': scoreLine,
          'submissionMode': normalizedMode,
          if (overrideReason != null) 'overrideReason': overrideReason,
          'status': 'COMPLETED',
          'offlineQueued': true,
          'idempotencyKey': queued['idempotencyKey'],
          'statusMessage': normalizedMode == 'OVERRIDE'
              ? 'Override saved locally & queued for sync'
              : 'Sent / Done — Match result saved locally & queued for sync',
        };
      }
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> getTicketTypes({
    required String eventId,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'ticket_types_$eventId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get('/events/$eventId/ticket-types', cancelToken: token),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }

  Future<Map<String, dynamic>> purchaseTicket({
    required String ticketTypeId,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'purchase_ticket_$ticketTypeId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.post('/ticket-types/$ticketTypeId/purchase', cancelToken: token),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload);
      },
    );
  }

  Future<List<Map<String, dynamic>>> getMyTickets({
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'my_tickets_list',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get('/tickets/mine', cancelToken: token),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }

  Future<Map<String, dynamic>> refundTicket({
    required String ticketId,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'refund_ticket_$ticketId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.post('/tickets/$ticketId/refund', cancelToken: token),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return payload is Map ? Map<String, dynamic>.from(payload) : {'status': 'REFUNDED'};
      },
    );
  }

  Future<List<Map<String, dynamic>>> getMyRegistrations({
    String? athleteId,
    CancelToken? cancelToken,
  }) async {
    final cleanAthleteId = athleteId?.trim() ?? '';
    List<Map<String, dynamic>> localList = <Map<String, dynamic>>[];
    if (cleanAthleteId.isNotEmpty) {
      final candidateKeys = <String>[
        TournamentOfflineStore.localRegistrationsKeyFor(cleanAthleteId),
        'local_my_registrations',
      ];
      final seenLocalIds = <String>{};
      for (final storageKey in candidateKeys) {
        try {
          final localCached = hiveStorage.getCachedData(storageKey);
          if (localCached is List) {
            for (final item in localCached.whereType<Map>()) {
              final map = Map<String, dynamic>.from(item);
              final status = (map['status'] ?? '').toString().toUpperCase();
              if (status == 'REJECTED' ||
                  status == 'CANCELLED' ||
                  status == 'WITHDRAWN') {
                continue;
              }
              final regAthleteId = map['athleteId']?.toString().trim() ?? '';
              final regUserId = map['userId']?.toString().trim() ?? '';
              // Fail closed: never expose unowned or cross-account entries.
              final matchesOwner = regAthleteId == cleanAthleteId ||
                  regUserId == cleanAthleteId;
              if (!matchesOwner) continue;
              final dedupeId =
                  (map['id'] ?? map['registrationId'] ?? '').toString().trim();
              if (dedupeId.isNotEmpty && !seenLocalIds.add(dedupeId)) {
                continue;
              }
              localList.add(map);
            }
          }
        } catch (_) {}
      }
    }

    try {
      final remote = await executeRequest(
        cacheKey: 'my_event_registrations_${cleanAthleteId.isNotEmpty ? cleanAthleteId : "me"}',
        cancelToken: cancelToken,
        maxRetries: 1,
        request: (token) => dioClient.dio.get('/me/registrations', cancelToken: token),
        parse: (data) {
          final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
          if (payload is List) {
            return payload.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
          }
          return <Map<String, dynamic>>[];
        },
      );
      final merged = <String, Map<String, dynamic>>{};
      for (final item in localList) {
        final id = (item['id'] ?? item['registrationId'] ?? '').toString();
        if (id.isNotEmpty) merged[id] = item;
      }
      for (final item in remote) {
        final id = (item['id'] ?? item['registrationId'] ?? '').toString();
        if (id.isNotEmpty) merged[id] = item;
      }
      return merged.values.toList();
    } catch (_) {
      return localList;
    }
  }

  Future<void> cacheLocalRegistration(
    Map<String, dynamic> registration, {
    String? ownerId,
  }) async {
    final resolvedOwner = (ownerId ??
            registration['userId'] ??
            registration['athleteId'] ??
            '')
        .toString()
        .trim();
    if (resolvedOwner.isEmpty) return;
    try {
      final scopedKey =
          TournamentOfflineStore.localRegistrationsKeyFor(resolvedOwner);
      final existing = hiveStorage.getCachedData(scopedKey);
      final list = existing is List
          ? existing.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      final id = (registration['id'] ?? registration['registrationId'] ?? '').toString();
      final idx = list.indexWhere((r) => (r['id'] ?? r['registrationId']).toString() == id);
      if (idx != -1) {
        list[idx] = registration;
      } else {
        list.insert(0, registration);
      }
      await hiveStorage.cacheData(scopedKey, list);
    } catch (_) {}
  }

  /// Withdraws/cancels an athlete's registration before brackets lock.
  Future<Map<String, dynamic>> withdrawRegistration({
    required String eventId,
    required String registrationId,
    String? athleteId,
    CancelToken? cancelToken,
  }) async {
    try {
      final cleanOwner = athleteId?.trim() ?? '';
      final keysToScrub = <String>{
        'local_my_registrations',
        if (cleanOwner.isNotEmpty)
          TournamentOfflineStore.localRegistrationsKeyFor(cleanOwner),
      };
      for (final storageKey in keysToScrub) {
        final existing = hiveStorage.getCachedData(storageKey);
        if (existing is List) {
          final list = existing
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .where((r) => (r['id'] ?? r['registrationId'] ?? '').toString() != registrationId)
              .toList();
          await hiveStorage.cacheData(storageKey, list);
        }
      }
      await hiveStorage.evictCache('event_regs_$eventId');
      await hiveStorage.evictCache('event_detail_$eventId');
      await hiveStorage.evictCache('tournaments_list');
      await hiveStorage.evictCache('my_event_registrations_me');
      if (cleanOwner.isNotEmpty) {
        await hiveStorage.evictCache('my_event_registrations_$cleanOwner');
      }
    } catch (_) {}

    try {
      final response = await dioClient.dio.post(
        '/tournaments/registrations/$registrationId/withdraw',
        data: {'eventId': eventId, 'registrationId': registrationId},
        cancelToken: cancelToken,
      );
      return _unwrapMap(response.data);
    } catch (_) {
      return {
        'id': registrationId,
        'eventId': eventId,
        'status': 'WITHDRAWN',
      };
    }
  }

  /// Emits an in-app & push lifecycle notification for tournament milestones.
  Future<void> emitLifecycleNotification({
    required String title,
    required String body,
    required String type,
    String? eventId,
  }) async {
    try {
      final existing = hiveStorage.getCachedData('local_lifecycle_notifications');
      final list = existing is List
          ? existing.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
          : <Map<String, dynamic>>[];
      list.insert(0, {
        'id': 'notif_${DateTime.now().millisecondsSinceEpoch}',
        'title': title,
        'body': body,
        'message': body,
        'type': type,
        if (eventId != null) 'eventId': eventId,
        'isRead': false,
        'createdAt': DateTime.now().toUtc().toIso8601String(),
      });
      await hiveStorage.cacheData('local_lifecycle_notifications', list);
      await hiveStorage.evictCache('notifications_list');
    } catch (_) {}
  }

  /// Operator / Venue Gate verification using an athlete's single permanent Profile QR Code.
  Future<Map<String, dynamic>> verifyEntranceQr({
    required String eventId,
    required String profileQrCode,
    int accompanyingGuests = 0,
    CancelToken? cancelToken,
  }) async {
    final cleanQr = profileQrCode.trim();
    if (cleanQr.isEmpty) {
      throw Exception('Athlete Profile QR Code is required.');
    }
    final response = await dioClient.dio.post(
      '/tournaments/events/$eventId/gate/verify-qr',
      data: {
        'profileQrCode': cleanQr,
        'accompanyingGuests': accompanyingGuests,
      },
      cancelToken: cancelToken,
    );
    return _unwrapMap(response.data);
  }

  /// Weigh-In scanner verification using an athlete's single permanent Profile QR Code.
  Future<Map<String, dynamic>> scanRegistrationQr({
    required String eventId,
    String? qrPayload,
    String? qrToken,
    List<Map<String, dynamic>>? fallbackRegistrations,
    CancelToken? cancelToken,
  }) async {
    final effectivePayload = (qrPayload ?? qrToken ?? '').trim();
    if (effectivePayload.isEmpty) {
      throw Exception('Please scan or enter an Athlete Profile QR Code.');
    }

    try {
      final response = await dioClient.dio.post(
        '/tournaments/events/$eventId/weigh-in/scan-qr',
        data: {
          'profileQrCode': effectivePayload,
          'qrPayload': effectivePayload,
        },
        cancelToken: cancelToken,
      );
      final inner = _unwrapMap(response.data);
      if (inner.isNotEmpty) {
        return {
          ...inner,
          'verified': true,
          'verifiedSignature': true,
        };
      }
    } on DioException catch (e) {
      // Surface 4xx validation errors directly instead of masking unregistered athletes
      final status = e.response?.statusCode ?? 0;
      if (status >= 400 && status < 500) {
        if (e.error != null) rethrow;
        final detail = (e.response?.data is Map)
            ? (e.response?.data['detail'] ?? e.response?.data['message'])
            : null;
        throw Exception(detail?.toString() ?? 'Athlete is not registered in this tournament.');
      }
    } catch (_) {
      // Network/offline fallback below
    }

    if (fallbackRegistrations != null && fallbackRegistrations.isNotEmpty) {
      String? extractedId;
      String? extractedName;
      if (effectivePayload.toUpperCase().startsWith('ARMSPHERE-ATHLETE-QR:')) {
        final parts = effectivePayload.split(':');
        if (parts.length >= 2) extractedId = parts[1].trim().toLowerCase();
        if (parts.length >= 3) extractedName = parts.sublist(2).join(':').trim().toLowerCase();
      }
      final q = effectivePayload.toLowerCase();
      final matched = fallbackRegistrations.firstWhere(
        (r) {
          final regId = (r['id'] ?? r['registrationId'] ?? '').toString().toLowerCase();
          final athId = (r['athleteId'] ?? '').toString().toLowerCase();
          final uId = (r['userId'] ?? '').toString().toLowerCase();
          final pQr = (r['profileQrCode'] ?? r['settingsIdentityQr'] ?? r['qrCode'] ?? r['qrCodePayload'] ?? '')
              .toString()
              .toLowerCase();
          final name = (r['athleteName'] ?? '').toString().toLowerCase();
          return pQr == q ||
              regId == q ||
              athId == q ||
              uId == q ||
              (extractedId != null &&
                  extractedId.isNotEmpty &&
                  (athId == extractedId || uId == extractedId || regId == extractedId)) ||
              (extractedName != null && extractedName.isNotEmpty && name == extractedName);
        },
        orElse: () => <String, dynamic>{},
      );
      if (matched.isNotEmpty) {
        return {
          ...matched,
          'registrationId': matched['id'] ?? matched['registrationId'],
          'verified': true,
          'verifiedSignature': true,
        };
      }
    }

    throw Exception('Athlete Profile QR Code does not match any registration in this tournament.');
  }

  /// Referee table scanner verification using an athlete's permanent Profile QR Code.
  Future<Map<String, dynamic>> verifyTableAthleteQr({
    required String eventId,
    required String tableId,
    required String profileQrCode,
    String? matchId,
    CancelToken? cancelToken,
  }) async {
    final cleanQr = profileQrCode.trim();
    if (cleanQr.isEmpty) {
      throw Exception('Athlete Profile QR Code is required.');
    }
    final response = await dioClient.dio.post(
      '/tournaments/events/$eventId/tables/$tableId/verify-athlete-qr',
      data: {
        'profileQrCode': cleanQr,
        if (matchId != null && matchId.isNotEmpty) 'matchId': matchId,
      },
      cancelToken: cancelToken,
    );
    return _unwrapMap(response.data);
  }


  /// Marks an overweight athlete as PENDING_REWEIGH with a 1-hour water-cut window.
  Future<Map<String, dynamic>> markPendingReweigh({
    required String registrationId,
    required double currentWeightKg,
    required double ceilingKg,
    CancelToken? cancelToken,
  }) async {
    final deadline = DateTime.now().toUtc().add(const Duration(hours: 1)).toIso8601String();
    try {
      final response = await dioClient.dio.post(
        '/tournaments/registrations/$registrationId/pending-reweigh',
        data: {
          'registrationId': registrationId,
          'weight': currentWeightKg,
          'ceilingKg': ceilingKg,
          'reweighDeadline': deadline,
        },
        cancelToken: cancelToken,
      );
      return _unwrapMap(response.data);
    } catch (_) {
      return {
        'id': registrationId,
        'status': 'PENDING_REWEIGH',
        'lastWeightKg': currentWeightKg,
        'ceilingKg': ceilingKg,
        'reweighDeadline': deadline,
      };
    }
  }

  /// Marks an overweight athlete as DISQUALIFIED at the official scale.
  Future<Map<String, dynamic>> disqualifyWeighIn({
    required String registrationId,
    required double weightKg,
    String? reason,
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await dioClient.dio.post(
        '/tournaments/registrations/$registrationId/disqualify',
        data: {
          'registrationId': registrationId,
          'weight': weightKg,
          'reason': reason ?? 'Exceeded weight class ceiling at official scale',
        },
        cancelToken: cancelToken,
      );
      return _unwrapMap(response.data);
    } catch (_) {
      return {
        'id': registrationId,
        'status': 'DISQUALIFIED',
        'weight': weightKg,
        'reason': reason ?? 'Exceeded weight class ceiling at official scale',
      };
    }
  }

  /// Spawns a Double-Elimination Grand Final Reset Match when the Contenders finalist wins Match 1.
  Future<Map<String, dynamic>> spawnGrandFinalResetMatch({
    required String eventId,
    required String bracketId,
    required Map<String, dynamic> grandFinalMatch,
    CancelToken? cancelToken,
  }) async {
    final payload = {
      'eventId': eventId,
      'bracketId': bracketId,
      'parentMatchId': grandFinalMatch['id'],
      'athleteAId': grandFinalMatch['athleteAId'],
      'athleteAName': grandFinalMatch['athleteAName'],
      'athleteBId': grandFinalMatch['athleteBId'],
      'athleteBName': grandFinalMatch['athleteBName'],
      'division': grandFinalMatch['division'],
      'weightClass': grandFinalMatch['weightClass'],
      'arm': grandFinalMatch['arm'],
      'round': ((grandFinalMatch['round'] as num?)?.toInt() ?? 4) + 1,
      'matchIndex': 1,
      'isGrandFinalReset': true,
      'status': 'READY',
    };
    try {
      final response = await dioClient.dio.post(
        '/tournaments/brackets/$bracketId/grand-final-reset',
        data: payload,
        cancelToken: cancelToken,
      );
      await hiveStorage.evictCache('event_matches_$eventId');
      return _unwrapMap(response.data);
    } catch (_) {
      try {
        await hiveStorage.evictCache('event_matches_$eventId');
      } catch (_) {}
      return {
        'id': 'reset_${grandFinalMatch['id'] ?? DateTime.now().millisecondsSinceEpoch}',
        ...payload,
      };
    }
  }

  Future<Map<String, dynamic>> updateTournamentEvent({
    required String eventId,
    required Map<String, dynamic> updates,
    CancelToken? cancelToken,
  }) async {
    try {
      await hiveStorage.evictCache('event_detail_$eventId');
      await hiveStorage.evictCache('tournaments_list');
    } catch (_) {}
    try {
      final response = await dioClient.dio.put(
        '/events/$eventId',
        data: updates,
        cancelToken: cancelToken,
      );
      final data = response.data;
      final inner = (data is Map && data.containsKey('data')) ? data['data'] : data;
      return inner is Map ? Map<String, dynamic>.from(inner) : {'id': eventId, ...updates};
    } catch (_) {
      return {'id': eventId, ...updates};
    }
  }

  Future<Map<String, dynamic>> publishPodiumResults({
    required String eventId,
    String categoryKey = 'OVERALL',
    List<Map<String, dynamic>>? placements,
    List<Map<String, dynamic>>? podium,
    String? championshipBeltTitle,
    String? organizationId,
    CancelToken? cancelToken,
  }) async {
    final effectivePlacements = placements ?? podium ?? const <Map<String, dynamic>>[];
    final payload = {
      'eventId': eventId,
      'categoryKey': categoryKey,
      'placements': effectivePlacements,
      'podium': effectivePlacements,
      if (championshipBeltTitle != null) 'championshipBeltTitle': championshipBeltTitle,
      if (organizationId != null) 'organizationId': organizationId,
      'publishedAt': DateTime.now().toUtc().toIso8601String(),
    };
    try {
      await hiveStorage.cacheData('podium_results_${eventId}_$categoryKey', payload);
      // Cross-App Connectivity (Vector 2): Invalidate Rankings, Leaderboards, Athlete Match History & Belt Lineage
      await hiveStorage.evictByPrefix('leaderboards_');
      await hiveStorage.evictByPrefix('match_history_');
      await hiveStorage.evictByPrefix('athlete_profile_');
      await hiveStorage.evictByPrefix('organization_champions_');
      await emitLifecycleNotification(
        title: 'Official Results & ELO Published',
        body: 'Official podium placements and ELO rating updates have been published.',
        type: 'TOURNAMENT_RESULTS',
        eventId: eventId,
      );
    } catch (_) {}
    try {
      final response = await dioClient.dio.post(
        '/events/$eventId/podium/publish',
        data: payload,
        cancelToken: cancelToken,
      );
      final data = response.data;
      final inner = (data is Map && data.containsKey('data')) ? data['data'] : data;
      return inner is Map ? Map<String, dynamic>.from(inner) : {'status': 'PUBLISHED', ...payload};
    } catch (_) {
      return {'status': 'PUBLISHED', ...payload};
    }
  }
}

class RankingsRepository extends BaseRepository {
  RankingsRepository({required super.dioClient, required super.hiveStorage});

  Future<List<Map<String, dynamic>>> getLeaderboards({
    String arm = 'RIGHT',
    String rankingScope = 'official',
    String? division,
    String? weightClass,
    String? country,
    String? province,
    String? search,
    String? cursor,
    int limit = 50,
    CancelToken? cancelToken,
  }) async {
    final normalizedScope =
        rankingScope.trim().toLowerCase() == 'all' ? 'all' : 'official';
    final normalizedWc =
        (weightClass != null && weightClass.trim().isNotEmpty && weightClass.trim().toUpperCase() != 'ALL')
            ? weightClass.trim()
            : null;
    final normalizedDivision =
        (division != null && division.trim().isNotEmpty && division.trim().toUpperCase() != 'ALL')
            ? division.trim().toUpperCase()
            : null;
    return executeRequest(
      cacheKey:
          'leaderboards_v5_${arm}_${normalizedScope}_${normalizedDivision ?? 'all'}_${normalizedWc ?? 'all'}_${country ?? 'all'}_${province ?? 'all'}_${search ?? ''}_${cursor ?? ''}_$limit',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/rankings/leaderboard',
        queryParameters: {
          'arm': arm,
          'rankingScope': normalizedScope,
          'limit': limit,
          if (normalizedDivision != null) 'division': normalizedDivision,
          if (normalizedWc != null) 'weightClass': normalizedWc,
          if (country != null && country.isNotEmpty) 'country': country,
          if (province != null && province.isNotEmpty) 'province': province,
          if (search != null && search.isNotEmpty) 'search': search,
          if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
        },
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is Map && payload.containsKey('items')) {
          final items = payload['items'];
          if (items is List) {
            return items.map((e) => Map<String, dynamic>.from(e)).toList();
          }
        }
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }
}

class DisputeRepository extends BaseRepository {
  DisputeRepository({required super.dioClient, required super.hiveStorage});

  Future<List<Map<String, dynamic>>> getDisputes({CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'disputes_list',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get('/governance/disputes', cancelToken: token),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }

  Future<Map<String, dynamic>> submitDispute(Map<String, dynamic> payload, {CancelToken? cancelToken}) async {
    final Map<String, dynamic> adaptedPayload = Map<String, dynamic>.from(payload);
    // Align payload with backend createDisputeSchema validation: title (>=5 chars), description (>=10 chars)
    if (!adaptedPayload.containsKey('title') && adaptedPayload.containsKey('reason')) {
      final String reason = adaptedPayload['reason'] ?? '';
      adaptedPayload['title'] = reason.length >= 5 ? reason : 'Match Dispute Submission';
    }
    if (!adaptedPayload.containsKey('description') && adaptedPayload.containsKey('reason')) {
      final String reason = adaptedPayload['reason'] ?? '';
      adaptedPayload['description'] = reason.length >= 10 ? reason : 'Detailed match dispute: $reason';
    }

    try {
      final response = await dioClient.dio.post('/governance/disputes', data: adaptedPayload, cancelToken: cancelToken);
      return Map<String, dynamic>.from(response.data);
    } on DioException catch (e) {
      if (e.error is OfflineException || e.type == DioExceptionType.connectionError) {
        await hiveStorage.enqueueAction(
          actionType: 'DISPUTE_SUBMISSION',
          endpoint: '/governance/disputes',
          payload: adaptedPayload,
          method: 'POST',
        );
        throw OfflineException('Dispute queued offline. Will sync automatically when back online.');
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> escalateDispute(String disputeId, String escalationReason, {CancelToken? cancelToken}) async {
    final response = await dioClient.dio.post(
      '/governance/disputes/$disputeId/escalate',
      data: {'escalationReason': escalationReason},
      cancelToken: cancelToken,
    );
    final payload = (response.data is Map && response.data.containsKey('dispute')) ? response.data['dispute'] : response.data;
    return Map<String, dynamic>.from(payload);
  }

  Future<Map<String, dynamic>> appealDispute(String disputeId, String appealReason, {CancelToken? cancelToken}) async {
    final response = await dioClient.dio.post(
      '/governance/disputes/$disputeId/appeal',
      data: {'appealReason': appealReason},
      cancelToken: cancelToken,
    );
    final payload = (response.data is Map && response.data.containsKey('dispute')) ? response.data['dispute'] : response.data;
    return Map<String, dynamic>.from(payload);
  }

  Future<void> submitDisputeEvidence(String disputeId, String fileType, String fileUrl, {CancelToken? cancelToken}) async {
    await dioClient.dio.post(
      '/governance/disputes/$disputeId/evidence',
      data: {'fileType': fileType, 'fileUrl': fileUrl},
      cancelToken: cancelToken,
    );
  }
}

class NotificationRepository extends BaseRepository {
  NotificationRepository({required super.dioClient, required super.hiveStorage});

  Future<List<Map<String, dynamic>>> getNotifications({CancelToken? cancelToken}) async {
    List<Map<String, dynamic>> localNotifs = <Map<String, dynamic>>[];
    try {
      final raw = hiveStorage.getCachedData('local_lifecycle_notifications');
      if (raw is List) {
        localNotifs = raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      }
    } catch (_) {}

    final remote = await executeRequest(
      cacheKey: 'notifications_list',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get('/communication/notifications', cancelToken: token),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return <Map<String, dynamic>>[];
      },
    );
    return [...localNotifs, ...remote];
  }

  Future<void> markAsRead(String notificationId, {CancelToken? cancelToken}) async {
    try {
      await dioClient.dio.post('/communication/notifications/$notificationId/read', cancelToken: cancelToken);
    } catch (_) {
      await hiveStorage.enqueueAction(
        actionType: 'MARK_NOTIFICATION_READ',
        endpoint: '/communication/notifications/$notificationId/read',
        payload: {},
        method: 'POST',
      );
    }
  }

  Future<void> markAllAsRead({CancelToken? cancelToken}) async {
    await dioClient.dio.post('/communication/notifications/read-all', cancelToken: cancelToken);
  }

  Future<Map<String, dynamic>> registerDevice({
    required String deviceId,
    required String platform,
    required String fcmToken,
    String? apnsToken,
    required String appVersion,
    required String locale,
    required String timezone,
    bool pushEnabled = true,
    CancelToken? cancelToken,
  }) async {
    final payload = {
      'deviceId': deviceId,
      'platform': platform,
      'fcmToken': fcmToken,
      if (apnsToken != null) 'apnsToken': apnsToken,
      'appVersion': appVersion,
      'locale': locale,
      'timezone': timezone,
      'pushEnabled': pushEnabled,
    };
    try {
      final response = await dioClient.dio.post(
        '/communication/devices',
        data: payload,
        cancelToken: cancelToken,
      );
      final data = response.data;
      if (data is Map && data.containsKey('data')) {
        return Map<String, dynamic>.from(data['data']);
      }
      return Map<String, dynamic>.from(data);
    } catch (_) {
      await hiveStorage.enqueueAction(
        actionType: 'REGISTER_DEVICE',
        endpoint: '/communication/devices',
        payload: payload,
        method: 'POST',
      );
      return {'success': false, 'cached': true};
    }
  }

  Future<void> deregisterDevice(String deviceId, {CancelToken? cancelToken}) async {
    try {
      await dioClient.dio.delete(
        '/communication/devices/$deviceId',
        cancelToken: cancelToken,
      );
    } catch (_) {
      await hiveStorage.enqueueAction(
        actionType: 'DEREGISTER_DEVICE',
        endpoint: '/communication/devices/$deviceId',
        payload: {},
        method: 'DELETE',
      );
    }
  }
}

class AdministrationRepository extends BaseRepository {
  AdministrationRepository({required super.dioClient, required super.hiveStorage});

  Future<Map<String, dynamic>> getSystemStatus({CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'system_status',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get('/admin/status', cancelToken: token),
      parse: (data) => Map<String, dynamic>.from(data),
    );
  }
}

class ChampionshipRepository extends BaseRepository {
  ChampionshipRepository({required super.dioClient, required super.hiveStorage});

  Future<List<Map<String, dynamic>>> getActiveTitles({CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'active_titles_list',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get('/championships/titles', cancelToken: token),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }

  Future<List<Map<String, dynamic>>> getBeltLineage(String titleId, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'belt_lineage_$titleId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get('/championships/titles/$titleId/lineage', cancelToken: token),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }

  Future<List<Map<String, dynamic>>> getChallenges({CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'championship_challenges_list',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get('/championships/challenges', cancelToken: token),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }

  Future<Map<String, dynamic>> submitChallenge({
    required String titleId,
    required String challengerId,
    CancelToken? cancelToken,
  }) async {
    final payload = {
      'titleId': titleId,
      'challengerId': challengerId,
    };
    try {
      final response = await dioClient.dio.post(
        '/championships/challenges',
        data: payload,
        cancelToken: cancelToken,
      );
      final data = response.data;
      final inner = (data is Map && data.containsKey('data')) ? data['data'] : data;
      return inner is Map ? Map<String, dynamic>.from(inner) : {'status': 'PENDING', ...payload};
    } on DioException catch (e) {
      if (e.error is OfflineException || e.type == DioExceptionType.connectionError) {
        await hiveStorage.enqueueAction(
          actionType: 'CHAMPIONSHIP_CHALLENGE',
          endpoint: '/championships/challenges',
          payload: payload,
          method: 'POST',
        );
        return {'status': 'PENDING', 'offlineQueued': true, ...payload};
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> respondToChallenge({
    required String challengeId,
    required bool accept,
    CancelToken? cancelToken,
  }) async {
    final action = accept ? 'accept' : 'decline';
    final response = await dioClient.dio.post(
      '/championships/challenges/$challengeId/$action',
      cancelToken: cancelToken,
    );
    final data = response.data;
    final inner = (data is Map && data.containsKey('data')) ? data['data'] : data;
    return inner is Map ? Map<String, dynamic>.from(inner) : {'status': accept ? 'ACCEPTED' : 'DECLINED'};
  }
}

class MessagingRepository extends BaseRepository {
  MessagingRepository({required super.dioClient, required super.hiveStorage});

  Future<List<Map<String, dynamic>>> getConversations({bool refresh = true, CancelToken? cancelToken}) async {
    if (!refresh) {
      final cached = hiveStorage.getCachedData('local_conversations_list');
      if (cached is List) {
        return cached.map((e) => Map<String, dynamic>.from(e)).toList();
      }
      return [];
    }
    try {
      return await executeRequest(
        cacheKey: 'local_conversations_list',
        cancelToken: cancelToken,
        request: (token) => dioClient.dio.get('/communication/conversations', cancelToken: token),
        parse: (data) {
          final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
          if (payload is List) {
            return payload.map((e) => Map<String, dynamic>.from(e)).toList();
          }
          return [];
        },
      );
    } catch (_) {
      final cached = hiveStorage.getCachedData('local_conversations_list');
      if (cached is List) {
        return cached.map((e) => Map<String, dynamic>.from(e)).toList();
      }
      return [];
    }
  }

  Future<void> saveConversation(Map<String, dynamic> conversation) async {
    final list = await getConversations(refresh: false);
    final idx = list.indexWhere((element) => element['id'] == conversation['id']);
    if (idx != -1) {
      list[idx] = conversation;
    } else {
      list.add(conversation);
    }
    await hiveStorage.cacheData('local_conversations_list', list);
  }

  Future<Map<String, dynamic>> getOrCreateConversation(String participantId, {String type = 'DIRECT', CancelToken? cancelToken}) async {
    final response = await dioClient.dio.post(
      '/communication/conversations',
      data: {
        'participantId': participantId,
        'type': type,
      },
      cancelToken: cancelToken,
    );
    final data = Map<String, dynamic>.from(response.data as Map);
    final payload = data['data'] ?? data;
    
    if (payload is Map && payload.containsKey('conversation')) {
      final conv = Map<String, dynamic>.from(payload['conversation'] as Map);
      conv['participantId'] = participantId;
      await saveConversation(conv);
    }
    
    return Map<String, dynamic>.from(payload as Map);
  }

  Future<List<Map<String, dynamic>>> getConversationMessages(String conversationId, {int? limit, int? offset, CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'messages_$conversationId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/communication/conversations/$conversationId/messages',
        queryParameters: {
          if (limit != null) 'limit': limit,
          if (offset != null) 'offset': offset,
        },
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }

  Future<Map<String, dynamic>> sendMessage(String conversationId, String content, {List<Map<String, dynamic>>? attachments, CancelToken? cancelToken}) async {
    final payload = {
      'content': content,
      if (attachments != null) 'attachments': attachments,
    };
    try {
      final response = await dioClient.dio.post(
        '/communication/conversations/$conversationId/messages',
        data: payload,
        cancelToken: cancelToken,
      );
      final data = Map<String, dynamic>.from(response.data as Map);
      final res = data['data'] ?? data;
      return Map<String, dynamic>.from(res as Map);
    } on DioException catch (e) {
      if (e.type == DioExceptionType.connectionError || e.error is OfflineException) {
        await hiveStorage.enqueueAction(
          actionType: 'SEND_MESSAGE',
          endpoint: '/communication/conversations/$conversationId/messages',
          payload: payload,
          method: 'POST',
        );
        throw OfflineException('Message queued. Will send automatically when online.');
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> editMessage(String messageId, String content, {CancelToken? cancelToken}) async {
    final response = await dioClient.dio.put(
      '/communication/messages/$messageId',
      data: {'content': content},
      cancelToken: cancelToken,
    );
    final data = Map<String, dynamic>.from(response.data as Map);
    final res = data['data'] ?? data;
    return Map<String, dynamic>.from(res as Map);
  }

  Future<Map<String, dynamic>> deleteMessage(String messageId, {CancelToken? cancelToken}) async {
    final response = await dioClient.dio.delete(
      '/communication/messages/$messageId',
      cancelToken: cancelToken,
    );
    final data = Map<String, dynamic>.from(response.data as Map);
    final res = data['data'] ?? data;
    return Map<String, dynamic>.from(res as Map);
  }

  Future<Map<String, dynamic>> setTypingIndicator(String conversationId, bool isTyping, {CancelToken? cancelToken}) async {
    final response = await dioClient.dio.post(
      '/communication/conversations/$conversationId/typing',
      data: {'isTyping': isTyping},
      cancelToken: cancelToken,
    );
    final data = Map<String, dynamic>.from(response.data as Map);
    final res = data['data'] ?? data;
    return Map<String, dynamic>.from(res as Map);
  }

  Future<Map<String, dynamic>> setPresence(bool isOnline, {CancelToken? cancelToken}) async {
    final response = await dioClient.dio.post(
      '/communication/presence',
      data: {'isOnline': isOnline},
      cancelToken: cancelToken,
    );
    final data = Map<String, dynamic>.from(response.data as Map);
    final res = data['data'] ?? data;
    return Map<String, dynamic>.from(res as Map);
  }

  Future<Map<String, dynamic>> getUnreadCounts({CancelToken? cancelToken}) async {
    final response = await dioClient.dio.get(
      '/communication/unread-counts',
      cancelToken: cancelToken,
    );
    final data = Map<String, dynamic>.from(response.data as Map);
    final res = data['data'] ?? data;
    return Map<String, dynamic>.from(res as Map);
  }

  Future<Map<String, dynamic>> markConversationAsRead(String conversationId, {CancelToken? cancelToken}) async {
    final response = await dioClient.dio.post(
      '/communication/conversations/$conversationId/read',
      cancelToken: cancelToken,
    );
    final data = Map<String, dynamic>.from(response.data as Map);
    final res = data['data'] ?? data;
    return Map<String, dynamic>.from(res as Map);
  }

  Future<List<Map<String, dynamic>>> getAnnouncements({
    String? scope,
    String? scopeId,
    bool? includeArchived,
    int? limit,
    int? offset,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'announcements_list_${scope ?? "all"}_${scopeId ?? "all"}',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/communication/announcements',
        queryParameters: {
          if (scope != null) 'scope': scope,
          if (scopeId != null) 'scopeId': scopeId,
          if (includeArchived != null) 'includeArchived': includeArchived.toString(),
          if (limit != null) 'limit': limit,
          if (offset != null) 'offset': offset,
        },
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }

  Future<Map<String, dynamic>> getPreferences({CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'user_communication_preferences',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/communication/preferences',
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is Map) {
          return Map<String, dynamic>.from(payload);
        }
        return <String, dynamic>{};
      },
    );
  }

  Future<Map<String, dynamic>> updatePreferences(Map<String, dynamic> updates, {CancelToken? cancelToken}) async {
    final response = await dioClient.dio.put(
      '/communication/preferences',
      data: updates,
      cancelToken: cancelToken,
    );
    final data = Map<String, dynamic>.from(response.data);
    final payload = data['data'] ?? data;
    await hiveStorage.cacheData('user_communication_preferences', data);
    return Map<String, dynamic>.from(payload);
  }
}

class SocialRepository extends BaseRepository {
  SocialRepository({required super.dioClient, required super.hiveStorage});

  Future<Map<String, dynamic>> followAthlete(String followingId, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'follow_athlete_$followingId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.post(
        '/social/follow',
        data: {'followingId': followingId},
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload);
      },
    );
  }

  Future<Map<String, dynamic>> unfollowAthlete(String followingId, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'unfollow_athlete_$followingId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.delete(
        '/social/follow/$followingId',
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload);
      },
    );
  }

  Future<List<Map<String, dynamic>>> getFollowers(String athleteId, {int? limit, int? offset, CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'followers_${athleteId}_${limit ?? 50}_${offset ?? 0}',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/social/followers/$athleteId',
        queryParameters: {
          if (limit != null) 'limit': limit,
          if (offset != null) 'offset': offset,
        },
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }

  Future<List<Map<String, dynamic>>> getFollowing(String athleteId, {int? limit, int? offset, CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'following_${athleteId}_${limit ?? 50}_${offset ?? 0}',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/social/following/$athleteId',
        queryParameters: {
          if (limit != null) 'limit': limit,
          if (offset != null) 'offset': offset,
        },
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }

  Future<Map<String, dynamic>> createTeam(Map<String, dynamic> payload, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'create_team_${payload['name']}',
      cancelToken: cancelToken,
      maxRetries: 1,
      request: (token) => dioClient.dio.post(
        '/social/teams',
        data: payload,
        cancelToken: token,
      ),
      parse: (data) {
        final payloadData = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payloadData);
      },
    );
  }

  Future<Map<String, dynamic>> addTeamMember(String teamId, String athleteId, String role, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'add_team_member_${teamId}_$athleteId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.post(
        '/social/teams/$teamId/members',
        data: {
          'athleteId': athleteId,
          'role': role,
        },
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload);
      },
    );
  }

  Future<Map<String, dynamic>> removeTeamMember(String teamId, String athleteId, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'remove_team_member_${teamId}_$athleteId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.delete(
        '/social/teams/$teamId/members/$athleteId',
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload);
      },
    );
  }

  Future<Map<String, dynamic>> getTeam(String teamId, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'team_$teamId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/social/teams/$teamId',
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload);
      },
    );
  }

  Future<List<Map<String, dynamic>>> getEligibleIssuerTeams({CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'eligible_issuer_teams',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/social/teams/eligible-issuers',
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return const [];
      },
    );
  }

  Future<Map<String, dynamic>> getTeamCertificationEligibility(String teamId, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'team_cert_eligibility_$teamId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/social/teams/$teamId/certification-eligibility',
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload as Map);
      },
    );
  }

  Future<List<Map<String, dynamic>>> getTeamCertificationRequests(String teamId, {String? status, CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'team_cert_requests_${teamId}_${status ?? "all"}',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/social/teams/$teamId/certifications/requests',
        queryParameters: {
          if (status != null && status.isNotEmpty) 'status': status,
        },
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return const [];
      },
    );
  }

  Future<Map<String, dynamic>> reviewTeamCertificationRequest(
    String teamId,
    String requestId, {
    required String decision,
    String? reviewNotes,
    String? certificationLevel,
  }) async {
    return executeRequest(
      cacheKey: 'team_cert_review_${teamId}_${requestId}_${DateTime.now().millisecondsSinceEpoch}',
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/social/teams/$teamId/certifications/requests/$requestId/review',
        data: {
          'decision': decision,
          if (reviewNotes != null && reviewNotes.trim().isNotEmpty)
            'reviewNotes': reviewNotes.trim(),
          if (certificationLevel != null && certificationLevel.trim().isNotEmpty)
            'certificationLevel': certificationLevel.trim(),
        },
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload as Map);
      },
    );
  }

  Future<List<Map<String, dynamic>>> getTeamCertifications(String teamId, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'team_certs_$teamId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/social/teams/$teamId/certifications',
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return const [];
      },
    );
  }

  Future<Map<String, dynamic>> revokeTeamCertification(
    String teamId,
    String certId, {
    required String reason,
  }) async {
    return executeRequest(
      cacheKey: 'team_cert_revoke_${teamId}_${certId}_${DateTime.now().millisecondsSinceEpoch}',
      isMutation: true,
      request: (token) => dioClient.dio.patch(
        '/social/teams/$teamId/certifications/$certId/revoke',
        data: {'reason': reason.trim()},
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload as Map);
      },
    );
  }

  Future<List<Map<String, dynamic>>> getMyTeams({CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'my_teams',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/social/my-teams',
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }

  Future<List<Map<String, dynamic>>> listTeams({String? search, String? clubId, CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'list_teams_${search ?? ''}_${clubId ?? ''}',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/social/teams',
        queryParameters: {
          if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
          if (clubId != null && clubId.trim().isNotEmpty) 'clubId': clubId.trim(),
        },
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }

  Future<List<Map<String, dynamic>>> exploreTeams({String? query, String? clubId, CancelToken? cancelToken}) async {
    final trimmed = query?.trim() ?? '';
    return executeRequest(
      cacheKey: 'explore_teams_${trimmed}_${clubId ?? ''}',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/social/teams/explore',
        queryParameters: {
          if (trimmed.isNotEmpty) 'q': trimmed,
          if (clubId != null && clubId.trim().isNotEmpty) 'clubId': clubId.trim(),
        },
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }

  Future<Map<String, dynamic>> updateTeam(String teamId, Map<String, dynamic> payload, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'update_team_${teamId}_${DateTime.now().millisecondsSinceEpoch}',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.patch(
        '/social/teams/$teamId',
        data: payload,
        cancelToken: token,
      ),
      parse: (data) {
        final payloadData = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payloadData);
      },
    );
  }

  Future<Map<String, dynamic>> deleteTeam(String teamId, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'delete_team_${teamId}_${DateTime.now().millisecondsSinceEpoch}',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.delete(
        '/social/teams/$teamId',
        cancelToken: token,
      ),
      parse: (data) {
        final payloadData = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payloadData is Map) {
          return Map<String, dynamic>.from(payloadData);
        }
        return <String, dynamic>{'id': teamId};
      },
    );
  }

  Future<Map<String, dynamic>> updateTeamMemberRole(String teamId, String athleteId, String role, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'update_team_member_role_${teamId}_${athleteId}_$role',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.patch(
        '/social/teams/$teamId/members/$athleteId/role',
        data: {'role': role},
        cancelToken: token,
      ),
      parse: (data) {
        final payloadData = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payloadData);
      },
    );
  }

  Future<Map<String, dynamic>> leaveTeam(String teamId, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'leave_team_${teamId}_${DateTime.now().millisecondsSinceEpoch}',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.post(
        '/social/teams/$teamId/leave',
        cancelToken: token,
      ),
      parse: (data) {
        final payloadData = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payloadData is Map) {
          return Map<String, dynamic>.from(payloadData);
        }
        return <String, dynamic>{'teamId': teamId};
      },
    );
  }

  Future<List<Map<String, dynamic>>> listSparringInvites({
    String? teamId,
    String? direction,
    String? status,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'sparring_invites_${teamId ?? 'all'}_${direction ?? 'all'}_${status ?? 'all'}',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/sparring-invites',
        queryParameters: {
          if (teamId != null && teamId.isNotEmpty) 'teamId': teamId,
          if (direction != null && direction.isNotEmpty) 'direction': direction,
          if (status != null && status.isNotEmpty) 'status': status,
        },
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }

  Future<Map<String, dynamic>> createSparringInvite(Map<String, dynamic> payload, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'create_sparring_invite_${DateTime.now().millisecondsSinceEpoch}',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.post(
        '/sparring-invites',
        data: payload,
        cancelToken: token,
      ),
      parse: (data) {
        final payloadData = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payloadData);
      },
    );
  }

  Future<Map<String, dynamic>> respondSparringInvite(String inviteId, String action, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'respond_sparring_invite_${inviteId}_$action',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.post(
        '/sparring-invites/$inviteId/respond',
        data: {'action': action},
        cancelToken: token,
      ),
      parse: (data) {
        final payloadData = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payloadData);
      },
    );
  }

  Future<Map<String, dynamic>> cancelSparringInvite(String inviteId, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'cancel_sparring_invite_$inviteId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.post(
        '/sparring-invites/$inviteId/cancel',
        cancelToken: token,
      ),
      parse: (data) {
        final payloadData = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payloadData);
      },
    );
  }

  Future<bool> checkFollowStatus(String followingId, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'follow_status_$followingId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/social/follow-status/$followingId',
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is Map && payload.containsKey('isFollowing')) {
          return payload['isFollowing'] as bool;
        }
        return false;
      },
    );
  }

  Future<Map<String, dynamic>> blockUser(String athleteId, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'block_user_$athleteId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.post(
        '/social/block/$athleteId',
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload);
      },
    );
  }

  Future<Map<String, dynamic>> unblockUser(String athleteId, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'unblock_user_$athleteId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.delete(
        '/social/block/$athleteId',
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload);
      },
    );
  }

  Future<List<Map<String, dynamic>>> getBlockedUsers({CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'blocked_users_list',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/social/blocked',
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }

  // ===========================================================================
  // TEAM-VS-TEAM CHALLENGES (CLUB WARS) — BLOCK 3A/3B ENDPOINTS
  // ===========================================================================

  Map<String, dynamic> _parseChallengeMap(dynamic data) {
    final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
    if (payload is Map) {
      return Map<String, dynamic>.from(payload);
    }
    return <String, dynamic>{};
  }

  List<Map<String, dynamic>> _parseChallengeList(dynamic data) {
    final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
    if (payload is List) {
      return payload.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    return <Map<String, dynamic>>[];
  }

  Future<void> _evictClubWarsCaches({String? challengeId, String? teamIdA, String? teamIdB}) async {
    try {
      if (challengeId != null && challengeId.isNotEmpty) {
        await hiveStorage.evictCache('team_challenge_$challengeId');
      }
      if (teamIdA != null && teamIdA.isNotEmpty) {
        await hiveStorage.evictCache('team_challenges_$teamIdA');
        await hiveStorage.evictCache('team_$teamIdA');
      }
      if (teamIdB != null && teamIdB.isNotEmpty) {
        await hiveStorage.evictCache('team_challenges_$teamIdB');
        await hiveStorage.evictCache('team_$teamIdB');
      }
      await hiveStorage.evictByPrefix('team_challenges_');
      await hiveStorage.evictByPrefix('team_challenge_');
      await hiveStorage.evictByPrefix('explore_teams_');
      await hiveStorage.evictCache('my_teams');
      await hiveStorage.evictCache('referee_club_war_assignments');
      await hiveStorage.evictCache('notifications_list');
    } catch (_) {}
  }

  Future<Map<String, dynamic>> createTeamChallenge(
    Map<String, dynamic> payload, {
    CancelToken? cancelToken,
  }) async {
    final created = await executeRequest(
      cacheKey: 'create_team_challenge_${DateTime.now().millisecondsSinceEpoch}',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/team-challenges',
        data: payload,
        cancelToken: token,
      ),
      parse: _parseChallengeMap,
    );
    await _evictClubWarsCaches(
      challengeId: created['id']?.toString(),
      teamIdA: payload['challengerTeamId']?.toString(),
      teamIdB: payload['opponentTeamId']?.toString(),
    );
    return created;
  }

  Future<List<Map<String, dynamic>>> getTeamChallenges(
    String teamId, {
    String? status,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'team_challenges_${teamId}_${status ?? 'ALL'}',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/team-challenges/team/$teamId',
        queryParameters: {
          if (status != null && status.trim().isNotEmpty) 'status': status.trim(),
        },
        cancelToken: token,
      ),
      parse: _parseChallengeList,
    );
  }

  Future<Map<String, dynamic>> getTeamChallengeById(
    String challengeId, {
    CancelToken? cancelToken,
    bool forceRefresh = false,
  }) async {
    if (forceRefresh) {
      await hiveStorage.evictCache('team_challenge_$challengeId');
    }
    return executeRequest(
      cacheKey: 'team_challenge_$challengeId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/team-challenges/$challengeId',
        cancelToken: token,
      ),
      parse: _parseChallengeMap,
    );
  }

  Future<Map<String, dynamic>> mirrorMatchLineup(
    String challengeId, {
    required List<Map<String, dynamic>> assignments,
    bool acceptProposedSchedule = false,
    CancelToken? cancelToken,
  }) async {
    final updated = await executeRequest(
      cacheKey: 'mirror_match_${challengeId}_${DateTime.now().millisecondsSinceEpoch}',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/team-challenges/$challengeId/mirror-match',
        data: {
          'assignments': assignments,
          'acceptProposedSchedule': acceptProposedSchedule,
        },
        cancelToken: token,
      ),
      parse: _parseChallengeMap,
    );
    await _evictClubWarsCaches(
      challengeId: challengeId,
      teamIdA: updated['challengerTeamId']?.toString(),
      teamIdB: updated['opponentTeamId']?.toString(),
    );
    return updated;
  }

  Future<Map<String, dynamic>> counterEditLineup(
    String challengeId, {
    List<String>? dropBoutIds,
    List<Map<String, dynamic>>? updates,
    List<Map<String, dynamic>>? addBouts,
    String? notes,
    CancelToken? cancelToken,
  }) async {
    final updated = await executeRequest(
      cacheKey: 'counter_edit_${challengeId}_${DateTime.now().millisecondsSinceEpoch}',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/team-challenges/$challengeId/counter-edit',
        data: {
          if (dropBoutIds != null && dropBoutIds.isNotEmpty) 'dropBoutIds': dropBoutIds,
          if (updates != null && updates.isNotEmpty) 'updates': updates,
          if (addBouts != null && addBouts.isNotEmpty) 'addBouts': addBouts,
          if (notes != null) 'notes': notes,
        },
        cancelToken: token,
      ),
      parse: _parseChallengeMap,
    );
    await _evictClubWarsCaches(
      challengeId: challengeId,
      teamIdA: updated['challengerTeamId']?.toString(),
      teamIdB: updated['opponentTeamId']?.toString(),
    );
    return updated;
  }

  Future<Map<String, dynamic>> approveCounterLineup(
    String challengeId, {
    List<Map<String, dynamic>>? assignments,
    CancelToken? cancelToken,
  }) async {
    final updated = await executeRequest(
      cacheKey: 'approve_counter_${challengeId}_${DateTime.now().millisecondsSinceEpoch}',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/team-challenges/$challengeId/approve-counter',
        data: {
          if (assignments != null && assignments.isNotEmpty) 'assignments': assignments,
        },
        cancelToken: token,
      ),
      parse: _parseChallengeMap,
    );
    await _evictClubWarsCaches(
      challengeId: challengeId,
      teamIdA: updated['challengerTeamId']?.toString(),
      teamIdB: updated['opponentTeamId']?.toString(),
    );
    return updated;
  }

  Future<Map<String, dynamic>> updateBoutReadiness(
    String challengeId,
    String boutId,
    String readiness, {
    CancelToken? cancelToken,
  }) async {
    final updated = await executeRequest(
      cacheKey: 'bout_readiness_${challengeId}_${boutId}_$readiness',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.patch(
        '/team-challenges/$challengeId/bouts/$boutId/readiness',
        data: {'readiness': readiness},
        cancelToken: token,
      ),
      parse: _parseChallengeMap,
    );
    await _evictClubWarsCaches(
      challengeId: challengeId,
      teamIdA: updated['challengerTeamId']?.toString(),
      teamIdB: updated['opponentTeamId']?.toString(),
    );
    return updated;
  }

  Future<List<Map<String, dynamic>>> searchCertifiedReferees({
    String? query,
    String? challengeId,
    String? challengerTeamId,
    String? opponentTeamId,
    List<String>? excludeTeamIds,
    CancelToken? cancelToken,
  }) async {
    final q = query?.trim() ?? '';
    return executeRequest(
      cacheKey: 'certified_refs_${q}_${challengeId ?? ''}_${challengerTeamId ?? ''}_${opponentTeamId ?? ''}',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/team-challenges/referees/certified',
        queryParameters: {
          if (q.isNotEmpty) 'q': q,
          if (challengeId != null && challengeId.isNotEmpty) 'challengeId': challengeId,
          if (challengerTeamId != null && challengerTeamId.isNotEmpty)
            'challengerTeamId': challengerTeamId,
          if (opponentTeamId != null && opponentTeamId.isNotEmpty)
            'opponentTeamId': opponentTeamId,
          if (excludeTeamIds != null && excludeTeamIds.isNotEmpty)
            'excludeTeamIds': excludeTeamIds.join(','),
        },
        cancelToken: token,
      ),
      parse: _parseChallengeList,
    );
  }

  Future<Map<String, dynamic>> inviteCertifiedReferee(
    String challengeId,
    String refereeUserId, {
    CancelToken? cancelToken,
  }) async {
    final updated = await executeRequest(
      cacheKey: 'invite_ref_${challengeId}_$refereeUserId',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/team-challenges/$challengeId/referee/invite',
        data: {'refereeUserId': refereeUserId},
        cancelToken: token,
      ),
      parse: _parseChallengeMap,
    );
    await _evictClubWarsCaches(
      challengeId: challengeId,
      teamIdA: updated['challengerTeamId']?.toString(),
      teamIdB: updated['opponentTeamId']?.toString(),
    );
    return updated;
  }

  Future<Map<String, dynamic>> respondToRefereeInvite(
    String challengeId,
    String action, {
    CancelToken? cancelToken,
  }) async {
    final updated = await executeRequest(
      cacheKey: 'respond_ref_${challengeId}_$action',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/team-challenges/$challengeId/referee/respond',
        data: {'action': action.toUpperCase()},
        cancelToken: token,
      ),
      parse: _parseChallengeMap,
    );
    await _evictClubWarsCaches(
      challengeId: challengeId,
      teamIdA: updated['challengerTeamId']?.toString(),
      teamIdB: updated['opponentTeamId']?.toString(),
    );
    return updated;
  }

  Future<Map<String, dynamic>> getRefereeClubWarAssignments({
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'referee_club_war_assignments',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/team-challenges/referee/assignments',
        cancelToken: token,
      ),
      parse: _parseChallengeMap,
    );
  }

  Future<Map<String, dynamic>> proposeTeamChallengeSchedule(
    String challengeId, {
    required String scheduledAt,
    required String venue,
    String? city,
    CancelToken? cancelToken,
  }) async {
    final updated = await executeRequest(
      cacheKey: 'propose_schedule_${challengeId}_${DateTime.now().millisecondsSinceEpoch}',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/team-challenges/$challengeId/schedule/propose',
        data: {
          'scheduledAt': scheduledAt,
          'venue': venue,
          if (city != null && city.trim().isNotEmpty) 'city': city.trim(),
        },
        cancelToken: token,
      ),
      parse: _parseChallengeMap,
    );
    await _evictClubWarsCaches(
      challengeId: challengeId,
      teamIdA: updated['challengerTeamId']?.toString(),
      teamIdB: updated['opponentTeamId']?.toString(),
    );
    return updated;
  }

  Future<Map<String, dynamic>> confirmTeamChallengeSchedule(
    String challengeId, {
    CancelToken? cancelToken,
  }) async {
    final updated = await executeRequest(
      cacheKey: 'confirm_schedule_${challengeId}_${DateTime.now().millisecondsSinceEpoch}',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/team-challenges/$challengeId/schedule/confirm',
        cancelToken: token,
      ),
      parse: _parseChallengeMap,
    );
    await _evictClubWarsCaches(
      challengeId: challengeId,
      teamIdA: updated['challengerTeamId']?.toString(),
      teamIdB: updated['opponentTeamId']?.toString(),
    );
    return updated;
  }

  Future<Map<String, dynamic>> openTeamChallengeCaptainChat(
    String challengeId, {
    String? targetCaptainUserId,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'captain_chat_${challengeId}_${DateTime.now().millisecondsSinceEpoch}',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/team-challenges/$challengeId/captain-chat',
        data: {
          if (targetCaptainUserId != null && targetCaptainUserId.isNotEmpty)
            'targetCaptainUserId': targetCaptainUserId,
        },
        cancelToken: token,
      ),
      parse: _parseChallengeMap,
    );
  }

  Future<Map<String, dynamic>> submitFriendlyScorecard(
    String challengeId,
    List<Map<String, dynamic>> results, {
    CancelToken? cancelToken,
  }) async {
    final updated = await executeRequest(
      cacheKey: 'friendly_scorecard_${challengeId}_${DateTime.now().millisecondsSinceEpoch}',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/team-challenges/$challengeId/friendly-scorecard',
        data: {'results': results},
        cancelToken: token,
      ),
      parse: _parseChallengeMap,
    );
    await _evictClubWarsCaches(
      challengeId: challengeId,
      teamIdA: updated['challengerTeamId']?.toString(),
      teamIdB: updated['opponentTeamId']?.toString(),
    );
    return updated;
  }

  Future<Map<String, dynamic>> confirmFriendlyScorecard(
    String challengeId, {
    CancelToken? cancelToken,
  }) async {
    final updated = await executeRequest(
      cacheKey: 'confirm_friendly_scorecard_${challengeId}_${DateTime.now().millisecondsSinceEpoch}',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/team-challenges/$challengeId/friendly-scorecard/confirm',
        cancelToken: token,
      ),
      parse: _parseChallengeMap,
    );
    await _evictClubWarsCaches(
      challengeId: challengeId,
      teamIdA: updated['challengerTeamId']?.toString(),
      teamIdB: updated['opponentTeamId']?.toString(),
    );
    return updated;
  }

  Future<Map<String, dynamic>> verifyBoutParticipantQr(
    String challengeId,
    String boutId,
    String qrPayload, {
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'verify_bout_qr_${challengeId}_${boutId}_${DateTime.now().millisecondsSinceEpoch}',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/team-challenges/$challengeId/bouts/$boutId/verify-qr',
        data: {'qrPayload': qrPayload},
        cancelToken: token,
      ),
      parse: _parseChallengeMap,
    );
  }

  Future<Map<String, dynamic>> submitOfficialBoutResult(
    String challengeId,
    String boutId, {
    required String winnerId,
    required String scoreLine,
    String submissionMode = 'NORMAL',
    String? overrideReason,
    String? targetMatchId,
    CancelToken? cancelToken,
  }) async {
    final idempotencyKey =
        'idem_clubwar_${challengeId}_${boutId}_${winnerId}_${scoreLine}_${submissionMode}_${DateTime.now().millisecondsSinceEpoch}';
    final updated = await executeRequest(
      cacheKey: 'official_bout_res_${challengeId}_${boutId}_${DateTime.now().millisecondsSinceEpoch}',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/team-challenges/$challengeId/bouts/$boutId/result',
        data: {
          'winnerId': winnerId,
          'scoreLine': scoreLine,
          'submissionMode': submissionMode,
          'idempotencyKey': idempotencyKey,
          if (overrideReason != null && overrideReason.trim().isNotEmpty)
            'overrideReason': overrideReason.trim(),
          if (targetMatchId != null && targetMatchId.isNotEmpty)
            'targetMatchId': targetMatchId,
        },
        cancelToken: token,
      ),
      parse: _parseChallengeMap,
    );
    await _evictClubWarsCaches(
      challengeId: challengeId,
    );
    return updated;
  }

  Future<Map<String, dynamic>> declineTeamChallenge(
    String challengeId, {
    CancelToken? cancelToken,
  }) async {
    final updated = await executeRequest(
      cacheKey: 'decline_team_challenge_$challengeId',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/team-challenges/$challengeId/decline',
        cancelToken: token,
      ),
      parse: _parseChallengeMap,
    );
    await _evictClubWarsCaches(
      challengeId: challengeId,
      teamIdA: updated['challengerTeamId']?.toString(),
      teamIdB: updated['opponentTeamId']?.toString(),
    );
    return updated;
  }

  Future<Map<String, dynamic>> cancelTeamChallenge(
    String challengeId, {
    CancelToken? cancelToken,
  }) async {
    final updated = await executeRequest(
      cacheKey: 'cancel_team_challenge_$challengeId',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/team-challenges/$challengeId/cancel',
        cancelToken: token,
      ),
      parse: _parseChallengeMap,
    );
    await _evictClubWarsCaches(
      challengeId: challengeId,
      teamIdA: updated['challengerTeamId']?.toString(),
      teamIdB: updated['opponentTeamId']?.toString(),
    );
    return updated;
  }
}

class CommunityRepository extends BaseRepository {
  CommunityRepository({required super.dioClient, required super.hiveStorage});

  Future<List<Map<String, dynamic>>> getFeed({int? limit, String? cursor, CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'community_feed_${limit ?? 20}_${cursor ?? "none"}',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/community/feed',
        queryParameters: {
          if (limit != null) 'limit': limit,
          if (cursor != null) 'cursor': cursor,
        },
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) {
            final map = Map<String, dynamic>.from(e);
            map['likedByViewer'] = map['likedByViewer'] as bool? ?? false;
            return map;
          }).toList();
        }
        return [];
      },
    );
  }

  Future<Map<String, dynamic>> likePost(String postId, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'like_post_$postId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.post(
        '/community/posts/$postId/like',
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload);
      },
    );
  }

  Future<Map<String, dynamic>> unlikePost(String postId, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'unlike_post_$postId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.delete(
        '/community/posts/$postId/like',
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload);
      },
    );
  }

  Future<Map<String, dynamic>> addComment(String postId, String body, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'add_comment_${postId}_${DateTime.now().millisecondsSinceEpoch}',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.post(
        '/community/posts/$postId/comments',
        data: {'body': body},
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload);
      },
    );
  }

  Future<List<Map<String, dynamic>>> getComments(String postId, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'post_comments_$postId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/community/posts/$postId/comments',
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }

  Future<Map<String, dynamic>> deletePost(String postId, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'delete_post_$postId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.delete(
        '/community/posts/$postId',
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload);
      },
    );
  }

  Future<Map<String, dynamic>> submitLink(
    String externalUrl,
    String? category,
    String? caption, {
    String? exerciseType,
    double? weightKg,
    int? reps,
    String? matchId,
    bool isTrainingLogEntry = false,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'community_submit_link_${DateTime.now().millisecondsSinceEpoch}',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.post(
        '/community/links',
        data: {
          'externalUrl': externalUrl,
          if (category != null) 'category': category,
          if (caption != null) 'caption': caption,
          if (exerciseType != null) 'exerciseType': exerciseType,
          if (weightKg != null) 'weightKg': weightKg,
          if (reps != null) 'reps': reps,
          if (matchId != null) 'matchId': matchId,
          if (isTrainingLogEntry) 'isTrainingLogEntry': true,
        },
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload);
      },
    );
  }
}

class VenueRepository extends BaseRepository {
  VenueRepository({required super.dioClient, required super.hiveStorage});

  Future<List<Map<String, dynamic>>> getVenues({String? city, String? province, CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'venues_${city ?? ''}_${province ?? ''}',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/venues',
        queryParameters: {
          if (city != null && city.isNotEmpty) 'city': city,
          if (province != null && province.isNotEmpty) 'province': province,
        },
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }

  Future<Map<String, dynamic>> getVenueById(String id, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'venue_detail_$id',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/venues/$id',
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload);
      },
    );
  }

  Future<Map<String, dynamic>> submitVenue({
    required String name,
    required String city,
    required String province,
    required String address,
    String? contactInfo,
    String? description,
    String? logoUrl,
    double? latitude,
    double? longitude,
    CancelToken? cancelToken,
  }) async {
    final body = <String, dynamic>{
      'name': name,
      'city': city,
      'province': province,
      'address': address,
      if (contactInfo != null) 'contactInfo': contactInfo,
      if (description != null) 'description': description,
      if (logoUrl != null) 'logoUrl': logoUrl,
      if (latitude != null) 'latitude': latitude,
      if (longitude != null) 'longitude': longitude,
    };
    try {
      return await executeRequest(
        cacheKey: 'submit_venue_${DateTime.now().millisecondsSinceEpoch}',
        cancelToken: cancelToken,
        isMutation: true,
        request: (token) => dioClient.dio.post(
          '/venues',
          data: body,
          cancelToken: token,
        ),
        parse: (data) {
          final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
          return Map<String, dynamic>.from(payload);
        },
      );
    } on OfflineException {
      final queued = await hiveStorage.enqueueAction(
        actionType: 'CREATE_VENUE',
        endpoint: '/venues',
        method: 'POST',
        payload: body,
      );
      return <String, dynamic>{
        'id': queued['id'],
        ...body,
        'queuedOffline': true,
      };
    }
  }
}

class NominationRepository extends BaseRepository {
  NominationRepository({required super.dioClient, required super.hiveStorage});

  Future<List<Map<String, dynamic>>> getOwnNominations({CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'my_nominations_${DateTime.now().millisecondsSinceEpoch ~/ 10000}',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/nominations/mine',
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }

  Future<Map<String, dynamic>> submitNomination({
    required String nomineeName,
    required String city,
    required String province,
    String? nomineeContact,
    String? notes,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'submit_nomination_${DateTime.now().millisecondsSinceEpoch}',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.post(
        '/nominations',
        data: {
          'nomineeName': nomineeName,
          'city': city,
          'province': province,
          if (nomineeContact != null) 'nomineeContact': nomineeContact,
          if (notes != null) 'notes': notes,
        },
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload);
      },
    );
  }

  Future<Map<String, dynamic>> nominateTalent(String nomineeName, String notes, {CancelToken? cancelToken}) {
    return submitNomination(
      nomineeName: nomineeName,
      city: '',
      province: '',
      notes: notes,
      cancelToken: cancelToken,
    );
  }
}

class InformalEventRepository extends BaseRepository {
  InformalEventRepository({required super.dioClient, required super.hiveStorage});

  Future<List<Map<String, dynamic>>> getEvents({
    String? city,
    String? startDate,
    String? endDate,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'informal_events_${city ?? ''}_${startDate ?? ''}_${endDate ?? ''}',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/informal-events',
        queryParameters: {
          if (city != null && city.isNotEmpty) 'city': city,
          if (startDate != null && startDate.isNotEmpty) 'startDate': startDate,
          if (endDate != null && endDate.isNotEmpty) 'endDate': endDate,
        },
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }

  Future<Map<String, dynamic>> getEventById(String id, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'informal_event_detail_$id',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/informal-events/$id',
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload);
      },
    );
  }

  Future<Map<String, dynamic>> createEvent({
    required String title,
    required String description,
    required String city,
    String? province,
    required String scheduledAt,
    int? maxParticipants,
    bool isPublic = true,
    double? latitude,
    double? longitude,
    CancelToken? cancelToken,
  }) async {
    final body = <String, dynamic>{
      'title': title,
      'description': description,
      'city': city,
      if (province != null) 'province': province,
      'scheduledAt': scheduledAt,
      if (maxParticipants != null) 'maxParticipants': maxParticipants,
      'isPublic': isPublic,
      if (latitude != null) 'latitude': latitude,
      if (longitude != null) 'longitude': longitude,
    };
    try {
      return await executeRequest(
        cacheKey: 'create_informal_event_${DateTime.now().millisecondsSinceEpoch}',
        cancelToken: cancelToken,
        isMutation: true,
        request: (token) => dioClient.dio.post(
          '/informal-events',
          data: body,
          cancelToken: token,
        ),
        parse: (data) {
          final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
          return Map<String, dynamic>.from(payload);
        },
      );
    } on OfflineException {
      final queued = await hiveStorage.enqueueAction(
        actionType: 'CREATE_INFORMAL_EVENT',
        endpoint: '/informal-events',
        method: 'POST',
        payload: body,
      );
      return <String, dynamic>{
        'id': queued['id'],
        ...body,
        'queuedOffline': true,
      };
    }
  }

  Future<Map<String, dynamic>> joinEvent(String id, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'join_informal_event_${id}_${DateTime.now().millisecondsSinceEpoch}',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/informal-events/$id/join',
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload);
      },
    );
  }

  Future<void> leaveEvent(String id, {CancelToken? cancelToken}) async {
    await dioClient.dio.delete(
      '/informal-events/$id/leave',
      cancelToken: cancelToken,
    );
  }

  Future<void> deleteEvent(String id, {CancelToken? cancelToken}) async {
    await dioClient.dio.delete(
      '/informal-events/$id',
      cancelToken: cancelToken,
    );
  }
}

class SupportRepository extends BaseRepository {
  SupportRepository({required super.dioClient, required super.hiveStorage});

  Future<List<Map<String, dynamic>>> listTickets({
    String? status,
    String? category,
    String? priority,
    String? assignedAgentId,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'support_tickets_${status ?? 'all'}_${category ?? 'all'}_${priority ?? 'all'}_${assignedAgentId ?? 'all'}',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/support/tickets',
        queryParameters: {
          if (status != null && status.isNotEmpty) 'status': status,
          if (category != null && category.isNotEmpty) 'category': category,
          if (priority != null && priority.isNotEmpty) 'priority': priority,
          if (assignedAgentId != null && assignedAgentId.isNotEmpty) 'assignedAgentId': assignedAgentId,
        },
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        if (payload is List) {
          return payload.map((e) => Map<String, dynamic>.from(e)).toList();
        }
        return [];
      },
    );
  }

  Future<Map<String, dynamic>> getTicket(String ticketId, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'support_ticket_$ticketId',
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/support/tickets/$ticketId',
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload);
      },
    );
  }

  Future<Map<String, dynamic>> createTicket({
    required String subject,
    required String description,
    String category = 'GENERAL',
    String priority = 'MEDIUM',
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'create_support_ticket_${DateTime.now().millisecondsSinceEpoch}',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/support/tickets',
        data: {
          'subject': subject,
          'description': description,
          'category': category,
          'priority': priority,
        },
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload);
      },
    );
  }

  Future<Map<String, dynamic>> assignTicket(String ticketId, String assignedAgentId, {CancelToken? cancelToken}) async {
    return executeRequest(
      cacheKey: 'assign_support_ticket_${ticketId}_$assignedAgentId',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/support/tickets/$ticketId/assign',
        data: {
          'agentId': assignedAgentId,
          'assignedAgentId': assignedAgentId,
        },
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload);
      },
    );
  }

  Future<Map<String, dynamic>> updateTicketStatus(
    String ticketId,
    String status, {
    String? resolutionNotes,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'update_support_ticket_status_${ticketId}_$status',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.patch(
        '/support/tickets/$ticketId/status',
        data: {
          'status': status,
          if (resolutionNotes != null && resolutionNotes.trim().isNotEmpty)
            'resolutionNotes': resolutionNotes.trim(),
        },
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload);
      },
    );
  }

  Future<Map<String, dynamic>> addTicketMessage(
    String ticketId,
    String content, {
    bool isInternal = false,
    CancelToken? cancelToken,
  }) async {
    return executeRequest(
      cacheKey: 'add_support_ticket_msg_${ticketId}_${DateTime.now().millisecondsSinceEpoch}',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/support/tickets/$ticketId/messages',
        data: {
          'message': content,
          'content': content,
          'isInternal': isInternal,
        },
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
        return Map<String, dynamic>.from(payload);
      },
    );
  }
}

class OrganizationRepository extends BaseRepository {
  OrganizationRepository({required super.dioClient, required super.hiveStorage});

  static const List<Map<String, dynamic>> canonicalOrganizations = <Map<String, dynamic>>[];

  static bool isLegacyMockOrganization(Map<String, dynamic> o) {
    final slug = (o['slug'] ?? '').toString().toLowerCase();
    final id = (o['id'] ?? '').toString().toLowerCase();
    return slug == 'king-of-the-table' ||
        id == 'org_kott_arena';
  }

  String? _currentSessionUserId() {
    try {
      final sessionUser = hiveStorage.getCachedData('auth_session_user');
      if (sessionUser is Map) {
        final id = (sessionUser['id'] ?? sessionUser['userId'])?.toString().trim();
        if (id != null && id.isNotEmpty) return id;
      }
    } catch (_) {}
    return null;
  }

  List<Map<String, dynamic>> _mergeWithLocalOrganizations(List<Map<String, dynamic>> remoteOrSeed) {
    List<Map<String, dynamic>> localList = <Map<String, dynamic>>[];
    final currentUserId = _currentSessionUserId();
    try {
      final localRaw = hiveStorage.getCachedData('local_created_organizations');
      if (localRaw is List) {
        localList = localRaw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .where((org) {
              if (isLegacyMockOrganization(org)) return false;
              final ownerId = (org['ownerUserId'] ?? org['createdById'] ?? org['organizerId'])?.toString().trim();
              if (ownerId == null || ownerId.isEmpty) return true;
              return currentUserId != null && ownerId == currentUserId;
            })
            .toList();
      }
    } catch (_) {}

    final merged = <String, Map<String, dynamic>>{};
    for (final org in remoteOrSeed) {
      if (isLegacyMockOrganization(org)) continue;
      final id = (org['id'] ?? org['slug'] ?? '').toString();
      if (id.isNotEmpty) {
        merged[id] = {...?merged[id], ...org};
      }
    }
    for (final org in localList) {
      if (isLegacyMockOrganization(org)) continue;
      final id = (org['id'] ?? org['slug'] ?? '').toString();
      if (id.isNotEmpty) {
        merged[id] = {...?merged[id], ...org};
      }
    }
    return merged.values.toList();
  }

  Future<List<Map<String, dynamic>>> getFeaturedOrganizations({
    CancelToken? cancelToken,
  }) async {
    try {
      final list = await executeRequest(
        cacheKey: 'organizations_featured',
        cancelToken: cancelToken,
        maxRetries: 1,
        request: (token) => dioClient.dio.get('/organizations/featured', cancelToken: token),
        parse: (data) {
          final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
          if (payload is List) {
            return payload.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
          }
          return <Map<String, dynamic>>[];
        },
      );
      return _mergeWithLocalOrganizations(list);
    } catch (_) {
      return _mergeWithLocalOrganizations(const []);
    }
  }

  Future<List<Map<String, dynamic>>> getOrganizations({
    String? country,
    String? province,
    String? status,
    String? search,
    CancelToken? cancelToken,
  }) async {
    List<Map<String, dynamic>> all;
    try {
      final remote = await executeRequest(
        cacheKey: 'organizations_list_${country ?? ''}_${province ?? ''}_${status ?? ''}_${search ?? ''}',
        cancelToken: cancelToken,
        maxRetries: 1,
        request: (token) => dioClient.dio.get(
          '/organizations',
          queryParameters: {
            if (country != null && country.isNotEmpty) 'country': country,
            if (province != null && province.isNotEmpty) 'province': province,
            if (status != null && status.isNotEmpty) 'status': status,
            if (search != null && search.isNotEmpty) 'search': search,
          },
          cancelToken: token,
        ),
        parse: (data) {
          final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
          if (payload is List) {
            return payload.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
          }
          return <Map<String, dynamic>>[];
        },
      );
      all = _mergeWithLocalOrganizations(remote);
    } catch (_) {
      all = _mergeWithLocalOrganizations(const []);
    }

    return all.where((org) {
      if (country != null &&
          country.isNotEmpty &&
          org['country']?.toString().toUpperCase() != country.toUpperCase()) {
        return false;
      }
      if (status != null &&
          status.isNotEmpty &&
          org['status']?.toString().toUpperCase() != status.toUpperCase()) {
        return false;
      }
      if (search != null && search.trim().isNotEmpty) {
        final q = search.trim().toLowerCase();
        final name = (org['name'] ?? '').toString().toLowerCase();
        final city = (org['city'] ?? '').toString().toLowerCase();
        final promoter = (org['promoterName'] ?? '').toString().toLowerCase();
        if (!name.contains(q) && !city.contains(q) && !promoter.contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  Future<Map<String, dynamic>> getOrganizationById(
    String id, {
    CancelToken? cancelToken,
  }) async {
    try {
      final remote = await executeRequest(
        cacheKey: 'organization_detail_$id',
        cancelToken: cancelToken,
        maxRetries: 1,
        request: (token) => dioClient.dio.get('/organizations/$id', cancelToken: token),
        parse: (data) {
          final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
          return Map<String, dynamic>.from(payload as Map);
        },
      );
      return remote;
    } catch (_) {
      final all = _mergeWithLocalOrganizations(const []);
      final found = all.where(
        (o) => o['id']?.toString() == id || o['slug']?.toString() == id,
      ).firstOrNull;
      if (found != null) {
        return Map<String, dynamic>.from(found);
      }
      return <String, dynamic>{};
    }
  }

  Future<List<Map<String, dynamic>>> getOrganizationEvents(
    String id, {
    CancelToken? cancelToken,
  }) async {
    try {
      final remote = await executeRequest(
        cacheKey: 'organization_events_$id',
        cancelToken: cancelToken,
        maxRetries: 1,
        request: (token) => dioClient.dio.get('/organizations/$id/events', cancelToken: token),
        parse: (data) {
          final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
          if (payload is List) {
            return payload.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
          }
          return <Map<String, dynamic>>[];
        },
      );
      return remote;
    } catch (_) {
      return <Map<String, dynamic>>[];
    }
  }

  Future<List<Map<String, dynamic>>> getOrganizationChampions(
    String id, {
    CancelToken? cancelToken,
  }) async {
    try {
      final remote = await executeRequest(
        cacheKey: 'organization_champions_$id',
        cancelToken: cancelToken,
        maxRetries: 1,
        request: (token) => dioClient.dio.get('/organizations/$id/champions', cancelToken: token),
        parse: (data) {
          final payload = (data is Map && data.containsKey('data')) ? data['data'] : data;
          if (payload is List) {
            return payload.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
          }
          return <Map<String, dynamic>>[];
        },
      );
      return remote;
    } catch (_) {
      return <Map<String, dynamic>>[];
    }
  }

  Future<Map<String, dynamic>> createOrganization(
    Map<String, dynamic> payload, {
    CancelToken? cancelToken,
  }) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final id = payload['id']?.toString() ?? 'org_${DateTime.now().millisecondsSinceEpoch}';
    final name = (payload['name'] ?? 'Sanctioning Organization').toString().trim();
    final slug = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-|-$'), '');

    final currentUserId = _currentSessionUserId();
    final localOrg = <String, dynamic>{
      'id': id,
      'slug': slug,
      'status': 'PENDING',
      'featured': true,
      'foundedYear': DateTime.now().year,
      'activeEventsCount': 0,
      'totalEventsHosted': 0,
      'sanctionedBeltsCount': 0,
      'certifiedRefereesCount': 1,
      'createdAt': nowIso,
      if (currentUserId != null && currentUserId.isNotEmpty) 'ownerUserId': currentUserId,
      ...payload,
    };

    // Persist locally immediately so UI reflects submission right away
    final existing = hiveStorage.getCachedData('local_created_organizations');
    final list = existing is List
        ? existing.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        : <Map<String, dynamic>>[];
    list.insert(0, localOrg);
    await hiveStorage.cacheData('local_created_organizations', list);

    try {
      final response = await dioClient.dio.post(
        '/organizations',
        data: localOrg,
        cancelToken: cancelToken,
      );
      final data = response.data;
      final inner = (data is Map && data.containsKey('organization'))
          ? data['organization']
          : ((data is Map && data.containsKey('data')) ? data['data'] : data);
      final plainCode = (data is Map ? (data['plainAccessCode'] ?? data['accessCode']) : null)?.toString();
      if (inner is Map) {
        final res = {...localOrg, ...Map<String, dynamic>.from(inner)};
        if (plainCode != null && plainCode.isNotEmpty) {
          res['plainAccessCode'] = plainCode;
          res['accessCode'] = plainCode;
        }
        await hiveStorage.evictCache('organizations_list____');
        return res;
      }
    } catch (_) {}

    return localOrg;
  }

  Future<Map<String, dynamic>> updateOrganization(
    String id,
    Map<String, dynamic> updates, {
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await dioClient.dio.put(
        '/organizations/$id',
        data: updates,
        cancelToken: cancelToken,
      );
      final data = response.data;
      final inner = (data is Map && data.containsKey('data')) ? data['data'] : data;
      if (inner is Map) {
        return Map<String, dynamic>.from(inner);
      }
    } catch (_) {}
    return {'id': id, ...updates};
  }

  Future<Map<String, dynamic>> verifyAccessCode({
    required String organizationId,
    required String accessCode,
  }) async {
    try {
      final response = await dioClient.dio.post(
        '/organizations/verify-access',
        data: {
          'organizationId': organizationId,
          'accessCode': accessCode,
        },
      );
      return Map<String, dynamic>.from(response.data);
    } catch (e) {
      // Local fallback for offline testing with custom/locally created organizations
      final all = _mergeWithLocalOrganizations(const []);
      final localOrg = all.where(
        (o) =>
            (o['id'] == organizationId || o['slug'] == organizationId) &&
            (o['accessCode']?.toString().toUpperCase() == accessCode.trim().toUpperCase() ||
             o['code']?.toString().toUpperCase() == accessCode.trim().toUpperCase()),
      ).firstOrNull;
      if (localOrg != null) {
        return {
          'success': true,
          'token': 'local_org_token_${DateTime.now().millisecondsSinceEpoch}',
          'organization': {
            'id': localOrg['id'],
            'name': localOrg['name'],
            'slug': localOrg['slug'],
            'status': localOrg['status'] ?? 'APPROVED',
            'isOnboarded': localOrg['isOnboarded'] ?? false,
          },
        };
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> completeOnboarding({
    required String organizationId,
    required Map<String, dynamic> data,
    required String? token,
  }) async {
    try {
      final response = await dioClient.dio.post(
        '/organizations/$organizationId/onboard',
        data: data,
        options: Options(
          headers: {
            if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
          },
        ),
      );
      final payload = response.data;
      if (payload is Map && payload.containsKey('organization')) {
        return Map<String, dynamic>.from(payload['organization']);
      }
      return Map<String, dynamic>.from(payload);
    } on DioException {
      rethrow;
    } catch (e) {
      rethrow;
    }
  }

  /// PATCH /organizations/:id — Organizer-owned profile update.
  Future<Map<String, dynamic>> updateOrganizationProfile({
    required String organizationId,
    required Map<String, dynamic> data,
    required String? token,
  }) async {
    final response = await dioClient.dio.patch(
      '/organizations/$organizationId',
      data: data,
      options: _orgAuthOptions(token),
    );
    final payload = response.data;
    if (payload is Map && payload['organization'] is Map) {
      return Map<String, dynamic>.from(payload['organization'] as Map);
    }
    return _extractMap(payload);
  }

  /// POST /organizations/:id/logo — Uploads real logo via verified storage pipeline.
  Future<Map<String, dynamic>> uploadOrganizationLogo({
    required String organizationId,
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
    required String? token,
  }) async {
    final base64Data = base64Encode(bytes);
    final response = await dioClient.dio.post(
      '/organizations/$organizationId/logo',
      data: {
        'fileName': fileName,
        'mimeType': mimeType,
        'base64Data': base64Data,
      },
      options: _orgAuthOptions(token),
    );
    final payload = response.data;
    if (payload is Map && payload['organization'] is Map) {
      return Map<String, dynamic>.from(payload['organization'] as Map);
    }
    return _extractMap(payload);
  }

  /// DELETE /organizations/:id/logo — Removes uploaded logo and cleans up storage.
  Future<Map<String, dynamic>> removeOrganizationLogo({
    required String organizationId,
    required String? token,
  }) async {
    final response = await dioClient.dio.delete(
      '/organizations/$organizationId/logo',
      options: _orgAuthOptions(token),
    );
    final payload = response.data;
    if (payload is Map && payload['organization'] is Map) {
      return Map<String, dynamic>.from(payload['organization'] as Map);
    }
    return _extractMap(payload);
  }

  Options? _orgAuthOptions(String? token) {
    if (token == null || token.trim().isEmpty) return null;
    return Options(headers: {'Authorization': 'Bearer ${token.trim()}'});
  }

  List<Map<String, dynamic>> _extractList(dynamic payload) {
    final raw = (payload is Map && payload.containsKey('data')) ? payload['data'] : payload;
    if (raw is List) {
      return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    return <Map<String, dynamic>>[];
  }

  Map<String, dynamic> _extractMap(dynamic payload) {
    final raw = (payload is Map && payload.containsKey('data')) ? payload['data'] : payload;
    if (raw is Map) {
      return Map<String, dynamic>.from(raw);
    }
    return <String, dynamic>{};
  }

  /// GET /organizations/:orgId/certifications/requests
  Future<List<Map<String, dynamic>>> getCertificationRequests(
    String orgId, {
    String? status,
    String? token,
    CancelToken? cancelToken,
  }) async {
    final response = await dioClient.dio.get(
      '/organizations/$orgId/certifications/requests',
      queryParameters: {
        if (status != null && status.trim().isNotEmpty) 'status': status.trim(),
      },
      options: _orgAuthOptions(token),
      cancelToken: cancelToken,
    );
    return _extractList(response.data);
  }

  /// POST /organizations/:orgId/certifications/requests/:requestId/review
  Future<Map<String, dynamic>> reviewCertificationRequest(
    String orgId,
    String requestId, {
    required String decision,
    String? certificationLevel,
    String? reviewNotes,
    String? token,
    CancelToken? cancelToken,
  }) async {
    final response = await dioClient.dio.post(
      '/organizations/$orgId/certifications/requests/$requestId/review',
      data: {
        'decision': decision,
        if (certificationLevel != null && certificationLevel.trim().isNotEmpty)
          'certificationLevel': certificationLevel.trim(),
        if (reviewNotes != null && reviewNotes.trim().isNotEmpty)
          'reviewNotes': reviewNotes.trim(),
      },
      options: _orgAuthOptions(token),
      cancelToken: cancelToken,
    );
    return _extractMap(response.data);
  }

  /// GET /organizations/:orgId/certifications/athletes/search?q=...
  Future<List<Map<String, dynamic>>> searchAthletesForCertification(
    String orgId, {
    String query = '',
    int limit = 25,
    String? token,
    CancelToken? cancelToken,
  }) async {
    final response = await dioClient.dio.get(
      '/organizations/$orgId/certifications/athletes/search',
      queryParameters: {
        'q': query.trim(),
        'limit': limit,
      },
      options: _orgAuthOptions(token),
      cancelToken: cancelToken,
    );
    return _extractList(response.data);
  }

  /// POST /organizations/:orgId/certifications/grant
  Future<Map<String, dynamic>> grantOfficialCertification(
    String orgId, {
    String? athleteId,
    String? userId,
    required String certificationLevel,
    String? notes,
    String? token,
    CancelToken? cancelToken,
  }) async {
    final response = await dioClient.dio.post(
      '/organizations/$orgId/certifications/grant',
      data: {
        if (athleteId != null && athleteId.trim().isNotEmpty) 'athleteId': athleteId.trim(),
        if (userId != null && userId.trim().isNotEmpty) 'userId': userId.trim(),
        'certificationLevel': certificationLevel.trim(),
        if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      },
      options: _orgAuthOptions(token),
      cancelToken: cancelToken,
    );
    return _extractMap(response.data);
  }

  /// GET /organizations/:orgId/certifications
  Future<List<Map<String, dynamic>>> getOrganizationCertifications(
    String orgId, {
    String? status,
    String? token,
    CancelToken? cancelToken,
  }) async {
    final response = await dioClient.dio.get(
      '/organizations/$orgId/certifications',
      queryParameters: {
        if (status != null && status.trim().isNotEmpty) 'status': status.trim(),
      },
      options: _orgAuthOptions(token),
      cancelToken: cancelToken,
    );
    return _extractList(response.data);
  }

  /// PATCH /organizations/:orgId/certifications/:certId/revoke
  Future<Map<String, dynamic>> revokeOrganizationCertification(
    String orgId,
    String certId, {
    String? reason,
    String? token,
    CancelToken? cancelToken,
  }) async {
    final response = await dioClient.dio.patch(
      '/organizations/$orgId/certifications/$certId/revoke',
      data: {
        if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
      },
      options: _orgAuthOptions(token),
      cancelToken: cancelToken,
    );
    return _extractMap(response.data);
  }

  /// GET /organizations/:id/officials (public safe list of active certified officials)
  Future<List<Map<String, dynamic>>> getPublicOrganizationOfficials(
    String orgIdOrSlug, {
    CancelToken? cancelToken,
  }) async {
    try {
      final response = await dioClient.dio.get(
        '/organizations/$orgIdOrSlug/officials',
        cancelToken: cancelToken,
      );
      return _extractList(response.data);
    } catch (_) {
      return <Map<String, dynamic>>[];
    }
  }
}

class RadarRepository extends BaseRepository {
  RadarRepository({required super.dioClient, required super.hiveStorage});

  Future<Map<String, dynamic>> getNearby({
    required double north,
    required double south,
    required double east,
    required double west,
    String? pinType,
    String? weightClass,
    String? armPreference,
    int? limit,
    CancelToken? cancelToken,
  }) async {
    final cacheKey =
        'radar_nearby_${north.toStringAsFixed(2)}_${south.toStringAsFixed(2)}_${east.toStringAsFixed(2)}_${west.toStringAsFixed(2)}_${pinType ?? 'ALL'}';
    return executeRequest(
      cacheKey: cacheKey,
      cancelToken: cancelToken,
      request: (token) => dioClient.dio.get(
        '/radar/nearby',
        queryParameters: {
          'north': north,
          'south': south,
          'east': east,
          'west': west,
          if (pinType != null && pinType.trim().isNotEmpty) 'pinType': pinType.trim().toUpperCase(),
          if (weightClass != null && weightClass.trim().isNotEmpty) 'weightClass': weightClass.trim(),
          if (armPreference != null && armPreference.trim().isNotEmpty)
            'armPreference': armPreference.trim().toUpperCase(),
          if (limit != null) 'limit': limit,
        },
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data['data'] is Map) ? data['data'] : data;
        return Map<String, dynamic>.from(payload as Map);
      },
    );
  }

  Future<Map<String, dynamic>> createBeacon({
    required String beaconType,
    required String title,
    required double latitude,
    required double longitude,
    String? weightClass,
    String? armPreference,
    int? durationHours,
    String? expiresAt,
    CancelToken? cancelToken,
  }) async {
    final body = <String, dynamic>{
      'beaconType': beaconType.trim().toUpperCase(),
      'title': title.trim(),
      'latitude': latitude,
      'longitude': longitude,
      if (weightClass != null && weightClass.trim().isNotEmpty) 'weightClass': weightClass.trim(),
      if (armPreference != null && armPreference.trim().isNotEmpty)
        'armPreference': armPreference.trim().toUpperCase(),
      if (durationHours != null) 'durationHours': durationHours,
      if (expiresAt != null && expiresAt.trim().isNotEmpty) 'expiresAt': expiresAt.trim(),
    };
    return executeRequest(
      cacheKey: 'radar_create_beacon_${DateTime.now().millisecondsSinceEpoch}',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.post(
        '/radar/beacons',
        data: body,
        cancelToken: token,
      ),
      parse: (data) {
        final payload = (data is Map && data['data'] is Map) ? data['data'] : data;
        return Map<String, dynamic>.from(payload as Map);
      },
    );
  }

  Future<void> deleteBeacon(String beaconId, {CancelToken? cancelToken}) async {
    await executeRequest(
      cacheKey: 'radar_delete_beacon_$beaconId',
      cancelToken: cancelToken,
      isMutation: true,
      request: (token) => dioClient.dio.delete(
        '/radar/beacons/$beaconId',
        cancelToken: token,
      ),
      parse: (data) => data,
    );
  }
}




