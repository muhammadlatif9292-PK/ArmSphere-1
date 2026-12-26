// lib/features/verification/providers/verification_provider.dart
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/dependency_providers.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/verification_models.dart';
import '../services/app_install_id_service.dart';

/// Structured backend error returned by verification endpoints.
class VerificationApiException implements Exception {
  final int? statusCode;
  final String message;
  final String? code;
  final Map<String, dynamic>? details;

  const VerificationApiException({
    this.statusCode,
    required this.message,
    this.code,
    this.details,
  });

  @override
  String toString() => message;

  static VerificationApiException fromDio(Object error) {
    if (error is VerificationApiException) return error;
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map) {
        final msg = (data['detail'] ??
                data['message'] ??
                data['title'] ??
                error.message ??
                'Verification request failed.')
            .toString();
        return VerificationApiException(
          statusCode: error.response?.statusCode,
          message: msg,
          code: data['code']?.toString(),
          details: data['details'] is Map
              ? Map<String, dynamic>.from(data['details'] as Map)
              : null,
        );
      }
      return VerificationApiException(
        statusCode: error.response?.statusCode,
        message: error.message ?? 'Network error while contacting ArmSphere verification service.',
      );
    }
    return VerificationApiException(message: error.toString());
  }
}

class PhoneOtpChallengeResponse {
  final String challengeId;
  final String maskedPhoneNumber;
  final DateTime expiresAt;
  final int resendCooldownSeconds;
  final int maxAttempts;

  const PhoneOtpChallengeResponse({
    required this.challengeId,
    required this.maskedPhoneNumber,
    required this.expiresAt,
    required this.resendCooldownSeconds,
    required this.maxAttempts,
  });

  factory PhoneOtpChallengeResponse.fromJson(Map<String, dynamic> json) {
    return PhoneOtpChallengeResponse(
      challengeId: json['challengeId']?.toString() ?? '',
      maskedPhoneNumber: json['maskedPhoneNumber']?.toString() ?? '',
      expiresAt: DateTime.tryParse(json['expiresAt']?.toString() ?? '') ??
          DateTime.now().add(const Duration(minutes: 5)),
      resendCooldownSeconds: (json['resendCooldownSeconds'] as num?)?.toInt() ?? 60,
      maxAttempts: (json['maxAttempts'] as num?)?.toInt() ?? 5,
    );
  }
}

class VerificationRepository {
  final Dio _dio;
  final AppInstallIdService _installIdService;

  VerificationRepository({
    required Dio dio,
    required AppInstallIdService installIdService,
  })  : _dio = dio,
        _installIdService = installIdService;

  Future<Map<String, dynamic>> getPrivacyPolicy() async {
    try {
      final res = await _dio.get('/verification/privacy-policy');
      final body = res.data;
      if (body is Map && body['data'] is Map) {
        return Map<String, dynamic>.from(body['data'] as Map);
      }
      return const <String, dynamic>{};
    } catch (e) {
      throw VerificationApiException.fromDio(e);
    }
  }

  Future<VerificationStatusSummary> getMyStatus() async {
    try {
      final res = await _dio.get('/verification/status');
      final body = res.data;
      if (body is Map && body['data'] is Map) {
        return VerificationStatusSummary.fromJson(
          Map<String, dynamic>.from(body['data'] as Map),
        );
      }
      return VerificationStatusSummary.unverified();
    } catch (e) {
      throw VerificationApiException.fromDio(e);
    }
  }

  Future<PhoneOtpChallengeResponse> requestPhoneOtp({
    required String phoneNumber,
    String purpose = 'VERIFY_PHONE',
  }) async {
    try {
      final installId = await _installIdService.getOrCreateInstallId();
      final res = await _dio.post(
        '/verification/phone/request-otp',
        data: <String, dynamic>{
          'phoneNumber': phoneNumber,
          'purpose': purpose,
          'installId': installId,
          'platform': _installIdService.currentPlatformLabel(),
        },
      );
      final data = res.data is Map && res.data['data'] is Map
          ? Map<String, dynamic>.from(res.data['data'] as Map)
          : <String, dynamic>{};
      return PhoneOtpChallengeResponse.fromJson(data);
    } catch (e) {
      throw VerificationApiException.fromDio(e);
    }
  }

  Future<Map<String, dynamic>> verifyPhoneOtp({
    required String challengeId,
    required String phoneNumber,
    required String otpCode,
  }) async {
    try {
      final installId = await _installIdService.getOrCreateInstallId();
      final res = await _dio.post(
        '/verification/phone/verify-otp',
        data: <String, dynamic>{
          'challengeId': challengeId,
          'phoneNumber': phoneNumber,
          'otpCode': otpCode,
          'installId': installId,
          'platform': _installIdService.currentPlatformLabel(),
        },
      );
      return res.data is Map && res.data['data'] is Map
          ? Map<String, dynamic>.from(res.data['data'] as Map)
          : <String, dynamic>{};
    } catch (e) {
      throw VerificationApiException.fromDio(e);
    }
  }

