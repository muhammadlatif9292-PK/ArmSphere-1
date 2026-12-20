import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/painting.dart';
import 'package:geocoding/geocoding.dart' as geo;

/// Zero-billing 2D map tile configuration and geocoding client for ArmSphere.
///
/// Primary tiles use Geoapify Dark Matter with automatic fallback to CARTO
/// Dark Matter and a solid obsidian error tile matching `AppTheme.voidBackground`
/// (`#0B0D12`) so tile loading failures never flash white.
class ArmSphereMapConfig {
  ArmSphereMapConfig._();

  /// Geoapify public tile/geocoding key — overridable via `--dart-define=GEOAPIFY_API_KEY=...`.
  static const String geoapifyApiKey = String.fromEnvironment(
    'GEOAPIFY_API_KEY',
    defaultValue: '1a8a00553de54d9cb23ebd021079ebf1',
  );

  /// User-Agent package identifier for OpenStreetMap / Geoapify tile servers.
  static const String userAgentPackageName = 'com.armsphere.mobile';

  /// Default map center (Lahore, Pakistan) when GPS or initial coords are unavailable.
  static const double defaultLatitude = 31.5204;
  static const double defaultLongitude = 74.3587;
  static const double defaultZoom = 12.0;

  /// Primary dark map tile URL (Geoapify Dark Matter).
  static String get darkMatterPrimaryUrl =>
      'https://maps.geoapify.com/v1/tile/dark-matter-dark-grey/{z}/{x}/{y}.png?apiKey=$geoapifyApiKey';

  /// Secondary fallback dark map tile URL (CARTO Dark Matter, no key required).
  static const String darkMatterFallbackUrl =
      'https://a.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}.png';

  /// Satellite imagery tile URL (Esri World Imagery, free attribution layer).
  static const String satelliteUrl =
      'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}';

  /// Mathematically valid 1x1 solid PNG matching `AppTheme.voidBackground` (#0B0D12)
  /// so failed or offline tiles render seamlessly in smoked obsidian instead of white.
  static final Uint8List darkErrorTileBytes = Uint8List.fromList(<int>[
    137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82,
    0, 0, 0, 1, 0, 0, 0, 1, 8, 2, 0, 0, 0, 144, 119, 83, 222,
    0, 0, 0, 12, 73, 68, 65, 84, 120, 156, 99, 224, 230, 21, 2, 0,
    0, 81, 0, 43, 71, 66, 207, 77, 0, 0, 0, 0, 73, 69, 78, 68,
    174, 66, 96, 130,
  ]);

  static final ImageProvider darkErrorTileImage = MemoryImage(darkErrorTileBytes);

  /// Known Pakistan provinces/territories for normalizing geocoder administrative regions.
  static const List<String> pakistanProvinces = <String>[
    'Punjab',
    'Sindh',
    'Khyber Pakhtunkhwa',
    'Balochistan',
    'Islamabad Capital Territory',
    'Gilgit-Baltistan',
    'Azad Kashmir',
  ];

