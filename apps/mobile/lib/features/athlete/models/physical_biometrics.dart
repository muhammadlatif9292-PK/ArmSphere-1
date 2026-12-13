import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/dependency_providers.dart';
import '../../../core/storage/hive_storage.dart';

/// User display unit preference.
/// Canonical storage in PostgreSQL & API is ALWAYS metric (`cm` for lengths, `kg` for weight).
enum MeasurementUnitSystem {
  metric,
  imperial;

  String get lengthUnit => this == MeasurementUnitSystem.metric ? 'cm' : 'in';
  String get weightUnit => this == MeasurementUnitSystem.metric ? 'kg' : 'lbs';
  String get shortLabel => this == MeasurementUnitSystem.metric ? 'Metric (cm / kg)' : 'Imperial (in / lbs)';
}

/// Trust provenance for the 6 anthropometric Tale-of-the-Tape measurements.
/// Strictly separate from event-specific Official Weigh-In records.
enum BiometricsTrustStatus {
  selfReported,
  officiallyVerified;

  static BiometricsTrustStatus fromApi(dynamic raw) {
    final s = raw?.toString().trim().toUpperCase() ?? '';
    if (s == 'OFFICIALLY_VERIFIED') {
      return BiometricsTrustStatus.officiallyVerified;
    }
    return BiometricsTrustStatus.selfReported;
  }

  String get displayLabel => this == BiometricsTrustStatus.officiallyVerified
      ? 'Officially Verified'
      : 'Self-Reported';

  /// Wire value used by the API payload & history entries.
  String get apiValue => this == BiometricsTrustStatus.officiallyVerified
      ? 'OFFICIALLY_VERIFIED'
      : 'SELF_REPORTED';
}

/// The six exact canonical physical-biometric fields supported by PostgreSQL & API.
enum PhysicalBiometricField {
  forearmCircumference,
  bicepCircumference,
  handLength,
  handWidth,
  palmLength,
  armSpan,
}

class PhysicalBiometricFieldSpec {
  final PhysicalBiometricField field;
  final String apiKey;
  final String label;
  final String shortTag;
  final String guideHint;
  final double minCm;
  final double maxCm;
  final double h2hMaxExpectedCm;

  const PhysicalBiometricFieldSpec({
    required this.field,
    required this.apiKey,
    required this.label,
    required this.shortTag,
    required this.guideHint,
    required this.minCm,
    required this.maxCm,
    required this.h2hMaxExpectedCm,
  });
}

/// Exact canonical field catalog aligned 1:1 with `athlete_biometrics` columns & API payload keys.
const List<PhysicalBiometricFieldSpec> kPhysicalBiometricSpecs = [
  PhysicalBiometricFieldSpec(
    field: PhysicalBiometricField.forearmCircumference,
    apiKey: 'forearmCircumference',
    label: 'Forearm Circumference',
    shortTag: 'LEVERAGE',
    guideHint: 'Widest point below the elbow, flexed',
    minCm: 15.0,
    maxCm: 70.0,
    h2hMaxExpectedCm: 50.0,
  ),
  PhysicalBiometricFieldSpec(
    field: PhysicalBiometricField.bicepCircumference,
    apiKey: 'bicepCircumference',
    label: 'Bicep Circumference',
    shortTag: 'POWER',
    guideHint: 'Peak of flexed upper arm',
    minCm: 18.0,
    maxCm: 80.0,
    h2hMaxExpectedCm: 55.0,
  ),
  PhysicalBiometricFieldSpec(
    field: PhysicalBiometricField.handLength,
    apiKey: 'handLength',
    label: 'Hand Length',
    shortTag: 'GRIP LENGTH',
    guideHint: 'Wrist crease straight to middle fingertip',
    minCm: 10.0,
    maxCm: 35.0,
    h2hMaxExpectedCm: 26.0,
  ),
  PhysicalBiometricFieldSpec(
    field: PhysicalBiometricField.handWidth,
    apiKey: 'handWidth',
    label: 'Hand Width',
    shortTag: 'GRIP WIDTH',
    guideHint: 'Across knuckles/palm excluding thumb',
    minCm: 5.0,
    maxCm: 20.0,
    h2hMaxExpectedCm: 14.0,
  ),
  PhysicalBiometricFieldSpec(
    field: PhysicalBiometricField.palmLength,
    apiKey: 'palmLength',
    label: 'Palm Length',
    shortTag: 'PALM',
    guideHint: 'Wrist crease to base of middle finger',
    minCm: 6.0,
    maxCm: 25.0,
    h2hMaxExpectedCm: 16.0,
  ),
  PhysicalBiometricFieldSpec(
    field: PhysicalBiometricField.armSpan,
    apiKey: 'armSpan',
    label: 'Arm Span',
    shortTag: 'WINGSPAN',
    guideHint: 'Fingertip to fingertip with arms outstretched',
    minCm: 110.0,
    maxCm: 260.0,
    h2hMaxExpectedCm: 225.0,
  ),
];

