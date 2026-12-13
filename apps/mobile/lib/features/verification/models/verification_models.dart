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
        phoneVerificationStatus: PhoneVerificationStatus.unverified,
        identityVerificationStatus: IdentityVerificationStatus.unverified,
        officialEventEligible: false,
      );

  factory VerificationStatusSummary.fromJson(Map<String, dynamic> json) {
    DateTime? parseDt(dynamic v) =>
        v == null ? null : DateTime.tryParse(v.toString());

    final phone = PhoneVerificationStatus.fromApi(json['phoneVerificationStatus']);
    final identity = IdentityVerificationStatus.fromApi(
      json['identityVerificationStatus'] ?? json['verificationStatus'],
    );
    final eligible = json['officialEventEligible'] == true ||
        (phone == PhoneVerificationStatus.verified &&
            identity == IdentityVerificationStatus.verified);

    return VerificationStatusSummary(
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
  final bool hasCnicImage;
  final bool hasSelfieImage;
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
  final int? cnicExpiresInSeconds;
  final int? selfieExpiresInSeconds;
  final String? imagesPurgeReason;

  const AdminIdentitySubmissionDetail({
    required this.summary,
    this.cnicImageUrl,
    this.selfieImageUrl,
    this.cnicExpiresInSeconds,
    this.selfieExpiresInSeconds,
    this.imagesPurgeReason,
  });

  factory AdminIdentitySubmissionDetail.fromJson(Map<String, dynamic> json) {
    final cnicObj = json['cnicImage'] is Map ? json['cnicImage'] as Map : null;
    final selfieObj =
        json['selfieImage'] is Map ? json['selfieImage'] as Map : null;
    return AdminIdentitySubmissionDetail(
      summary: AdminIdentitySubmission.fromJson({
        ...json,
        'hasCnicImage': cnicObj != null && cnicObj['signedUrl'] != null,
        'hasSelfieImage': selfieObj != null && selfieObj['signedUrl'] != null,
      }),
      cnicImageUrl: cnicObj?['signedUrl']?.toString(),
      selfieImageUrl: selfieObj?['signedUrl']?.toString(),
      cnicExpiresInSeconds: (cnicObj?['expiresInSeconds'] as num?)?.toInt(),
      selfieExpiresInSeconds: (selfieObj?['expiresInSeconds'] as num?)?.toInt(),
      imagesPurgeReason: json['imagesPurgeReason']?.toString(),
    );
  }
}
