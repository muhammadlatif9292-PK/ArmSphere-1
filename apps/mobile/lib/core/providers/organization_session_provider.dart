import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../api/repositories.dart';
import 'dependency_providers.dart';
import 'state_providers.dart';
import '../storage/hive_storage.dart';
import '../storage/secure_storage.dart';

class OrganizationSessionState {
  final String? orgId;
  final String? orgName;
  final String? orgSlug;
  final String? abbreviation;
  final String? bio;
  final String? province;
  final String? city;
  final String? contactEmail;
  final String? contactPhone;
  final String? socialHandle;
  final String? websiteUrl;
  final Map<String, String> socialLinks;
  final String? logoUrl;
  final String? foundationDate;
  final String? token;
  final bool isOnboarded;
  final String? onboardingCompletedAt;
  final bool isAuthenticated;
  final String? presidentName;

  const OrganizationSessionState({
    this.orgId,
    this.orgName,
    this.orgSlug,
    this.abbreviation,
    this.bio,
    this.province,
    this.city,
    this.contactEmail,
    this.contactPhone,
    this.socialHandle,
    this.websiteUrl,
    this.socialLinks = const <String, String>{},
    this.logoUrl,
    this.foundationDate,
    this.token,
    this.isOnboarded = false,
    this.onboardingCompletedAt,
    this.isAuthenticated = false,
    this.presidentName,
  });

  /// Returns true ONLY when the organization has never completed first-time setup.
  /// Existing live orgs (with `onboardingCompletedAt != null` or `isOnboarded == true`)
  /// proceed directly to the Organization Executive Deck.
  bool get needsOnboarding {
    final completed = onboardingCompletedAt?.trim();
    if (completed != null && completed.isNotEmpty) return false;
    return !isOnboarded;
  }

  OrganizationSessionState copyWith({
    String? orgId,
    String? orgName,
    String? orgSlug,
    String? abbreviation,
    String? bio,
    String? province,
    String? city,
    String? contactEmail,
    String? contactPhone,
    String? socialHandle,
    String? websiteUrl,
    Map<String, String>? socialLinks,
    String? logoUrl,
    bool clearLogoUrl = false,
    String? foundationDate,
    String? token,
    bool? isOnboarded,
    String? onboardingCompletedAt,
    bool? isAuthenticated,
    String? presidentName,
  }) {
    return OrganizationSessionState(
      orgId: orgId ?? this.orgId,
      orgName: orgName ?? this.orgName,
      orgSlug: orgSlug ?? this.orgSlug,
      abbreviation: abbreviation ?? this.abbreviation,
      bio: bio ?? this.bio,
      province: province ?? this.province,
      city: city ?? this.city,
      contactEmail: contactEmail ?? this.contactEmail,
      contactPhone: contactPhone ?? this.contactPhone,
      socialHandle: socialHandle ?? this.socialHandle,
      websiteUrl: websiteUrl ?? this.websiteUrl,
      socialLinks: socialLinks ?? this.socialLinks,
      logoUrl: clearLogoUrl ? null : (logoUrl ?? this.logoUrl),
      foundationDate: foundationDate ?? this.foundationDate,
      token: token ?? this.token,
      isOnboarded: isOnboarded ?? this.isOnboarded,
      onboardingCompletedAt:
          onboardingCompletedAt ?? this.onboardingCompletedAt,
      isAuthenticated: isAuthenticated ?? this.isAuthenticated,
      presidentName: presidentName ?? this.presidentName,
    );
  }

  Map<String, dynamic> toJson() => {
        'orgId': orgId,
        'orgName': orgName,
        'orgSlug': orgSlug,
        'abbreviation': abbreviation,
        'bio': bio,
        'province': province,
        'city': city,
        'contactEmail': contactEmail,
        'contactPhone': contactPhone,
        'socialHandle': socialHandle,
        'websiteUrl': websiteUrl,
        'socialLinks': socialLinks,
        'logoUrl': logoUrl,
        'foundationDate': foundationDate,
        'token': token,
        'isOnboarded': isOnboarded,
        'onboardingCompletedAt': onboardingCompletedAt,
        'isAuthenticated': isAuthenticated,
        'presidentName': presidentName,
      };

  static String? _cleanString(dynamic value) {
    if (value == null) return null;
    final s = value.toString().trim();
    return s.isEmpty ? null : s;
  }

