// lib/features/verification/models/verification_models.dart

/// Explicit Tier 1 phone ownership status (never collapsed into a single `verified` boolean).
enum PhoneVerificationStatus {
  unverified,
  verified;

  static PhoneVerificationStatus fromApi(dynamic raw) {
    final s = (raw ?? 'UNVERIFIED').toString().trim().toUpperCase();
    return s == 'VERIFIED'
        ? PhoneVerificationStatus.verified
        : PhoneVerificationStatus.unverified;
  }

  String get apiValue =>
      this == PhoneVerificationStatus.verified ? 'VERIFIED' : 'UNVERIFIED';

  String get displayLabel =>
      this == PhoneVerificationStatus.verified ? 'WhatsApp Verified' : 'Phone Unverified';
}

/// Explicit Tier 2 athlete identity review status.
enum IdentityVerificationStatus {
  unverified,
  pendingReview,
  verified,
  rejected,
  needsResubmission;

  static IdentityVerificationStatus fromApi(dynamic raw) {
    final s = (raw ?? 'UNVERIFIED').toString().trim().toUpperCase();
    switch (s) {
      case 'VERIFIED':
        return IdentityVerificationStatus.verified;
      case 'PENDING':
      case 'PENDING_REVIEW':
        return IdentityVerificationStatus.pendingReview;
      case 'REJECTED':
      case 'SUSPENDED':
        return IdentityVerificationStatus.rejected;
      case 'NEEDS_RESUBMISSION':
        return IdentityVerificationStatus.needsResubmission;
      default:
        return IdentityVerificationStatus.unverified;
    }
  }

  String get apiValue {
    switch (this) {
      case IdentityVerificationStatus.unverified:
        return 'UNVERIFIED';
      case IdentityVerificationStatus.pendingReview:
        return 'PENDING_REVIEW';
      case IdentityVerificationStatus.verified:
        return 'VERIFIED';
      case IdentityVerificationStatus.rejected:
        return 'REJECTED';
      case IdentityVerificationStatus.needsResubmission:
        return 'NEEDS_RESUBMISSION';
    }
  }

  String get displayLabel {
    switch (this) {
      case IdentityVerificationStatus.unverified:
        return 'Identity Unverified';
      case IdentityVerificationStatus.pendingReview:
        return 'Pending Admin Review';
      case IdentityVerificationStatus.verified:
        return 'Identity Verified';
      case IdentityVerificationStatus.rejected:
        return 'Identity Rejected';
      case IdentityVerificationStatus.needsResubmission:
        return 'Resubmission Required';
    }
  }
}

/// Normalizes Pakistani mobile inputs (`03XXXXXXXXX`, `+923XXXXXXXXX`,
/// `00923XXXXXXXXX`, `923XXXXXXXXX`, with spaces/dashes) to E.164 `+923XXXXXXXXX`.
/// Returns `null` if the input is not a valid Pakistani mobile number.
String? normalizePakistaniPhone(String rawInput) {
  final cleaned = rawInput.trim().replaceAll(RegExp(r'[\s\-().]'), '');
  if (cleaned.isEmpty) return null;

  String normalized = cleaned;
  if (normalized.startsWith('0092')) {
    normalized = '+92${normalized.substring(4)}';
  } else if (normalized.startsWith('+92')) {
    // Keep as-is
  } else if (normalized.startsWith('92') && normalized.length == 12) {
    normalized = '+$normalized';
  } else if (normalized.startsWith('03') && normalized.length == 11) {
    normalized = '+92${normalized.substring(1)}';
  } else if (normalized.startsWith('3') && normalized.length == 10) {
    normalized = '+92$normalized';
  }

  final validRegex = RegExp(r'^\+923\d{9}$');
  return validRegex.hasMatch(normalized) ? normalized : null;
}

/// Normalizes a Pakistani CNIC to 13 digits and rejects structurally invalid sequences.
/// Returns `null` if invalid.
String? normalizePakistaniCnic(String rawInput) {
  final digits = rawInput.replaceAll(RegExp(r'[\s\-]'), '');
  if (!RegExp(r'^\d{13}$').hasMatch(digits)) return null;
  if (digits.startsWith('0')) return null;
  if (RegExp(r'^(\d)\1{12}$').hasMatch(digits)) return null;
  return digits;
}