PhysicalBiometricFieldSpec? biometricSpecByApiKey(String key) {
  for (final spec in kPhysicalBiometricSpecs) {
    if (spec.apiKey == key) return spec;
  }
  return null;
}

/// Result of parsing & validating a physical-biometric text input.
class BiometricInputValidation {
  /// Canonical value in `cm`, or `null` when blank/cleared or invalid.
  final double? canonicalCm;

  /// Validation error message, or `null` when the input is valid.
  final String? error;

  const BiometricInputValidation._(this.canonicalCm, this.error);

  const BiometricInputValidation.valid(double? canonicalCm)
      : this._(canonicalCm, null);

  const BiometricInputValidation.invalid(String error) : this._(null, error);

  /// True when the input parsed without any validation error.
  bool get isValid => error == null;

  /// True when a valid input was blank, i.e. the stored value should be cleared.
  bool get isCleared => error == null && canonicalCm == null;

  /// Validation error message, or empty string when valid.
  String get errorMessage => error ?? '';
}

class PhysicalUnitConverter {
  static const double cmPerInch = 2.54;
  static const double lbsPerKg = 2.2046226218;

  static double round2(double v) => (v * 100).round() / 100.0;
  static double round1(double v) => (v * 10).round() / 10.0;

  static double cmToInches(double cm) => round2(cm / cmPerInch);
  static double inchesToCm(double inches) => round2(inches * cmPerInch);

  static double kgToLbs(double kg) => round1(kg * lbsPerKg);
  static double lbsToKg(double lbs) => round2(lbs / lbsPerKg);

  /// Converts a canonical cm value into the selected display unit without inventing defaults.
  static double? cmToDisplay(double? cm, MeasurementUnitSystem unit) {
    if (cm == null || !cm.isFinite || cm <= 0) return null;
    return unit == MeasurementUnitSystem.metric ? round1(cm) : round1(cm / cmPerInch);
  }

  /// Converts a canonical kg value into the selected display unit without inventing defaults.
  static double? kgToDisplay(double? kg, MeasurementUnitSystem unit) {
    if (kg == null || !kg.isFinite || kg <= 0) return null;
    return unit == MeasurementUnitSystem.metric ? round1(kg) : round1(kg * lbsPerKg);
  }

  static String formatLengthValue(
    double? cm,
    MeasurementUnitSystem unit, {
    String unavailable = 'Not set',
    bool includeUnit = true,
  }) {
    final converted = cmToDisplay(cm, unit);
    if (converted == null) return unavailable;
    final formatted = converted.toStringAsFixed(1);
    return includeUnit ? '$formatted ${unit.lengthUnit}' : formatted;
  }

  static String formatWeightValue(
    double? kg,
    MeasurementUnitSystem unit, {
    String unavailable = 'Not set',
    bool includeUnit = true,
  }) {
    final converted = kgToDisplay(kg, unit);
    if (converted == null) return unavailable;
    final formatted = converted.toStringAsFixed(1);
    return includeUnit ? '$formatted ${unit.weightUnit}' : formatted;
  }

  /// Convenience aliases matching the shorter call-site spellings.
  static String formatLength(
    double? cm,
    MeasurementUnitSystem unit, {
    String unavailableLabel = 'Not set',
  }) =>
      formatLengthValue(cm, unit, unavailable: unavailableLabel);

  static String formatWeight(
    double? kg,
    MeasurementUnitSystem unit, {
    String unavailableLabel = 'Not set',
  }) =>
      formatWeightValue(kg, unit, unavailable: unavailableLabel);

  /// Display unit suffix labels (`cm`/`in`, `kg`/`lbs`).
  static String lengthUnitLabel(MeasurementUnitSystem unit) => unit.lengthUnit;
  static String weightUnitLabel(MeasurementUnitSystem unit) => unit.weightUnit;