  static Map<String, String> _cleanSocialLinks(dynamic value) {
    if (value is! Map) return const <String, String>{};
    final result = <String, String>{};
    value.forEach((k, v) {
      final key = k.toString().trim().toLowerCase();
      final val = v?.toString().trim() ?? '';
      if (key.isNotEmpty && val.isNotEmpty && val.startsWith('https://')) {
        result[key] = val;
      }
    });
    return Map<String, String>.unmodifiable(result);
  }

  factory OrganizationSessionState.fromJson(Map<String, dynamic> json) {
    final completedAt = _cleanString(json['onboardingCompletedAt']);
    return OrganizationSessionState(
      orgId: _cleanString(json['orgId']),
      orgName: _cleanString(json['orgName']),
      orgSlug: _cleanString(json['orgSlug']),
      abbreviation: _cleanString(json['abbreviation'] ?? json['shortCode']),
      bio: _cleanString(json['bio'] ?? json['description']),
      province: _cleanString(json['province']),
      city: _cleanString(json['city']),
      contactEmail: _cleanString(json['contactEmail']),
      contactPhone: _cleanString(json['contactPhone']),
      socialHandle: _cleanString(json['socialHandle']),
      websiteUrl: _cleanString(json['websiteUrl']),
      socialLinks: _cleanSocialLinks(json['socialLinks']),
      logoUrl: _cleanString(json['logoUrl']),
      foundationDate: _cleanString(json['foundationDate']),
      token: _cleanString(json['token']),
      isOnboarded: json['isOnboarded'] == true || completedAt != null,
      onboardingCompletedAt: completedAt,
      isAuthenticated: json['isAuthenticated'] == true,
      presidentName: _cleanString(json['presidentName']),
    );
  }
}