  Future<void> releaseVerifiedPhone({String? reason}) async {
    try {
      await _dio.post(
        '/verification/phone/release',
        data: <String, dynamic>{
          if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
        },
      );
    } catch (e) {
      throw VerificationApiException.fromDio(e);
    }
  }

  Future<Map<String, dynamic>> submitIdentityVerification({
    required String cnicNumber,
    required String fullLegalName,
    required String dateOfBirthIso,
    required String cnicFrontImageBase64,
    required String cnicFrontMimeType,
    required String selfieImageBase64,
    required String selfieMimeType,
    required bool privacyConsentAccepted,
    Map<String, dynamic>? ocrExtracted,
  }) async {
    try {
      final res = await _dio.post(
        '/verification/identity/submit',
        data: <String, dynamic>{
          'cnicNumber': cnicNumber,
          'fullLegalName': fullLegalName,
          'dateOfBirth': dateOfBirthIso,
          'cnicFrontImageBase64': cnicFrontImageBase64,
          'cnicFrontMimeType': cnicFrontMimeType,
          'selfieImageBase64': selfieImageBase64,
          'selfieMimeType': selfieMimeType,
          'privacyConsentAccepted': privacyConsentAccepted,
          if (ocrExtracted != null) 'ocrExtracted': ocrExtracted,
        },
      );
      return res.data is Map && res.data['data'] is Map
          ? Map<String, dynamic>.from(res.data['data'] as Map)
          : <String, dynamic>{};
    } catch (e) {
      throw VerificationApiException.fromDio(e);
    }
  }