  /// Converts a raw user input value in the active display unit into the
  /// canonical unit (cm for lengths, kg for weights) without range validation.
  static double? inputToCanonicalCm(double input, MeasurementUnitSystem unit) {
    if (!input.isFinite || input <= 0) return null;
    return unit == MeasurementUnitSystem.metric
        ? round2(input)
        : inchesToCm(input);
  }

  static double? inputToCanonicalKg(double input, MeasurementUnitSystem unit) {
    if (!input.isFinite || input <= 0) return null;
    return unit == MeasurementUnitSystem.metric
        ? round2(input)
        : lbsToKg(input);
  }

  /// Formats a canonical cm value for pre-populating an edit TextField in the active unit.
  /// Returns empty string for null so missing values stay genuinely empty.
  static String formatForInput(double? canonicalCm, MeasurementUnitSystem unit) {
    if (canonicalCm == null || !canonicalCm.isFinite || canonicalCm <= 0) return '';
    final display = unit == MeasurementUnitSystem.metric
        ? canonicalCm
        : (canonicalCm / cmPerInch);
    return round2(display).toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '');
  }

  static String formatWeightForInput(double? canonicalKg, MeasurementUnitSystem unit) {
    if (canonicalKg == null || !canonicalKg.isFinite || canonicalKg <= 0) return '';
    final display = unit == MeasurementUnitSystem.metric
        ? canonicalKg
        : (canonicalKg * lbsPerKg);
    return round1(display).toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '');
  }

  /// Parses & validates user text input for one of the 6 physical-biometric fields.
  /// - Empty text -> valid `null` (preserves missing/cleared value without inventing zeros)
  /// - Non-numeric / <= 0 / out-of-range -> returns an error message
  /// - Valid -> returns canonical `cm` value rounded to 2 decimals
  static BiometricInputValidation parseAndValidateBiometricInput({
    required String rawText,
    required PhysicalBiometricFieldSpec spec,
    required MeasurementUnitSystem unit,
  }) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) {
      return const BiometricInputValidation.valid(null);
    }
    final parsed = double.tryParse(trimmed);
    if (parsed == null || !parsed.isFinite) {
      return BiometricInputValidation.invalid(
        '${spec.label} must be a valid number.',
      );
    }
    if (parsed <= 0) {
      return BiometricInputValidation.invalid(
        '${spec.label} must be greater than 0.',
      );
    }
    final canonicalCm = unit == MeasurementUnitSystem.metric
        ? round2(parsed)
        : inchesToCm(parsed);

    if (canonicalCm < spec.minCm || canonicalCm > spec.maxCm) {
      final minDisp = unit == MeasurementUnitSystem.metric
          ? spec.minCm.toStringAsFixed(0)
          : cmToInches(spec.minCm).toStringAsFixed(1);
      final maxDisp = unit == MeasurementUnitSystem.metric
          ? spec.maxCm.toStringAsFixed(0)
          : cmToInches(spec.maxCm).toStringAsFixed(1);
      return BiometricInputValidation.invalid(
        '${spec.label} must be between $minDisp and $maxDisp ${unit.lengthUnit}.',
      );
    }
    return BiometricInputValidation.valid(canonicalCm);
  }

  static ({double? canonicalKg, String? error}) parseAndValidateWeightInput({
    required String rawText,
    required MeasurementUnitSystem unit,
  }) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) {
      return (canonicalKg: null, error: null);
    }
    final parsed = double.tryParse(trimmed);
    if (parsed == null || !parsed.isFinite || parsed <= 0) {
      return (canonicalKg: null, error: 'Body Weight must be a valid positive number.');
    }
    final canonicalKg = unit == MeasurementUnitSystem.metric
        ? round2(parsed)
        : lbsToKg(parsed);
    if (canonicalKg < 30.0 || canonicalKg > 260.0) {
      final minDisp = unit == MeasurementUnitSystem.metric ? '30' : '66';
      final maxDisp = unit == MeasurementUnitSystem.metric ? '260' : '573';
      return (
        canonicalKg: null,
        error: 'Body Weight must be between $minDisp and $maxDisp ${unit.weightUnit}.',
      );
    }
    return (canonicalKg: canonicalKg, error: null);
  }

  static ({double? canonicalCm, String? error}) parseAndValidateGenericLengthInput({
    required String rawText,
    required String label,
    required double minCm,
    required double maxCm,
    required MeasurementUnitSystem unit,
  }) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) {
      return (canonicalCm: null, error: null);
    }
    final parsed = double.tryParse(trimmed);
    if (parsed == null || !parsed.isFinite || parsed <= 0) {
      return (canonicalCm: null, error: '$label must be a valid positive number.');
    }
    final canonicalCm = unit == MeasurementUnitSystem.metric
        ? round2(parsed)
        : inchesToCm(parsed);
    if (canonicalCm < minCm || canonicalCm > maxCm) {
      final minDisp = unit == MeasurementUnitSystem.metric
          ? minCm.toStringAsFixed(0)
          : cmToInches(minCm).toStringAsFixed(1);
      final maxDisp = unit == MeasurementUnitSystem.metric
          ? maxCm.toStringAsFixed(0)
          : cmToInches(maxCm).toStringAsFixed(1);
      return (
        canonicalCm: null,
        error: '$label must be between $minDisp and $maxDisp ${unit.lengthUnit}.',
      );
    }
    return (canonicalCm: canonicalCm, error: null);
  }
}