class OrganizationSessionNotifier
    extends StateNotifier<OrganizationSessionState> {
  final HiveStorage _hiveStorage;
  final SecureStorage _secureStorage;
  final OrganizationRepository _orgRepo;
  static const String _kCacheKey = 'active_organization_session_v1';

  OrganizationSessionNotifier(
    this._hiveStorage,
    this._secureStorage,
    this._orgRepo,
  ) : super(const OrganizationSessionState()) {
    _loadSavedSession();
  }

  void _loadSavedSession() {
    try {
      final cached = _hiveStorage.getCachedData(_kCacheKey);
      if (cached != null) {
        final map = cached is String
            ? jsonDecode(cached)
            : Map<String, dynamic>.from(cached as Map);
        state = OrganizationSessionState.fromJson(map);
        if (state.isAuthenticated &&
            state.token != null &&
            state.token!.isNotEmpty) {
          _secureStorage.setAccessToken(state.token!);
        }
      }
    } catch (_) {}
  }

  OrganizationSessionState _mergeOrgMap({
    required OrganizationSessionState base,
    required Map<String, dynamic> org,
    String? tokenOverride,
    bool preserveLogoIfMissing = false,
  }) {
    String? clean(dynamic value) {
      if (value == null) return null;
      final s = value.toString().trim();
      return s.isEmpty ? null : s;
    }

    final completedAt = org.containsKey('onboardingCompletedAt')
        ? clean(org['onboardingCompletedAt'])
        : base.onboardingCompletedAt;
    final hasLogoKey = org.containsKey('logoUrl');
    final incomingLogo = hasLogoKey ? clean(org['logoUrl']) : base.logoUrl;

    return OrganizationSessionState(
      orgId: clean(org['id']) ?? base.orgId,
      orgName: clean(org['name']) ?? base.orgName,
      orgSlug: clean(org['slug']) ?? base.orgSlug,
      abbreviation: (org.containsKey('abbreviation') || org.containsKey('shortCode'))
          ? clean(org['abbreviation'] ?? org['shortCode'])?.toUpperCase()
          : base.abbreviation,
      bio: (org.containsKey('bio') || org.containsKey('description'))
          ? clean(org['bio'] ?? org['description'])
          : base.bio,
      province: org.containsKey('province') ? clean(org['province']) : base.province,
      city: org.containsKey('city') ? clean(org['city']) : base.city,
      contactEmail: org.containsKey('contactEmail')
          ? clean(org['contactEmail'])
          : base.contactEmail,
      contactPhone: org.containsKey('contactPhone')
          ? clean(org['contactPhone'])
          : base.contactPhone,
      socialHandle: org.containsKey('socialHandle')
          ? clean(org['socialHandle'])
          : base.socialHandle,
      websiteUrl: org.containsKey('websiteUrl')
          ? clean(org['websiteUrl'])
          : base.websiteUrl,
      socialLinks: org.containsKey('socialLinks')
          ? OrganizationSessionState._cleanSocialLinks(org['socialLinks'])
          : base.socialLinks,
      logoUrl: (preserveLogoIfMissing && incomingLogo == null)
          ? base.logoUrl
          : incomingLogo,
      foundationDate: org.containsKey('foundationDate')
          ? clean(org['foundationDate'])
          : base.foundationDate,
      token: tokenOverride ?? base.token,
      isOnboarded:
          org['isOnboarded'] == true || completedAt != null || base.isOnboarded,
      onboardingCompletedAt: completedAt,
      isAuthenticated: true,
      presidentName: org.containsKey('presidentName')
          ? clean(org['presidentName'])
          : base.presidentName,
    );
  }

  Future<void> loginWithCode({
    required String organizationId,
    required String accessCode,
  }) async {
    final res = await _orgRepo.verifyAccessCode(
      organizationId: organizationId,
      accessCode: accessCode,
    );

    final org = res['organization'] is Map
        ? Map<String, dynamic>.from(res['organization'])
        : <String, dynamic>{};
    final token = res['token']?.toString();

    if (token != null && token.isNotEmpty) {
      await _secureStorage.setAccessToken(token);
    }

    final completedAt =
        OrganizationSessionState._cleanString(org['onboardingCompletedAt']);
    state = _mergeOrgMap(
      base: OrganizationSessionState(
        orgId: organizationId,
        orgName: 'Organization',
        token: token,
        isOnboarded: org['isOnboarded'] == true || completedAt != null,
        onboardingCompletedAt: completedAt,
        isAuthenticated: true,
      ),
      org: org,
      tokenOverride: token,
    );

    await _hiveStorage.cacheData(_kCacheKey, state.toJson());
  }

  Future<void> applyOrganizationUpdate(
    Map<String, dynamic> org, {
    bool preserveLogoIfMissing = false,
  }) async {
    state = _mergeOrgMap(
      base: state,
      org: org,
      preserveLogoIfMissing: preserveLogoIfMissing,
    );
    await _hiveStorage.cacheData(_kCacheKey, state.toJson());
  }

  Future<void> markOnboarded({
    required String presidentName,
    required String province,
    required String city,
    String? abbreviation,
    String? bio,
    String? contactEmail,
    String? contactPhone,
    String? socialHandle,
    String? websiteUrl,
    Map<String, String>? socialLinks,
    String? logoUrl,
    String? onboardingCompletedAt,
  }) async {
    state = state.copyWith(
      isOnboarded: true,
      onboardingCompletedAt:
          onboardingCompletedAt ?? DateTime.now().toUtc().toIso8601String(),
      presidentName: presidentName,
      province: province,
      city: city,
      abbreviation: abbreviation?.trim().isNotEmpty == true
          ? abbreviation!.trim().toUpperCase()
          : state.abbreviation,
      bio: bio,
      contactEmail: contactEmail,
      contactPhone: contactPhone,
      socialHandle: socialHandle,
      websiteUrl: websiteUrl,
      socialLinks: socialLinks,
      logoUrl: logoUrl,
    );
    await _hiveStorage.cacheData(_kCacheKey, state.toJson());
  }

  Future<void> refreshSessionFromServer() async {
    final id = state.orgId;
    if (!state.isAuthenticated || id == null || id.isEmpty) return;
    try {
      final latest = await _orgRepo.getOrganizationById(id);
      if (latest.isNotEmpty) {
        await applyOrganizationUpdate(latest, preserveLogoIfMissing: true);
      }
    } catch (_) {}
  }

  Future<void> lockOrLogout() async {
    state = const OrganizationSessionState();
    await _hiveStorage.deleteCachedData(_kCacheKey);
    await _secureStorage.clearSession();
  }
}

final organizationSessionProvider =
    StateNotifierProvider<OrganizationSessionNotifier, OrganizationSessionState>(
        (ref) {
  final hive = ref.watch(hiveStorageProvider);
  final secure = ref.watch(secureStorageProvider);
  final repo = ref.watch(organizationRepositoryProvider);
  return OrganizationSessionNotifier(hive, secure, repo);
});