  /// Real reference city center coordinates & canonical province mappings in Pakistan
  /// so map pickers center accurately on the typed city instead of defaulting to Lahore.
  static const Map<String, ArmSphereCityAnchor> pakistanCityAnchors =
      <String, ArmSphereCityAnchor>{
    'rawalpindi': ArmSphereCityAnchor(
      canonicalCity: 'Rawalpindi',
      canonicalProvince: 'Punjab',
      latitude: 33.5651,
      longitude: 73.0169,
    ),
    'islamabad': ArmSphereCityAnchor(
      canonicalCity: 'Islamabad',
      canonicalProvince: 'Islamabad Capital Territory',
      latitude: 33.6844,
      longitude: 73.0479,
    ),
    'lahore': ArmSphereCityAnchor(
      canonicalCity: 'Lahore',
      canonicalProvince: 'Punjab',
      latitude: 31.5204,
      longitude: 74.3587,
    ),
    'karachi': ArmSphereCityAnchor(
      canonicalCity: 'Karachi',
      canonicalProvince: 'Sindh',
      latitude: 24.8607,
      longitude: 67.0011,
    ),
    'peshawar': ArmSphereCityAnchor(
      canonicalCity: 'Peshawar',
      canonicalProvince: 'Khyber Pakhtunkhwa',
      latitude: 34.0151,
      longitude: 71.5249,
    ),
    'charsadda': ArmSphereCityAnchor(
      canonicalCity: 'Charsadda',
      canonicalProvince: 'Khyber Pakhtunkhwa',
      latitude: 34.1494,
      longitude: 71.7428,
    ),
    'mardan': ArmSphereCityAnchor(
      canonicalCity: 'Mardan',
      canonicalProvince: 'Khyber Pakhtunkhwa',
      latitude: 34.1986,
      longitude: 72.0404,
    ),
    'abbottabad': ArmSphereCityAnchor(
      canonicalCity: 'Abbottabad',
      canonicalProvince: 'Khyber Pakhtunkhwa',
      latitude: 34.1688,
      longitude: 73.2215,
    ),
    'swat': ArmSphereCityAnchor(
      canonicalCity: 'Swat',
      canonicalProvince: 'Khyber Pakhtunkhwa',
      latitude: 34.7717,
      longitude: 72.3602,
    ),
    'mingora': ArmSphereCityAnchor(
      canonicalCity: 'Mingora',
      canonicalProvince: 'Khyber Pakhtunkhwa',
      latitude: 34.7717,
      longitude: 72.3602,
    ),
    'nowshera': ArmSphereCityAnchor(
      canonicalCity: 'Nowshera',
      canonicalProvince: 'Khyber Pakhtunkhwa',
      latitude: 34.0153,
      longitude: 71.9747,
    ),
    'swabi': ArmSphereCityAnchor(
      canonicalCity: 'Swabi',
      canonicalProvince: 'Khyber Pakhtunkhwa',
      latitude: 34.1202,
      longitude: 72.4698,
    ),
    'kohat': ArmSphereCityAnchor(
      canonicalCity: 'Kohat',
      canonicalProvince: 'Khyber Pakhtunkhwa',
      latitude: 33.5889,
      longitude: 71.4414,
    ),
    'bannu': ArmSphereCityAnchor(
      canonicalCity: 'Bannu',
      canonicalProvince: 'Khyber Pakhtunkhwa',
      latitude: 32.9861,
      longitude: 70.6056,
    ),
    'multan': ArmSphereCityAnchor(
      canonicalCity: 'Multan',
      canonicalProvince: 'Punjab',
      latitude: 30.1575,
      longitude: 71.5249,
    ),
    'faisalabad': ArmSphereCityAnchor(
      canonicalCity: 'Faisalabad',
      canonicalProvince: 'Punjab',
      latitude: 31.4504,
      longitude: 73.1350,
    ),
    'sialkot': ArmSphereCityAnchor(
      canonicalCity: 'Sialkot',
      canonicalProvince: 'Punjab',
      latitude: 32.4945,
      longitude: 74.5229,
    ),
    'gujranwala': ArmSphereCityAnchor(
      canonicalCity: 'Gujranwala',
      canonicalProvince: 'Punjab',
      latitude: 32.1877,
      longitude: 74.1945,
    ),
    'bahawalpur': ArmSphereCityAnchor(
      canonicalCity: 'Bahawalpur',
      canonicalProvince: 'Punjab',
      latitude: 29.3956,
      longitude: 71.6836,
    ),
    'sargodha': ArmSphereCityAnchor(
      canonicalCity: 'Sargodha',
      canonicalProvince: 'Punjab',
      latitude: 32.0836,
      longitude: 72.6711,
    ),
    'sheikhupura': ArmSphereCityAnchor(
      canonicalCity: 'Sheikhupura',
      canonicalProvince: 'Punjab',
      latitude: 31.7131,
      longitude: 73.9783,
    ),
    'jhang': ArmSphereCityAnchor(
      canonicalCity: 'Jhang',
      canonicalProvince: 'Punjab',
      latitude: 31.2681,
      longitude: 72.3181,
    ),
    'sahiwal': ArmSphereCityAnchor(
      canonicalCity: 'Sahiwal',
      canonicalProvince: 'Punjab',
      latitude: 30.6682,
      longitude: 73.1114,
    ),
    'okara': ArmSphereCityAnchor(
      canonicalCity: 'Okara',
      canonicalProvince: 'Punjab',
      latitude: 30.8081,
      longitude: 73.4458,
    ),
    'gujrat': ArmSphereCityAnchor(
      canonicalCity: 'Gujrat',
      canonicalProvince: 'Punjab',
      latitude: 32.5731,
      longitude: 74.0750,
    ),
    'kasur': ArmSphereCityAnchor(
      canonicalCity: 'Kasur',
      canonicalProvince: 'Punjab',
      latitude: 31.1179,
      longitude: 74.4460,
    ),
    'rahim yar khan': ArmSphereCityAnchor(
      canonicalCity: 'Rahim Yar Khan',
      canonicalProvince: 'Punjab',
      latitude: 28.4212,
      longitude: 70.2989,
    ),
    'dera ghazi khan': ArmSphereCityAnchor(
      canonicalCity: 'Dera Ghazi Khan',
      canonicalProvince: 'Punjab',
      latitude: 30.0489,
      longitude: 70.6455,
    ),
    'hyderabad': ArmSphereCityAnchor(
      canonicalCity: 'Hyderabad',
      canonicalProvince: 'Sindh',
      latitude: 25.3960,
      longitude: 68.3578,
    ),
    'sukkur': ArmSphereCityAnchor(
      canonicalCity: 'Sukkur',
      canonicalProvince: 'Sindh',
      latitude: 27.7052,
      longitude: 68.8574,
    ),
    'larkana': ArmSphereCityAnchor(
      canonicalCity: 'Larkana',
      canonicalProvince: 'Sindh',
      latitude: 27.5590,
      longitude: 68.2120,
    ),
    'nawabshah': ArmSphereCityAnchor(
      canonicalCity: 'Nawabshah',
      canonicalProvince: 'Sindh',
      latitude: 26.2442,
      longitude: 68.4100,
    ),
    'quetta': ArmSphereCityAnchor(
      canonicalCity: 'Quetta',
      canonicalProvince: 'Balochistan',
      latitude: 30.1798,
      longitude: 66.9750,
    ),
    'gwadar': ArmSphereCityAnchor(
      canonicalCity: 'Gwadar',
      canonicalProvince: 'Balochistan',
      latitude: 25.1264,
      longitude: 62.3225,
    ),
    'muzaffarabad': ArmSphereCityAnchor(
      canonicalCity: 'Muzaffarabad',
      canonicalProvince: 'Azad Kashmir',
      latitude: 34.3700,
      longitude: 73.4711,
    ),
    'mirpur': ArmSphereCityAnchor(
      canonicalCity: 'Mirpur',
      canonicalProvince: 'Azad Kashmir',
      latitude: 33.1480,
      longitude: 73.7518,
    ),
    'gilgit': ArmSphereCityAnchor(
      canonicalCity: 'Gilgit',
      canonicalProvince: 'Gilgit-Baltistan',
      latitude: 35.9208,
      longitude: 74.3089,
    ),
    'skardu': ArmSphereCityAnchor(
      canonicalCity: 'Skardu',
      canonicalProvince: 'Gilgit-Baltistan',
      latitude: 35.2971,
      longitude: 75.6333,
    ),
  };