/// Formats 13 CNIC digits as `XXXXX-XXXXXXX-X`.
String formatCnicDashed(String digits13) {
  final d = digits13.replaceAll(RegExp(r'\D'), '');
  if (d.length != 13) return digits13;
  return '${d.substring(0, 5)}-${d.substring(5, 12)}-${d.substring(12)}';
}

/// Result of attempting on-device OCR extraction from a Pakistani CNIC front image.
/// Always editable by the athlete; never constitutes government/NADRA authentication.
class CnicOcrParseResult {
  final String? cnicDigits13;
  final String? fullName;
  final DateTime? dateOfBirth;
  final bool manualFallbackUsed;
  final String? note;

  const CnicOcrParseResult({
    this.cnicDigits13,
    this.fullName,
    this.dateOfBirth,
    this.manualFallbackUsed = false,
    this.note,
  });

  bool get hasAnyField =>
      (cnicDigits13 != null && cnicDigits13!.isNotEmpty) ||
      (fullName != null && fullName!.isNotEmpty) ||
      dateOfBirth != null;
}

/// Pure parser for Pakistani CNIC OCR raw text (supports dashed/undashed 13-digit
/// CNIC numbers, DD.MM.YYYY / DD/MM/YYYY / DD-MM-YYYY birth dates, and Name lines).
CnicOcrParseResult parseCnicOcrText(String rawText) {
  final text = rawText.trim();
  if (text.isEmpty) {
    return const CnicOcrParseResult(
      manualFallbackUsed: true,
      note: 'Could not read text automatically. Please enter your CNIC details manually.',
    );
  }

  // 1. Extract CNIC number (XXXXX-XXXXXXX-X or 13 digits)
  String? cnicDigits;
  final dashedMatch = RegExp(r'\b([1-9]\d{4})[\-\s]?(\d{7})[\-\s]?(\d)\b').firstMatch(text);
  if (dashedMatch != null) {
    final candidate = '${dashedMatch.group(1)}${dashedMatch.group(2)}${dashedMatch.group(3)}';
    cnicDigits = normalizePakistaniCnic(candidate);
  }

  // 2. Extract Date of Birth (prefer earliest plausible birth year 1930-2016)
  DateTime? dob;
  final dateMatches = RegExp(r'\b(\d{2})[./\-](\d{2})[./\-](19\d{2}|20[0-1]\d)\b')
      .allMatches(text);
  for (final m in dateMatches) {
    final day = int.tryParse(m.group(1) ?? '');
    final month = int.tryParse(m.group(2) ?? '');
    final year = int.tryParse(m.group(3) ?? '');
    if (day != null &&
        month != null &&
        year != null &&
        month >= 1 &&
        month <= 12 &&
        day >= 1 &&
        day <= 31) {
      final parsed = DateTime(year, month, day);
      if (dob == null || parsed.isBefore(dob)) {
        dob = parsed;
      }
    }
  }

  // 3. Extract Name line after "Name" label
  String? extractedName;
  final lines = text
      .split(RegExp(r'[\r\n]+'))
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();
  for (int i = 0; i < lines.length; i++) {
    final lower = lines[i].toLowerCase();
    if (lower == 'name' || lower == 'name:' || lower.startsWith('name ')) {
      final inline = lines[i].replaceFirst(RegExp(r'^name[:\s]*', caseSensitive: false), '').trim();
      final candidate = inline.isNotEmpty
          ? inline
          : (i + 1 < lines.length ? lines[i + 1] : '');
      if (candidate.length >= 3 &&
          !candidate.toLowerCase().contains('father') &&
          !RegExp(r'\d').hasMatch(candidate)) {
        extractedName = candidate;
        break;
      }
    }
  }

  final anyFound = cnicDigits != null || extractedName != null || dob != null;
  return CnicOcrParseResult(
    cnicDigits13: cnicDigits,
    fullName: extractedName,
    dateOfBirth: dob,
    manualFallbackUsed: !anyFound,
    note: anyFound
        ? 'OCR pre-filled detected fields. Carefully review and edit any errors before submitting.'
        : 'OCR could not extract CNIC fields clearly. Please enter your details manually.',
  );
}