/// Immutable domain model representing the 6 physical-biometric measurements in canonical `cm`.
class PhysicalBiometricsRecord {
  final double? forearmCircumference;
  final double? bicepCircumference;
  final double? handLength;
  final double? handWidth;
  final double? palmLength;
  final double? armSpan;
  final BiometricsTrustStatus verificationStatus;
  final String measurementSource;
  final String? verifiedBy;
  final String? verifiedByOfficialName;
  final DateTime? verifiedAt;
  final int version;
  final DateTime? updatedAt;

  const PhysicalBiometricsRecord({
    this.forearmCircumference,
    this.bicepCircumference,
    this.handLength,
    this.handWidth,
    this.palmLength,
    this.armSpan,
    this.verificationStatus = BiometricsTrustStatus.selfReported,
    this.measurementSource = 'SELF_REPORTED',
    this.verifiedBy,
    this.verifiedByOfficialName,
    this.verifiedAt,
    this.version = 1,
    this.updatedAt,
  });

  static double? _parsePositiveNum(dynamic raw) {
    if (raw == null) return null;
    final n = raw is num ? raw.toDouble() : double.tryParse(raw.toString());
    if (n == null || !n.isFinite || n <= 0) return null;
    return n;
  }

  /// Extracts strictly the 6 exact canonical fields without collapsing Hand Length & Hand Width
  /// or inventing zero defaults.
  factory PhysicalBiometricsRecord.fromProfileMap(Map<String, dynamic> profile) {
    final bio = profile['biometrics'] is Map
        ? Map<String, dynamic>.from(profile['biometrics'] as Map)
        : const <String, dynamic>{};

    return PhysicalBiometricsRecord(
      forearmCircumference: _parsePositiveNum(
        bio['forearmCircumference'] ?? profile['forearmCircumference'],
      ),
      bicepCircumference: _parsePositiveNum(
        bio['bicepCircumference'] ?? profile['bicepCircumference'],
      ),
      handLength: _parsePositiveNum(
        bio['handLength'] ?? profile['handLength'],
      ),
      handWidth: _parsePositiveNum(
        bio['handWidth'] ?? profile['handWidth'],
      ),
      palmLength: _parsePositiveNum(
        bio['palmLength'] ?? profile['palmLength'],
      ),
      armSpan: _parsePositiveNum(
        bio['armSpan'] ?? profile['armSpan'],
      ),
      verificationStatus: BiometricsTrustStatus.fromApi(bio['verificationStatus']),
      measurementSource: (bio['measurementSource']?.toString().trim().isNotEmpty ?? false)
          ? bio['measurementSource'].toString()
          : 'SELF_REPORTED',
      verifiedBy: bio['verifiedBy']?.toString(),
      verifiedByOfficialName: (bio['verifiedByOfficialName'] ??
              bio['verifiedByName'])
          ?.toString(),
      verifiedAt: bio['verifiedAt'] != null
          ? DateTime.tryParse(bio['verifiedAt'].toString())
          : null,
      version: (bio['version'] as num?)?.toInt() ?? 1,
      updatedAt: bio['updatedAt'] != null
          ? DateTime.tryParse(bio['updatedAt'].toString())
          : null,
    );
  }

  factory PhysicalBiometricsRecord.fromBiometricsMap(Map<String, dynamic> bio) {
    return PhysicalBiometricsRecord.fromProfileMap({'biometrics': bio});
  }