  /// Looks up a Pakistan city center anchor by exact or contained city name.
  static ArmSphereCityAnchor? lookupCityAnchor(String? rawCity) {
    final cleaned = (rawCity ?? '')
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), ' ');
    if (cleaned.isEmpty) return null;
    final exact = pakistanCityAnchors[cleaned];
    if (exact != null) return exact;
    for (final entry in pakistanCityAnchors.entries) {
      if (cleaned.contains(entry.key) || entry.key.contains(cleaned)) {
        if (cleaned.length >= 4) {
          return entry.value;
        }
      }
    }
    return null;
  }

  /// Normalizes short province labels (e.g. `KPK`, `Islamabad`) into canonical province names.
  static String normalizeProvince(String rawProvince, {String? fallbackCity}) {
    final normalized = rawProvince.trim().toLowerCase();
    if (normalized.contains('punjab')) return 'Punjab';
    if (normalized.contains('sindh')) return 'Sindh';
    if (normalized.contains('khyber') ||
        normalized.contains('pakhtunkhwa') ||
        normalized == 'kpk' ||
        normalized == 'kp') {
      return 'Khyber Pakhtunkhwa';
    }
    if (normalized.contains('baloch')) return 'Balochistan';
    if (normalized.contains('islamabad') || normalized == 'ict') {
      return 'Islamabad Capital Territory';
    }
    if (normalized.contains('gilgit') ||
        normalized.contains('baltistan') ||
        normalized == 'gb') {
      return 'Gilgit-Baltistan';
    }
    if (normalized.contains('azad') ||
        normalized.contains('kashmir') ||
        normalized == 'ajk') {
      return 'Azad Kashmir';
    }

    final anchor = lookupCityAnchor(fallbackCity);
    if (anchor != null) return anchor.canonicalProvince;

    return rawProvince.trim().isNotEmpty ? rawProvince.trim() : 'Punjab';
  }

  /// Formats a canonical province name back to Card 1 dropdown selector label.
  static String toCompactProvinceLabel(String rawProvince) {
    final canonical = normalizeProvince(rawProvince);
    if (canonical == 'Khyber Pakhtunkhwa') return 'KPK';
    if (canonical == 'Islamabad Capital Territory') return 'Islamabad';
    if (canonical == 'Azad Kashmir') return 'AJK';
    return canonical;
  }

  static bool _citiesEquivalent(String a, String b) {
    final ca = a.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '');
    final cb = b.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '');
    if (ca.isEmpty || cb.isEmpty) return true;
    if (ca == cb) return true;
    return ca.contains(cb) || cb.contains(ca);
  }

  /// Evaluates mismatches between form `expectedCity` / `expectedProvince` and
  /// the map pin's resolved city / province / coordinates.
  static ArmSphereLocationMismatch evaluateLocationMismatch({
    String? expectedCity,
    String? expectedProvince,
    String? resolvedCity,
    String? resolvedProvince,
    double? latitude,
    double? longitude,
  }) {
    final cleanExpectedCity = (expectedCity ?? '').trim();
    final cleanExpectedProvRaw = (expectedProvince ?? '').trim();
    final cleanExpectedProv = cleanExpectedProvRaw.isNotEmpty
        ? normalizeProvince(cleanExpectedProvRaw)
        : '';
    final cleanResolvedCity = (resolvedCity ?? '').trim();
    final cleanResolvedProvRaw = (resolvedProvince ?? '').trim();
    final cleanResolvedProv = cleanResolvedProvRaw.isNotEmpty
        ? normalizeProvince(cleanResolvedProvRaw, fallbackCity: cleanResolvedCity)
        : '';

    final expectedAnchor = lookupCityAnchor(cleanExpectedCity);
    bool pinTooFarFromExpectedCity = false;
    if (expectedAnchor != null && latitude != null && longitude != null) {
      final dLat = (latitude - expectedAnchor.latitude).abs();
      final dLng = (longitude - expectedAnchor.longitude).abs();
      // ~0.55 deg ≈ ~60 km
      if (dLat > 0.55 || dLng > 0.55) {
        pinTooFarFromExpectedCity = true;
      }
    }

    final bool pinCityDiffersFromTyped = cleanExpectedCity.isNotEmpty &&
        cleanResolvedCity.isNotEmpty &&
        !_citiesEquivalent(cleanExpectedCity, cleanResolvedCity);

    final bool pinProvDiffersFromTyped = cleanExpectedProv.isNotEmpty &&
        cleanResolvedProv.isNotEmpty &&
        cleanExpectedProv != cleanResolvedProv;

    final bool typedCityVsTypedProvConflict = expectedAnchor != null &&
        cleanExpectedProv.isNotEmpty &&
        expectedAnchor.canonicalProvince != cleanExpectedProv;

    final bool pinMismatch =
        pinCityDiffersFromTyped || pinTooFarFromExpectedCity || pinProvDiffersFromTyped;

    String headline = '';
    String detail = '';
    if (pinCityDiffersFromTyped || pinTooFarFromExpectedCity) {
      final targetCity = cleanResolvedCity.isNotEmpty
          ? cleanResolvedCity
          : 'pinned coordinates';
      headline = 'Pin Location Mismatch Detected';
      detail =
          'Pinned location ($targetCity${cleanResolvedProv.isNotEmpty ? ', $cleanResolvedProv' : ''}) differs from entered City "$cleanExpectedCity".';
    } else if (pinProvDiffersFromTyped) {
      headline = 'Province Mismatch Detected';
      detail =
          'Pinned province ($cleanResolvedProv) differs from selected "$cleanExpectedProv".';
    } else if (typedCityVsTypedProvConflict) {
      headline = 'City / Province Check';
      detail =
          '${expectedAnchor.canonicalCity} is located in ${toCompactProvinceLabel(expectedAnchor.canonicalProvince)}, not ${toCompactProvinceLabel(cleanExpectedProv)}.';
    }

    return ArmSphereLocationMismatch(
      hasPinMismatch: pinMismatch,
      hasCityProvinceConflict: typedCityVsTypedProvConflict,
      headline: headline,
      detail: detail,
      expectedAnchor: expectedAnchor,
      recommendedProvince: expectedAnchor?.canonicalProvince ??
          (cleanResolvedProv.isNotEmpty ? cleanResolvedProv : null),
    );
  }
}