/// Complete verification status summary fetched from `GET /verification/status`.
class VerificationStatusSummary {
  final bool phoneVerificationRequired;
  final bool cnicRequired;
  final bool faceVideoVerificationEnabled;
  final String verificationMode;
  final String effectiveIdentityMethod;
  final PhoneVerificationStatus phoneVerificationStatus;
  final String? maskedPhoneNumber;
  final DateTime? phoneVerifiedAt;
  final IdentityVerificationStatus identityVerificationStatus;
  final bool officialEventEligible;
  final String? submissionId;
  final String? maskedCnic;
  final String? submittedFullName;
  final DateTime? submittedDateOfBirth;
  final bool nameDiscrepancyFlag;
  final String? rejectionReason;
  final List<String> resubmissionRequestedFields;
  final DateTime? submittedAt;
  final DateTime? reviewedAt;
  final DateTime? imagesPurgedAt;
  final bool whatsAppProviderConfigured;
  final String? privacyPolicyVersion;

  const VerificationStatusSummary({
    this.phoneVerificationRequired = false,
    this.cnicRequired = false,
    this.faceVideoVerificationEnabled = true,
    this.verificationMode = 'FACE_VIDEO_ONLY',
    this.effectiveIdentityMethod = 'FACE_VIDEO',
    required this.phoneVerificationStatus,
    this.maskedPhoneNumber,
    this.phoneVerifiedAt,
    required this.identityVerificationStatus,
    required this.officialEventEligible,
    this.submissionId,
    this.maskedCnic,
    this.submittedFullName,
    this.submittedDateOfBirth,
    this.nameDiscrepancyFlag = false,
    this.rejectionReason,
    this.resubmissionRequestedFields = const [],
    this.submittedAt,
    this.reviewedAt,
    this.imagesPurgedAt,
    this.whatsAppProviderConfigured = false,
    this.privacyPolicyVersion,
  });

  factory VerificationStatusSummary.unverified() => const VerificationStatusSummary(
        phoneVerificationRequired: false,
        cnicRequired: false,
        faceVideoVerificationEnabled: true,
        verificationMode: 'FACE_VIDEO_ONLY',
        effectiveIdentityMethod: 'FACE_VIDEO',
        phoneVerificationStatus: PhoneVerificationStatus.unverified,
        identityVerificationStatus: IdentityVerificationStatus.unverified,
        officialEventEligible: false,
      );