  double? valueForField(PhysicalBiometricField field) {
    switch (field) {
      case PhysicalBiometricField.forearmCircumference:
        return forearmCircumference;
      case PhysicalBiometricField.bicepCircumference:
        return bicepCircumference;
      case PhysicalBiometricField.handLength:
        return handLength;
      case PhysicalBiometricField.handWidth:
        return handWidth;
      case PhysicalBiometricField.palmLength:
        return palmLength;
      case PhysicalBiometricField.armSpan:
        return armSpan;
    }
  }

  /// Convenience lookup by the raw API field key; `null` for unknown keys.
  double? valueForKey(String key) {
    for (final spec in kPhysicalBiometricSpecs) {
      if (spec.apiKey == key) return valueForField(spec.field);
    }
    return null;
  }

  /// Display name of the verifying official, falling back to the raw verifier
  /// id when the resolved official name is unavailable.
  String? get verifiedByName {
    final official = verifiedByOfficialName?.trim();
    if (official != null && official.isNotEmpty) return official;
    final raw = verifiedBy?.trim();
    if (raw != null && raw.isNotEmpty) return raw;
    return null;
  }

  Map<String, dynamic> toApiPayload() => <String, dynamic>{
        'forearmCircumference': forearmCircumference,
        'bicepCircumference': bicepCircumference,
        'handLength': handLength,
        'handWidth': handWidth,
        'palmLength': palmLength,
        'armSpan': armSpan,
      };

  bool get hasAnyMeasurement =>
      forearmCircumference != null ||
      bicepCircumference != null ||
      handLength != null ||
      handWidth != null ||
      palmLength != null ||
      armSpan != null;

  bool get isOfficiallyVerified =>
      verificationStatus == BiometricsTrustStatus.officiallyVerified;
}

/// Separate event-scoped official weigh-in record.
/// Confirms body weight for a specific event and timestamp only; never implies Tale-of-the-Tape verification.
class OfficialWeighInRecord {
  final String id;
  final String registrationId;
  final String? eventId;
  final String eventTitle;
  final double weightKg;
  final String unit;
  final String? weightClass;
  final String status;
  final bool isLocked;
  final String? certifiedBy;
  final String officialName;
  final DateTime? recordedAt;

  const OfficialWeighInRecord({
    required this.id,
    required this.registrationId,
    this.eventId,
    required this.eventTitle,
    required this.weightKg,
    this.unit = 'kg',
    this.weightClass,
    required this.status,
    required this.isLocked,
    this.certifiedBy,
    required this.officialName,
    this.recordedAt,
  });

  /// Tolerant accessor: passes an existing record through, parses a raw map,
  /// and returns `null` for anything else (never throws, never invents data).
  static OfficialWeighInRecord? tryFromDynamic(dynamic raw) {
    if (raw is OfficialWeighInRecord) return raw;
    return fromMap(raw);
  }

  static OfficialWeighInRecord? fromMap(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final weight = (map['weight'] as num?)?.toDouble() ??
        double.tryParse(map['weight']?.toString() ?? '');
    if (weight == null || weight <= 0) return null;
    return OfficialWeighInRecord(
      id: map['id']?.toString() ?? '',
      registrationId: map['registrationId']?.toString() ?? '',
      eventId: map['eventId']?.toString(),
      eventTitle: (map['eventTitle']?.toString().trim().isNotEmpty ?? false)
          ? map['eventTitle'].toString()
          : 'Official Event',
      weightKg: weight,
      unit: (map['unit']?.toString().trim().isNotEmpty ?? false)
          ? map['unit'].toString()
          : 'kg',
      weightClass: map['weightClass']?.toString(),
      status: (map['status']?.toString() ?? 'PASSED').toUpperCase(),
      isLocked: map['isLocked'] == true,
      certifiedBy: map['certifiedBy']?.toString(),
      officialName: (map['officialName']?.toString().trim().isNotEmpty ?? false)
          ? map['officialName'].toString()
          : 'Authorized Official',
      recordedAt: map['recordedAt'] != null
          ? DateTime.tryParse(map['recordedAt'].toString())
          : null,
    );
  }
}

class BiometricHistoryEntry {
  final String id;
  final String fieldName;
  final double? previousValue;
  final double? newValue;
  final String canonicalUnit;
  final String source;
  final BiometricsTrustStatus verificationStatus;
  final String updatedBy;
  final String updatedByName;
  final String? verifiedByOfficialId;
  final String? verifiedByOfficialName;
  final String? eventId;
  final DateTime? createdAt;