/// Canonical anchor coordinates and province for a known city.
class ArmSphereCityAnchor {
  final String canonicalCity;
  final String canonicalProvince;
  final double latitude;
  final double longitude;

  const ArmSphereCityAnchor({
    required this.canonicalCity,
    required this.canonicalProvince,
    required this.latitude,
    required this.longitude,
  });
}

/// Diagnostic mismatch state returned by [ArmSphereMapConfig.evaluateLocationMismatch].
class ArmSphereLocationMismatch {
  final bool hasPinMismatch;
  final bool hasCityProvinceConflict;
  final String headline;
  final String detail;
  final ArmSphereCityAnchor? expectedAnchor;
  final String? recommendedProvince;

  const ArmSphereLocationMismatch({
    required this.hasPinMismatch,
    required this.hasCityProvinceConflict,
    required this.headline,
    required this.detail,
    this.expectedAnchor,
    this.recommendedProvince,
  });

  bool get hasAnyWarning => hasPinMismatch || hasCityProvinceConflict;
}

/// Structured geocoding match returned by [ArmSphereGeocodingService].
class ArmSphereGeocodeResult {
  final double latitude;
  final double longitude;
  final String name;
  final String city;
  final String province;
  final String country;
  final String formattedAddress;

  const ArmSphereGeocodeResult({
    required this.latitude,
    required this.longitude,
    required this.name,
    required this.city,
    required this.province,
    required this.country,
    required this.formattedAddress,
  });
}