  Future<List<AdminIdentitySubmission>> listAdminQueue({
    String? status,
    String? search,
  }) async {
    try {
      final res = await _dio.get(
        '/verification/admin/queue',
        queryParameters: <String, dynamic>{
          if (status != null && status.isNotEmpty) 'status': status,
          if (search != null && search.isNotEmpty) 'search': search,
        },
      );
      final list = res.data is Map && res.data['data'] is List
          ? res.data['data'] as List
          : const <dynamic>[];
      return list
          .whereType<Map>()
          .map((e) => AdminIdentitySubmission.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (e) {
      throw VerificationApiException.fromDio(e);
    }
  }

  Future<AdminIdentitySubmissionDetail> getAdminSubmissionDetail(
    String submissionId,
  ) async {
    try {
      final res = await _dio.get('/verification/admin/submissions/$submissionId');
      final data = res.data is Map && res.data['data'] is Map
          ? Map<String, dynamic>.from(res.data['data'] as Map)
          : <String, dynamic>{};
      return AdminIdentitySubmissionDetail.fromJson(data);
    } catch (e) {
      throw VerificationApiException.fromDio(e);
    }
  }

  Future<FaceVideoUploadSlot> requestFaceVideoUploadSlot({
    required String mimeType,
    required int sizeBytes,
  }) async {
    try {
      final res = await _dio.post(
        '/verification/face-video/upload-slot',
        data: <String, dynamic>{
          'mimeType': mimeType,
          'sizeBytes': sizeBytes,
        },
      );
      final data = res.data is Map && res.data['data'] is Map
          ? Map<String, dynamic>.from(res.data['data'] as Map)
          : <String, dynamic>{};
      return FaceVideoUploadSlot.fromJson(data);
    } catch (e) {
      throw VerificationApiException.fromDio(e);
    }
  }

  /// Uploads raw face-video bytes straight to private Backblaze B2 via
  /// presigned HTTP PUT (natively supported by Backblaze B2 S3 API) using a
  /// fresh unauthenticated Dio instance so auth tokens are never sent to B2.
  Future<void> uploadFaceVideoToSignedSlot({
    required FaceVideoUploadSlot slot,
    required Uint8List bytes,
    required String mimeType,
    void Function(double progress)? onProgress,
  }) async {
    try {
      final uploadDio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 30),
          sendTimeout: const Duration(seconds: 90),
          receiveTimeout: const Duration(seconds: 30),
        ),
      );
      final headers = <String, dynamic>{
        'Content-Type': mimeType,
        ...slot.headers,
        if (!kIsWeb) Headers.contentLengthHeader: bytes.length,
      };
      await uploadDio.put<void>(
        slot.uploadUrl,
        data: Stream.fromIterable(<List<int>>[bytes]),
        options: Options(
          headers: headers,
          contentType: mimeType,
        ),
        onSendProgress: (sent, total) {
          final denom = total > 0 ? total : bytes.length;
          if (denom > 0 && onProgress != null) {
            onProgress((sent / denom).clamp(0.0, 1.0));
          }
        },
      );
    } catch (e) {
      throw VerificationApiException.fromDio(e);
    }
  }

  Future<Map<String, dynamic>> submitFaceVideoVerification({
    required String documentId,
    required String fileKey,
    required String mimeType,
    required int sizeBytes,
    required String uploadToken,
    String? sha256Hash,
    required bool privacyConsentAccepted,
  }) async {
    try {
      final res = await _dio.post(
        '/verification/face-video/submit',
        data: <String, dynamic>{
          'documentId': documentId,
          'fileKey': fileKey,
          'mimeType': mimeType,
          'sizeBytes': sizeBytes,
          'uploadToken': uploadToken,
          if (sha256Hash != null && sha256Hash.isNotEmpty)
            'sha256Hash': sha256Hash,
          'privacyConsentAccepted': privacyConsentAccepted,
        },
      );
      return res.data is Map && res.data['data'] is Map
          ? Map<String, dynamic>.from(res.data['data'] as Map)
          : <String, dynamic>{};
    } catch (e) {
      throw VerificationApiException.fromDio(e);
    }
  }

  Future<ApprovedFaceVideoBackupManifest>
      exportApprovedFaceVideosManifest() async {
    try {
      final res = await _dio.get(
        '/verification/admin/approved-videos/export-manifest',
      );
      final data = res.data is Map && res.data['data'] is Map
          ? Map<String, dynamic>.from(res.data['data'] as Map)
          : <String, dynamic>{};
      return ApprovedFaceVideoBackupManifest.fromJson(data);
    } catch (e) {
      throw VerificationApiException.fromDio(e);
    }
  }

  Future<Map<String, dynamic>> purgeBackedUpFaceVideos({
    required List<String> documentIds,
    required bool confirmDownloaded,
  }) async {
    try {
      final res = await _dio.post(
        '/verification/admin/approved-videos/purge',
        data: <String, dynamic>{
          'documentIds': documentIds,
          'confirmDownloaded': confirmDownloaded,
        },
      );
      return res.data is Map && res.data['data'] is Map
          ? Map<String, dynamic>.from(res.data['data'] as Map)
          : <String, dynamic>{};
    } catch (e) {
      throw VerificationApiException.fromDio(e);
    }
  }

  Future<Map<String, dynamic>> reviewAdminSubmission({
    required String submissionId,
    required String decision, // APPROVE | REJECT | REQUEST_RESUBMISSION
    String? reason,
    List<String>? requestedFields,
    int? expectedReviewVersion,
    bool overrideDecision = false,
  }) async {
    try {
      final res = await _dio.post(
        '/verification/admin/submissions/$submissionId/review',
        data: <String, dynamic>{
          'decision': decision,
          if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
          if (requestedFields != null && requestedFields.isNotEmpty)
            'requestedFields': requestedFields,
          if (expectedReviewVersion != null)
            'expectedReviewVersion': expectedReviewVersion,
          if (overrideDecision) 'overrideDecision': true,
        },
      );
      return res.data is Map && res.data['data'] is Map
          ? Map<String, dynamic>.from(res.data['data'] as Map)
          : <String, dynamic>{};
    } catch (e) {
      throw VerificationApiException.fromDio(e);
    }
  }
}

final verificationRepositoryProvider = Provider<VerificationRepository>((ref) {
  final dio = ref.watch(dioClientProvider).dio;
  final installIdService = ref.watch(appInstallIdServiceProvider);
  return VerificationRepository(dio: dio, installIdService: installIdService);
});

/// Live verification status for the currently authenticated user.
final verificationStatusProvider =
    FutureProvider<VerificationStatusSummary>((ref) async {
  final authState = ref.watch(authProvider);
  if (authState.status != AuthStatus.authenticated) {
    return VerificationStatusSummary.unverified();
  }
  return ref.read(verificationRepositoryProvider).getMyStatus();
});

/// Preserves an official event/tournament route when an unverified athlete is
/// redirected to complete verification, so they can return cleanly after approval.
final pendingVerificationReturnRouteProvider = StateProvider<String?>((ref) => null);

class AdminIdentityQueueFilter {
  final String status;
  final String search;

  const AdminIdentityQueueFilter({
    this.status = 'PENDING_REVIEW',
    this.search = '',
  });

  @override
  bool operator ==(Object other) =>
      other is AdminIdentityQueueFilter &&
      other.status == status &&
      other.search == search;

  @override
  int get hashCode => Object.hash(status, search);
}

final adminIdentityQueueProvider = FutureProvider.family<
    List<AdminIdentitySubmission>, AdminIdentityQueueFilter>((ref, filter) async {
  return ref.read(verificationRepositoryProvider).listAdminQueue(
        status: filter.status,
        search: filter.search,
      );
});