  const BiometricHistoryEntry({
    required this.id,
    required this.fieldName,
    this.previousValue,
    this.newValue,
    this.canonicalUnit = 'cm',
    required this.source,
    required this.verificationStatus,
    required this.updatedBy,
    required this.updatedByName,
    this.verifiedByOfficialId,
    this.verifiedByOfficialName,
    this.eventId,
    this.createdAt,
  });

  factory BiometricHistoryEntry.fromMap(Map<String, dynamic> map) {
    return BiometricHistoryEntry(
      id: map['id']?.toString() ?? '',
      fieldName: map['fieldName']?.toString() ?? '',
      previousValue: (map['previousValue'] as num?)?.toDouble(),
      newValue: (map['newValue'] as num?)?.toDouble(),
      canonicalUnit: map['canonicalUnit']?.toString() ?? 'cm',
      source: map['source']?.toString() ?? 'SELF_REPORTED',
      verificationStatus: BiometricsTrustStatus.fromApi(map['verificationStatus']),
      updatedBy: map['updatedBy']?.toString() ?? '',
      updatedByName: map['updatedByName']?.toString() ?? 'Athlete',
      verifiedByOfficialId: map['verifiedByOfficialId']?.toString(),
      verifiedByOfficialName: map['verifiedByOfficialName']?.toString(),
      eventId: map['eventId']?.toString(),
      createdAt: map['createdAt'] != null
          ? DateTime.tryParse(map['createdAt'].toString())
          : null,
    );
  }

  String get fieldLabel => biometricSpecByApiKey(fieldName)?.label ?? fieldName;

  /// Name of the official who verified this history entry, when present.
  String? get officialName => verifiedByOfficialName;
}

enum BiometricsSaveStatus {
  synced,
  queuedOffline,
  conflict,
  failed,
}

class BiometricsSaveResult {
  final BiometricsSaveStatus status;
  final String message;
  final Map<String, dynamic>? serverBiometrics;
  final int? serverVersion;
  final String? queueItemId;

  const BiometricsSaveResult({
    required this.status,
    required this.message,
    this.serverBiometrics,
    this.serverVersion,
    this.queueItemId,
  });

  bool get isSynced => status == BiometricsSaveStatus.synced;
  bool get isQueuedOffline => status == BiometricsSaveStatus.queuedOffline;
  bool get isConflict => status == BiometricsSaveStatus.conflict;
}

class BiometricsConflictException implements Exception {
  final String message;
  final Map<String, dynamic> serverBiometrics;
  final int serverVersion;

  const BiometricsConflictException({
    required this.message,
    required this.serverBiometrics,
    required this.serverVersion,
  });

  @override
  String toString() => message;
}

/// Persisted display unit preference (Metric cm/kg vs Imperial in/lbs).
class MeasurementUnitNotifier extends StateNotifier<MeasurementUnitSystem> {
  static const String _cacheKey = 'armsphere_measurement_unit_system_v1';
  final HiveStorage? _hiveStorage;

  MeasurementUnitNotifier(this._hiveStorage) : super(_loadInitial(_hiveStorage));

  static MeasurementUnitSystem _loadInitial(HiveStorage? storage) {
    try {
      final raw = storage?.getCachedData(_cacheKey)?.toString().toLowerCase();
      if (raw == 'imperial') return MeasurementUnitSystem.imperial;
    } catch (_) {}
    return MeasurementUnitSystem.metric;
  }

  Future<void> setUnit(MeasurementUnitSystem next) async {
    state = next;
    try {
      await _hiveStorage?.cacheData(
        _cacheKey,
        next == MeasurementUnitSystem.imperial ? 'imperial' : 'metric',
      );
    } catch (_) {}
  }

  Future<void> toggle() => setUnit(
        state == MeasurementUnitSystem.metric
            ? MeasurementUnitSystem.imperial
            : MeasurementUnitSystem.metric,
      );
}

final measurementUnitProvider =
    StateNotifierProvider<MeasurementUnitNotifier, MeasurementUnitSystem>((ref) {
  HiveStorage? storage;
  try {
    storage = ref.watch(hiveStorageProvider);
  } catch (_) {}
  return MeasurementUnitNotifier(storage);
});