/// Forward & reverse geocoding helper using Geoapify primary and Photon / native
/// `geocoding` fallbacks so place search and coordinate resolution stay resilient
/// without billing dependencies.
class ArmSphereGeocodingService {
  ArmSphereGeocodingService._();

  static final Dio _http = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      receiveTimeout: const Duration(seconds: 6),
      headers: const {
        'Accept': 'application/json',
        'User-Agent': 'ArmSphereMobile/1.0',
      },
    ),
  );

  /// Forward search: queries Geoapify Autocomplete first, falling back to Photon OSM.
  static Future<List<ArmSphereGeocodeResult>> searchPlaces(
    String query, {
    int limit = 6,
    CancelToken? cancelToken,
  }) async {
    final trimmed = query.trim();
    if (trimmed.length < 2) return const <ArmSphereGeocodeResult>[];

    // 1. Primary: Geoapify Autocomplete API
    try {
      final response = await _http.get(
        'https://api.geoapify.com/v1/geocode/autocomplete',
        queryParameters: {
          'text': trimmed,
          'limit': limit,
          'format': 'json',
          'apiKey': ArmSphereMapConfig.geoapifyApiKey,
        },
        cancelToken: cancelToken,
      );
      if (response.statusCode == 200 && response.data is Map) {
        final rawResults = (response.data as Map)['results'];
        if (rawResults is List && rawResults.isNotEmpty) {
          return rawResults
              .whereType<Map>()
              .map(_parseGeoapifyResult)
              .whereType<ArmSphereGeocodeResult>()
              .toList();
        }
      }
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
    } catch (_) {
      // Fall through to Photon OSM fallback
    }

    // 2. Fallback: Photon (OpenStreetMap, zero-key)
    try {
      final response = await _http.get(
        'https://photon.komoot.io/api/',
        queryParameters: {
          'q': trimmed,
          'limit': limit,
        },
        cancelToken: cancelToken,
      );
      if (response.statusCode == 200 && response.data is Map) {
        final features = (response.data as Map)['features'];
        if (features is List) {
          return features
              .whereType<Map>()
              .map(_parsePhotonFeature)
              .whereType<ArmSphereGeocodeResult>()
              .toList();
        }
      }
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
    } catch (_) {
      // Fall through cleanly
    }

    return const <ArmSphereGeocodeResult>[];
  }

  /// Reverse geocode coordinates: queries Geoapify Reverse first, falling back to
  /// the native platform `geocoding` plugin.
  static Future<ArmSphereGeocodeResult?> reverseGeocode(
    double latitude,
    double longitude, {
    CancelToken? cancelToken,
  }) async {
    // 1. Primary: Geoapify Reverse Geocoding
    try {
      final response = await _http.get(
        'https://api.geoapify.com/v1/geocode/reverse',
        queryParameters: {
          'lat': latitude,
          'lon': longitude,
          'format': 'json',
          'apiKey': ArmSphereMapConfig.geoapifyApiKey,
        },
        cancelToken: cancelToken,
      );
      if (response.statusCode == 200 && response.data is Map) {
        final rawResults = (response.data as Map)['results'];
        if (rawResults is List && rawResults.isNotEmpty && rawResults.first is Map) {
          final parsed = _parseGeoapifyResult(rawResults.first as Map);
          if (parsed != null) return parsed;
        }
      }
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) rethrow;
    } catch (_) {
      // Fall through to native geocoding plugin
    }

    // 2. Fallback: Native `geocoding` package
    try {
      final placemarks = await geo.placemarkFromCoordinates(latitude, longitude);
      if (placemarks.isNotEmpty) {
        final p = placemarks.first;
        final city = (p.locality?.trim().isNotEmpty == true
                ? p.locality!
                : (p.subAdministrativeArea?.trim().isNotEmpty == true
                    ? p.subAdministrativeArea!
                    : (p.administrativeArea ?? '')))
            .trim();
        final rawProv = (p.administrativeArea ?? '').trim();
        final province = ArmSphereMapConfig.normalizeProvince(rawProv, fallbackCity: city);
        final country = (p.country ?? '').trim();
        final parts = <String>[
          if (p.street != null && p.street!.trim().isNotEmpty) p.street!.trim(),
          if (p.subLocality != null && p.subLocality!.trim().isNotEmpty) p.subLocality!.trim(),
          if (city.isNotEmpty) city,
          if (province.isNotEmpty && province != city) province,
          if (country.isNotEmpty) country,
        ];
        final formatted = parts.isNotEmpty ? parts.join(', ') : '';
        return ArmSphereGeocodeResult(
          latitude: latitude,
          longitude: longitude,
          name: (p.name ?? city).trim(),
          city: city,
          province: province,
          country: country,
          formattedAddress: formatted,
        );
      }
    } catch (_) {
      // Return null so caller falls back to coordinate display
    }

    return null;
  }

  static ArmSphereGeocodeResult? _parseGeoapifyResult(Map raw) {
    final lat = (raw['lat'] as num?)?.toDouble();
    final lon = (raw['lon'] as num?)?.toDouble();
    if (lat == null || lon == null) return null;

    final city = (raw['city'] ??
            raw['town'] ??
            raw['village'] ??
            raw['county'] ??
            raw['state_district'] ??
            '')
        .toString()
        .trim();
    final rawState = (raw['state'] ?? raw['region'] ?? '').toString().trim();
    final province = ArmSphereMapConfig.normalizeProvince(rawState, fallbackCity: city);
    final country = (raw['country'] ?? '').toString().trim();
    final name = (raw['name'] ?? raw['address_line1'] ?? city).toString().trim();
    final formatted = (raw['formatted'] ??
            [
              if (name.isNotEmpty) name,
              if (city.isNotEmpty && !name.contains(city)) city,
              if (province.isNotEmpty) province,
              if (country.isNotEmpty) country,
            ].join(', '))
        .toString()
        .trim();

    return ArmSphereGeocodeResult(
      latitude: lat,
      longitude: lon,
      name: name.isNotEmpty ? name : formatted,
      city: city,
      province: province,
      country: country,
      formattedAddress: formatted,
    );
  }

  static ArmSphereGeocodeResult? _parsePhotonFeature(Map feature) {
    final geometry = feature['geometry'];
    final props = feature['properties'];
    if (geometry is! Map || props is! Map) return null;
    final coords = geometry['coordinates'];
    if (coords is! List || coords.length < 2) return null;

    final lon = (coords[0] as num?)?.toDouble();
    final lat = (coords[1] as num?)?.toDouble();
    if (lat == null || lon == null) return null;

    final name = (props['name'] ?? props['street'] ?? '').toString().trim();
    final city = (props['city'] ?? props['town'] ?? props['county'] ?? '').toString().trim();
    final rawState = (props['state'] ?? '').toString().trim();
    final province = ArmSphereMapConfig.normalizeProvince(rawState, fallbackCity: city);
    final country = (props['country'] ?? '').toString().trim();

    final parts = <String>[
      if (name.isNotEmpty) name,
      if (props['street'] != null &&
          props['street'].toString().trim().isNotEmpty &&
          props['street'].toString().trim() != name)
        props['street'].toString().trim(),
      if (city.isNotEmpty && city != name) city,
      if (province.isNotEmpty && province != city) province,
      if (country.isNotEmpty) country,
    ];
    final formatted = parts.isNotEmpty ? parts.join(', ') : '';

    return ArmSphereGeocodeResult(
      latitude: lat,
      longitude: lon,
      name: name.isNotEmpty ? name : (city.isNotEmpty ? city : formatted),
      city: city,
      province: province,
      country: country,
      formattedAddress: formatted,
    );
  }
}