  factory VerificationStatusSummary.fromJson(Map<String, dynamic> json) {
    DateTime? parseDt(dynamic v) =>
        v == null ? null : DateTime.tryParse(v.toString());

    final phoneRequired = json['phoneVerificationRequired'] == true;
    final cnicRequired = json['cnicRequired'] == true;
    final faceVideoEnabled = json['faceVideoVerificationEnabled'] != false;
    final phone = PhoneVerificationStatus.fromApi(json['phoneVerificationStatus']);
    final identity = IdentityVerificationStatus.fromApi(
      json['identityVerificationStatus'] ?? json['verificationStatus'],
    );
    final eligible = json['officialEventEligible'] == true ||
        ((!phoneRequired || phone == PhoneVerificationStatus.verified) &&
            identity == IdentityVerificationStatus.verified);

    return VerificationStatusSummary(
      phoneVerificationRequired: phoneRequired,
      cnicRequired: cnicRequired,
      faceVideoVerificationEnabled: faceVideoEnabled,
      verificationMode: json['verificationMode']?.toString() ??
          (!phoneRequired && !cnicRequired
              ? 'FACE_VIDEO_ONLY'
              : 'LEGACY_MULTI_TIER'),
      effectiveIdentityMethod: json['effectiveIdentityMethod']?.toString() ??
          (!cnicRequired && faceVideoEnabled
              ? 'FACE_VIDEO'
              : 'CNIC_AND_SELFIE'),
      phoneVerificationStatus: phone,
      maskedPhoneNumber: json['maskedPhoneNumber']?.toString(),
      phoneVerifiedAt: parseDt(json['phoneVerifiedAt']),
      identityVerificationStatus: identity,
      officialEventEligible: eligible,
      submissionId: json['submissionId']?.toString(),
      maskedCnic: json['maskedCnic']?.toString(),
      submittedFullName: json['submittedFullName']?.toString(),
      submittedDateOfBirth: parseDt(json['submittedDateOfBirth']),
      nameDiscrepancyFlag: json['nameDiscrepancyFlag'] == true,
      rejectionReason: json['rejectionReason']?.toString(),
      resubmissionRequestedFields: (json['resubmissionRequestedFields'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      submittedAt: parseDt(json['submittedAt']),
      reviewedAt: parseDt(json['reviewedAt']),
      imagesPurgedAt: parseDt(json['imagesPurgedAt']),
      whatsAppProviderConfigured: json['whatsAppProviderConfigured'] == true,
      privacyPolicyVersion: json['privacyPolicyVersion']?.toString(),
    );
  }

  /// True when legacy WhatsApp OTP and CNIC are disconnected and athletes only
  /// record a short live face video for Admin review.
  bool get isFaceVideoOnlyMode =>
      !phoneVerificationRequired && !cnicRequired && faceVideoVerificationEnabled;

  /// Tier 1 (Pakistani WhatsApp phone) verification is complete.
  bool get isTier1Verified =>
      phoneVerificationStatus == PhoneVerificationStatus.verified;

  /// Tier 2 (identity document) verification is complete.
  bool get isTier2Verified =>
      identityVerificationStatus == IdentityVerificationStatus.verified;

  /// Tier 2 submission is awaiting admin review.
  bool get isTier2Pending =>
      identityVerificationStatus == IdentityVerificationStatus.pendingReview;
}

/// Summary row in the Admin Identity Review Queue.
class AdminIdentitySubmission {
  final String submissionId;
  final String athleteUserId;
  final String? athleteProfileId;
  final String applicantDisplayName;
  final String? applicantEmail;
  final String? province;
  final String? city;
  final String? weightClass;
  final PhoneVerificationStatus phoneVerificationStatus;
  final String? maskedPhoneNumber;
  final IdentityVerificationStatus identityVerificationStatus;
  final String? maskedCnic;
  final String? submittedFullName;
  final String? profileNameSnapshot;
  final bool nameDiscrepancyFlag;
  final DateTime? submittedDateOfBirth;
  final int? currentAgeYears;
  final List<String> duplicateCandidateIds;
  final String verificationMethod;
  final bool hasCnicImage;
  final bool hasSelfieImage;
  final bool hasFaceVideo;
  final String? faceVideoDocumentId;
  final String? faceVideoFilename;
  final int? faceVideoSizeBytes;
  final bool faceVideoPurged;
  final DateTime? imagesPurgedAt;
  final DateTime? submittedAt;
  final DateTime? reviewedAt;
  final String? rejectionReason;
  final List<String> resubmissionRequestedFields;
  final int reviewVersion;

  const AdminIdentitySubmission({
    required this.submissionId,
    required this.athleteUserId,
    this.athleteProfileId,
    required this.applicantDisplayName,
    this.applicantEmail,
    this.province,
    this.city,
    this.weightClass,
    this.verificationMethod = 'FACE_VIDEO',
    required this.phoneVerificationStatus,
    this.maskedPhoneNumber,
    required this.identityVerificationStatus,
    this.maskedCnic,
    this.submittedFullName,
    this.profileNameSnapshot,
    this.nameDiscrepancyFlag = false,
    this.submittedDateOfBirth,
    this.currentAgeYears,
    this.duplicateCandidateIds = const [],
    this.hasCnicImage = false,
    this.hasSelfieImage = false,
    this.hasFaceVideo = false,
    this.faceVideoDocumentId,
    this.faceVideoFilename,
    this.faceVideoSizeBytes,
    this.faceVideoPurged = false,
    this.imagesPurgedAt,
    this.submittedAt,
    this.reviewedAt,
    this.rejectionReason,
    this.resubmissionRequestedFields = const [],
    this.reviewVersion = 0,
  });

  factory AdminIdentitySubmission.fromJson(Map<String, dynamic> json) {
    DateTime? parseDt(dynamic v) =>
        v == null ? null : DateTime.tryParse(v.toString());

    return AdminIdentitySubmission(
      submissionId: json['submissionId']?.toString() ?? '',
      athleteUserId: json['athleteUserId']?.toString() ?? '',
      athleteProfileId: json['athleteProfileId']?.toString(),
      applicantDisplayName: json['applicantDisplayName']?.toString() ?? 'Athlete',
      applicantEmail: json['applicantEmail']?.toString(),
      province: json['province']?.toString(),
      city: json['city']?.toString(),
      weightClass: json['weightClass']?.toString(),
      verificationMethod: json['verificationMethod']?.toString() ??
          (json['hasFaceVideo'] == true || json['faceVideoFilename'] != null
              ? 'FACE_VIDEO'
              : 'CNIC_AND_SELFIE'),
      phoneVerificationStatus:
          PhoneVerificationStatus.fromApi(json['phoneVerificationStatus']),
      maskedPhoneNumber: json['maskedPhoneNumber']?.toString(),
      identityVerificationStatus:
          IdentityVerificationStatus.fromApi(json['identityVerificationStatus']),
      maskedCnic: json['maskedCnic']?.toString(),
      submittedFullName: json['submittedFullName']?.toString(),
      profileNameSnapshot: json['profileNameSnapshot']?.toString(),
      nameDiscrepancyFlag: json['nameDiscrepancyFlag'] == true,
      submittedDateOfBirth: parseDt(json['submittedDateOfBirth']),
      currentAgeYears: (json['currentAgeYears'] as num?)?.toInt(),
      duplicateCandidateIds: (json['duplicateCandidateIds'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      hasCnicImage: json['hasCnicImage'] == true,
      hasSelfieImage: json['hasSelfieImage'] == true,
      hasFaceVideo: json['hasFaceVideo'] == true,
      faceVideoDocumentId: json['faceVideoDocumentId']?.toString(),
      faceVideoFilename: json['faceVideoFilename']?.toString(),
      faceVideoSizeBytes: (json['faceVideoSizeBytes'] as num?)?.toInt(),
      faceVideoPurged: json['faceVideoPurged'] == true,
      imagesPurgedAt: parseDt(json['imagesPurgedAt']),
      submittedAt: parseDt(json['submittedAt']),
      reviewedAt: parseDt(json['reviewedAt']),
      rejectionReason: json['rejectionReason']?.toString(),
      resubmissionRequestedFields: (json['resubmissionRequestedFields'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      reviewVersion: (json['reviewVersion'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Full detail payload for Admin review including short-lived signed private URLs.
class AdminIdentitySubmissionDetail {
  final AdminIdentitySubmission summary;
  final String? cnicImageUrl;
  final String? selfieImageUrl;
  final String? faceVideoUrl;
  final String? faceVideoFilename;
  final String? faceVideoMimeType;
  final int? faceVideoSizeBytes;
  final bool faceVideoPurged;
  final int? cnicExpiresInSeconds;
  final int? selfieExpiresInSeconds;
  final int? faceVideoExpiresInSeconds;
  final String? imagesPurgeReason;

  const AdminIdentitySubmissionDetail({
    required this.summary,
    this.cnicImageUrl,
    this.selfieImageUrl,
    this.faceVideoUrl,
    this.faceVideoFilename,
    this.faceVideoMimeType,
    this.faceVideoSizeBytes,
    this.faceVideoPurged = false,
    this.cnicExpiresInSeconds,
    this.selfieExpiresInSeconds,
    this.faceVideoExpiresInSeconds,
    this.imagesPurgeReason,
  });

  factory AdminIdentitySubmissionDetail.fromJson(Map<String, dynamic> json) {
    final cnicObj = json['cnicImage'] is Map ? json['cnicImage'] as Map : null;
    final selfieObj =
        json['selfieImage'] is Map ? json['selfieImage'] as Map : null;
    final videoObj =
        json['faceVideo'] is Map ? json['faceVideo'] as Map : null;
    return AdminIdentitySubmissionDetail(
      summary: AdminIdentitySubmission.fromJson({
        ...json,
        'hasCnicImage': cnicObj != null && cnicObj['signedUrl'] != null,
        'hasSelfieImage': selfieObj != null && selfieObj['signedUrl'] != null,
        'hasFaceVideo': videoObj != null && videoObj['signedUrl'] != null,
      }),
      cnicImageUrl: cnicObj?['signedUrl']?.toString(),
      selfieImageUrl: selfieObj?['signedUrl']?.toString(),
      faceVideoUrl: videoObj?['signedUrl']?.toString(),
      faceVideoFilename: videoObj?['filename']?.toString() ??
          json['faceVideoFilename']?.toString(),
      faceVideoMimeType: videoObj?['mimeType']?.toString(),
      faceVideoSizeBytes: (videoObj?['sizeBytes'] as num?)?.toInt(),
      faceVideoPurged: json['faceVideoPurged'] == true,
      cnicExpiresInSeconds: (cnicObj?['expiresInSeconds'] as num?)?.toInt(),
      selfieExpiresInSeconds: (selfieObj?['expiresInSeconds'] as num?)?.toInt(),
      faceVideoExpiresInSeconds:
          (videoObj?['expiresInSeconds'] as num?)?.toInt(),
      imagesPurgeReason: json['imagesPurgeReason']?.toString(),
    );
  }
}

/// Direct-to-B2 presigned PUT upload slot for athlete face-video verification.
class FaceVideoUploadSlot {
  final String documentId;
  final String fileKey;
  final String filename;
  final String method;
  final String uploadUrl;
  final String uploadToken;
  final Map<String, String> headers;
  final Map<String, String> formData;
  final int maxSizeBytes;
  final int expiresInSeconds;

  const FaceVideoUploadSlot({
    required this.documentId,
    required this.fileKey,
    required this.filename,
    this.method = 'PUT',
    required this.uploadUrl,
    this.uploadToken = '',
    this.headers = const <String, String>{},
    this.formData = const <String, String>{},
    required this.maxSizeBytes,
    required this.expiresInSeconds,
  });

  factory FaceVideoUploadSlot.fromJson(Map<String, dynamic> json) {
    final rawForm = json['formData'] is Map ? json['formData'] as Map : const {};
    final rawHeaders =
        json['headers'] is Map ? json['headers'] as Map : const {};
    return FaceVideoUploadSlot(
      documentId: json['documentId']?.toString() ?? '',
      fileKey: json['fileKey']?.toString() ?? '',
      filename: json['filename']?.toString() ?? 'face-verification.mp4',
      method: json['method']?.toString() ?? 'PUT',
      uploadUrl: json['uploadUrl']?.toString() ?? '',
      uploadToken: json['uploadToken']?.toString() ?? '',
      headers: rawHeaders.map((k, v) => MapEntry(k.toString(), v.toString())),
      formData: rawForm.map((k, v) => MapEntry(k.toString(), v.toString())),
      maxSizeBytes: (json['maxSizeBytes'] as num?)?.toInt() ?? 25 * 1024 * 1024,
      expiresInSeconds: (json['expiresInSeconds'] as num?)?.toInt() ?? 600,
    );
  }
}

class ApprovedFaceVideoBackupItem {
  final String submissionId;
  final String documentId;
  final String athleteUserId;
  final String athleteName;
  final String? province;
  final String recommendedFilename;
  final int sizeBytes;
  final String sha256Hash;
  final String downloadUrl;

  const ApprovedFaceVideoBackupItem({
    required this.submissionId,
    required this.documentId,
    required this.athleteUserId,
    required this.athleteName,
    this.province,
    required this.recommendedFilename,
    required this.sizeBytes,
    required this.sha256Hash,
    required this.downloadUrl,
  });

  factory ApprovedFaceVideoBackupItem.fromJson(Map<String, dynamic> json) {
    return ApprovedFaceVideoBackupItem(
      submissionId: json['submissionId']?.toString() ?? '',
      documentId: json['documentId']?.toString() ?? '',
      athleteUserId: json['athleteUserId']?.toString() ?? '',
      athleteName: json['athleteName']?.toString() ?? 'Athlete',
      province: json['province']?.toString(),
      recommendedFilename:
          json['recommendedFilename']?.toString() ?? 'athlete.mp4',
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      sha256Hash: json['sha256Hash']?.toString() ?? '',
      downloadUrl: json['downloadUrl']?.toString() ?? '',
    );
  }
}

class ApprovedFaceVideoBackupManifest {
  final int count;
  final int totalSizeBytes;
  final List<ApprovedFaceVideoBackupItem> items;
  final String powershellBackupScript;

  const ApprovedFaceVideoBackupManifest({
    required this.count,
    required this.totalSizeBytes,
    required this.items,
    required this.powershellBackupScript,
  });

  factory ApprovedFaceVideoBackupManifest.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'] is List ? json['items'] as List : const [];
    return ApprovedFaceVideoBackupManifest(
      count: (json['count'] as num?)?.toInt() ?? 0,
      totalSizeBytes: (json['totalSizeBytes'] as num?)?.toInt() ?? 0,
      items: rawItems
          .whereType<Map>()
          .map((e) =>
              ApprovedFaceVideoBackupItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      powershellBackupScript:
          json['powershellBackupScript']?.toString() ?? '',
    );
  }
}
