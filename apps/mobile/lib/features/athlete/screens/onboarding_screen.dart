import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/providers/auth_provider.dart';
import '../../../core/config/map_config.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/error_formatter.dart';
import '../../../core/widgets/armsphere_location_picker.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/step_header.dart';
import '../../../core/widgets/sticky_bottom_action_bar.dart';
import '../../verification/providers/verification_provider.dart';
import '../../verification/widgets/face_video_verification_card.dart';

/// Resolves a truthful live ArmSphere competition weight division class label
/// from the athlete's entered weight (kg) and gender division.
String resolveOnboardingWeightClass(double weightKg, String gender) {
  final isFemale = gender.trim().toUpperCase() == 'FEMALE';
  final brackets = isFemale
      ? const <int>[50, 55, 60, 65, 70, 75, 80, 90]
      : const <int>[55, 60, 65, 70, 75, 80, 85, 90, 95, 100, 110];
  for (final cap in brackets) {
    if (weightKg <= cap) return '${cap}kg Class';
  }
  return '+${brackets.last}kg Super Heavy';
}

/// Guided 3-step athlete setup shown directly to every newly registered
/// account (zero intermediate role-intent screen; every user begins as Athlete).
///
/// Payload keys match the backend athlete contract exactly:
///   Step 1 — Identity & Home (displayName, dateOfBirth, gender, province, city, optional area pin)
///   Step 2 — Competition Specs (weightKg, heightCm, reachCm, armDominance)
///   Step 3 — Quick Face Check (optional 10s live face video; skippable)
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const _provinces = <String>[
    'Punjab',
    'Sindh',
    'Khyber Pakhtunkhwa',
    'Balochistan',
    'Gilgit-Baltistan',
    'Azad Kashmir',
    'Islamabad Capital Territory',
  ];

  static const _titles = [
    (
      'Identity & Home',
      'How you appear in rankings and local events.'
    ),
    (
      'Competition Specs',
      'Calibrates your initial weight class and division.'
    ),
    (
      'Quick Face Check',
      'Optional 10-second live face video — or skip for later.'
    ),
  ];

  late final PageController _pageController;
  int _currentStep = 0;
  bool _isLoading = false;

  final _identityHomeFormKey = GlobalKey<FormState>();
  final _specsFormKey = GlobalKey<FormState>();

  // Step 1 — Identity & Home
  final _displayNameController = TextEditingController();
  DateTime _dob = DateTime(2000, 1, 1);
  String _gender = 'MALE';
  final _cityController = TextEditingController();
  String _province = 'Punjab';
  double? _latitude;
  double? _longitude;
  String? _resolvedAddress;

  // Step 2 — Body specs (no preset body weight — athlete enters their own)
  double? _weightKg;
  final _weightController = TextEditingController();
  double _heightCm = 175.0;
  double _reachCm = 175.0;
  String _armDominance = 'RIGHT';

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
  }

  @override
  void dispose() {
    _pageController.dispose();
    _displayNameController.dispose();
    _cityController.dispose();
    _weightController.dispose();
    super.dispose();
  }

  bool _validateCurrentStep() {
    if (_currentStep == 0) {
      return _identityHomeFormKey.currentState?.validate() ?? false;
    }
    if (_currentStep == 1) {
      return _specsFormKey.currentState?.validate() ?? false;
    }
    return true;
  }

  bool _shouldShowFaceVideoStep() {
    return ref.read(verificationStatusProvider).valueOrNull?.isFaceVideoOnlyMode ??
        true;
  }

  Future<void> _next() async {
    if (!_validateCurrentStep()) return;
    final maxStep = _shouldShowFaceVideoStep() ? 2 : 1;
    if (_currentStep < maxStep) {
      HapticFeedback.selectionClick();
      final disableAnim = MediaQuery.disableAnimationsOf(context);
      if (disableAnim) {
        _pageController.jumpToPage(_currentStep + 1);
      } else {
        _pageController.animateToPage(
          _currentStep + 1,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        );
      }
      setState(() => _currentStep++);
      return;
    }
    await _submit();
  }

  void _prev() {
    if (_currentStep > 0) {
      HapticFeedback.selectionClick();
      final disableAnim = MediaQuery.disableAnimationsOf(context);
      if (disableAnim) {
        _pageController.jumpToPage(_currentStep - 1);
      } else {
        _pageController.animateToPage(
          _currentStep - 1,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        );
      }
      setState(() => _currentStep--);
    }
  }

  Future<void> _pickDateOfBirth() async {
    HapticFeedback.selectionClick();
    final tokens = ArmSphereThemeTokens.of(context);
    final picked = await showDatePicker(
      context: context,
      initialDate: _dob,
      firstDate: DateTime(1940),
      lastDate: DateTime.now().subtract(const Duration(days: 365 * 10)),
      helpText: 'Select your date of birth',
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: ColorScheme.dark(
              primary: tokens.primaryAccent,
              onPrimary: const Color(0xFF0E0A06),
              surface: tokens.modalSurface,
              onSurface: tokens.textPure,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() => _dob = picked);
    }
  }

  Future<void> _submit() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    HapticFeedback.mediumImpact();
    try {
      final payload = <String, dynamic>{
        'displayName': _displayNameController.text.trim(),
        'city': _cityController.text.trim(),
        'province': _province,
        if (_latitude != null) 'latitude': _latitude,
        if (_longitude != null) 'longitude': _longitude,
        'locationVisibility': 'AREA',
        if (_weightKg != null) 'weightKg': _weightKg,
        'heightCm': _heightCm,
        'reachCm': _reachCm,
        'armDominance': _armDominance,
        'gender': _gender,
        'dateOfBirth': _dob.toUtc().toIso8601String(),
      };

      await ref.read(authProvider.notifier).completeOnboarding(payload);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(AppErrorFormatter.format(e)),
            backgroundColor: AppTheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final isClassic = tokens.visualTheme == ArmSphereVisualTheme.classicArena;
    final Color formGlassColor = isClassic
        ? const Color(0xFF07070A).withValues(alpha: 0.72)
        : const Color(0xFF0C0805).withValues(alpha: 0.74);
    final bool showFaceVideoStep =
        ref.watch(verificationStatusProvider).valueOrNull?.isFaceVideoOnlyMode ??
            true;
    final int totalSteps = showFaceVideoStep ? 3 : 2;
    final bool isKeyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final disableAnim = MediaQuery.disableAnimationsOf(context);

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.arenaBackdrop,
      backdropMode: MythicBackdropMode.section,
      topScrimOpacity: 0.78,
      midScrimOpacity: 0.62,
      bottomScrimOpacity: 0.90,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: Text(
          'Complete Profile',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontWeight: FontWeight.w900,
            fontSize: 19,
            color: tokens.textPure,
            shadows: tokens.adaptiveTextShadows,
          ),
        ),
        actions: [
          TextButton(
            key: const ValueKey('onboarding_skip_to_tour_btn'),
            onPressed: () async {
              HapticFeedback.lightImpact();
              await ref.read(authProvider.notifier).skipOnboarding();
            },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Skip to Tour',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    color: tokens.primaryAccentLight,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(width: 3),
                Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 11.5,
                  color: tokens.primaryAccentLight,
                ),
                const SizedBox(width: 6),
              ],
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            AnimatedContainer(
              duration: disableAnim
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              height: isKeyboardOpen ? 4.0 : 12.0,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 540),
                child: StepHeader(
                  step: _currentStep + 1,
                  totalSteps: totalSteps,
                  title: _titles[_currentStep].$1,
                  subtitle: _titles[_currentStep].$2,
                ),
              ),
            ),
            Expanded(
              child: PageView(
                controller: _pageController,
                physics: const NeverScrollableScrollPhysics(),
                onPageChanged: (index) => setState(() => _currentStep = index),
                children: [
                  _buildPageWrapper(
                    formKey: _identityHomeFormKey,
                    glassColor: formGlassColor,
                    tokens: tokens,
                    child: _buildIdentityAndHomeStep(tokens),
                  ),
                  _buildPageWrapper(
                    formKey: _specsFormKey,
                    glassColor: formGlassColor,
                    tokens: tokens,
                    child: _buildSpecsStep(tokens),
                  ),
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 540),
                      child: SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            FaceVideoVerificationCard(
                              showSkipButton: true,
                              skipLabel: 'Skip for now & Finish',
                              onSkip: _isLoading ? null : _submit,
                              onSubmitted: _isLoading ? null : _submit,
                            ),
                            if (_isLoading) ...[
                              const SizedBox(height: 12),
                              Center(
                                child: CircularProgressIndicator(
                                  color: tokens.primaryAccent,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _currentStep == 2
          ? SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: OutlinedButton.icon(
                  onPressed: _isLoading ? null : _prev,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                    foregroundColor: tokens.textPure,
                    side: BorderSide(color: tokens.cardBorder, width: 1.2),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppTheme.radiusMedium),
                    ),
                  ),
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: const Text(
                    'Back to Competition Specs',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            )
          : StickyBottomActionBar(
              primaryActionLabel: (!showFaceVideoStep && _currentStep == 1)
                  ? 'Complete Profile'
                  : 'Continue',
              primaryActionIcon: (!showFaceVideoStep && _currentStep == 1)
                  ? Icons.check_circle_outline_rounded
                  : Icons.arrow_forward_rounded,
              isLoading: _isLoading,
              onPrimaryAction: _isLoading ? null : _next,
              secondaryAction: _currentStep > 0
                  ? OutlinedButton(
                      onPressed: _isLoading ? null : _prev,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: tokens.textPure,
                        side: BorderSide(color: tokens.cardBorder, width: 1.2),
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusMedium),
                        ),
                        textStyle: const TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: const Text('Back'),
                    )
                  : null,
              disclaimerText: _currentStep == 0
                  ? 'You can update stats and details anytime from your Passport.'
                  : (showFaceVideoStep
                      ? 'Next: optional 10-second face check (you can skip it).'
                      : null),
            ),
    );
  }

  Widget _buildPageWrapper({
    required GlobalKey<FormState> formKey,
    required Color glassColor,
    required ArmSphereThemeTokens tokens,
    required Widget child,
  }) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
          child: Container(
            key: const ValueKey('onboarding_smoked_glass_card'),
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: glassColor,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: tokens.cardBorder.withValues(alpha: 0.9),
                width: 1.1,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.48),
                  blurRadius: 24,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: Form(
              key: formKey,
              child: child,
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _fieldDecoration({
    required ArmSphereThemeTokens tokens,
    required String label,
    String? hint,
    required IconData icon,
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: TextStyle(
        color: tokens.textSecondary,
        fontWeight: FontWeight.w600,
        fontSize: 13.5,
      ),
      hintStyle: TextStyle(color: tokens.textMuted, fontSize: 13),
      prefixIcon: Icon(icon, color: tokens.primaryAccent, size: 20),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: Colors.black.withValues(alpha: 0.34),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: tokens.cardBorder),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: tokens.cardBorder),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: tokens.primaryAccent, width: 1.4),
      ),
    );
  }

  // ── Step 1: Identity & Home ─────────────────────────────────────────
  Widget _buildIdentityAndHomeStep(ArmSphereThemeTokens tokens) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          key: const ValueKey('onboarding_display_name_field'),
          controller: _displayNameController,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.next,
          style: TextStyle(color: tokens.textPure, fontSize: 15, fontWeight: FontWeight.w600),
          decoration: _fieldDecoration(
            tokens: tokens,
            label: 'Display / Ring Name',
            hint: 'e.g. Iron Grip Tariq',
            icon: Icons.badge_outlined,
          ),
          validator: (value) {
            if (value == null || value.trim().isEmpty) {
              return 'Please enter your athlete display name';
            }
            if (value.trim().length < 2) {
              return 'Display name must be at least 2 characters';
            }
            return null;
          },
        ),
        const SizedBox(height: 14),
        InkWell(
          onTap: _pickDateOfBirth,
          borderRadius: BorderRadius.circular(12),
          child: InputDecorator(
            decoration: _fieldDecoration(
              tokens: tokens,
              label: 'Date of Birth',
              icon: Icons.calendar_today_outlined,
              suffixIcon: Icon(Icons.arrow_drop_down, color: tokens.textSecondary),
            ),
            child: Text(
              '${_dob.day.toString().padLeft(2, '0')} ${_monthName(_dob.month)} ${_dob.year}',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: tokens.textPure,
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          initialValue: _gender,
          dropdownColor: tokens.modalSurface,
          style: TextStyle(color: tokens.textPure, fontSize: 14.5, fontWeight: FontWeight.w600),
          decoration: _fieldDecoration(
            tokens: tokens,
            label: 'Gender Division',
            icon: Icons.people_outline,
          ),
          items: const [
            DropdownMenuItem(value: 'MALE', child: Text('Male')),
            DropdownMenuItem(value: 'FEMALE', child: Text('Female')),
          ],
          onChanged: (val) {
            if (val != null) setState(() => _gender = val);
          },
        ),
        const SizedBox(height: 18),
        Divider(color: tokens.cardBorder.withValues(alpha: 0.7), height: 1),
        const SizedBox(height: 16),
        ArmSphereLocationFieldCard(
          title: 'Pin Your Training Area (Optional)',
          subtitle: 'Location fuzzed ~1 km for privacy',
          latitude: _latitude,
          longitude: _longitude,
          resolvedAddress: _resolvedAddress,
          onPickLocation: () async {
            final picked = await ArmSphereLocationPicker.show(
              context,
              title: 'Select Your Home Area',
              initialLatitude: _latitude,
              initialLongitude: _longitude,
              initialLabel: _resolvedAddress ?? _cityController.text,
            );
            if (picked == null || !mounted) return;
            final normalizedProv = ArmSphereMapConfig.normalizeProvince(
              picked.province,
              fallbackCity: picked.city,
            );
            setState(() {
              _latitude = picked.latitude;
              _longitude = picked.longitude;
              _resolvedAddress = picked.formattedAddress;
              if (_provinces.contains(normalizedProv)) {
                _province = normalizedProv;
              }
              if (picked.city.trim().isNotEmpty) {
                _cityController.text = picked.city.trim();
              }
            });
          },
          onClear: () {
            setState(() {
              _latitude = null;
              _longitude = null;
              _resolvedAddress = null;
            });
          },
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          initialValue: _province,
          dropdownColor: tokens.modalSurface,
          style: TextStyle(color: tokens.textPure, fontSize: 14.5, fontWeight: FontWeight.w600),
          decoration: _fieldDecoration(
            tokens: tokens,
            label: 'Province / Territory',
            icon: Icons.map_outlined,
          ),
          items: _provinces
              .map((p) => DropdownMenuItem(value: p, child: Text(p)))
              .toList(),
          onChanged: (val) {
            if (val != null) setState(() => _province = val);
          },
        ),
        const SizedBox(height: 14),
        TextFormField(
          key: const ValueKey('onboarding_city_field'),
          controller: _cityController,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          style: TextStyle(color: tokens.textPure, fontSize: 15, fontWeight: FontWeight.w600),
          decoration: _fieldDecoration(
            tokens: tokens,
            label: 'City / Municipality',
            hint: 'e.g. Lahore, Karachi, Rawalpindi',
            icon: Icons.location_city_outlined,
          ),
          validator: (value) {
            if (value == null || value.trim().isEmpty) {
              return 'Please enter your city';
            }
            return null;
          },
        ),
      ],
    );
  }

  // ── Step 2: Competition specs ───────────────────────────────────────
  Widget _buildSpecsStep(ArmSphereThemeTokens tokens) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          key: const ValueKey('onboarding_weight_field'),
          controller: _weightController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: TextStyle(
            color: tokens.textPure,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
          decoration: _fieldDecoration(
            tokens: tokens,
            label: 'Body Weight (kg)',
            hint: 'Enter your current body weight (e.g. 60)',
            icon: Icons.monitor_weight_outlined,
          ),
          onChanged: (raw) {
            final parsed = double.tryParse(raw.trim());
            setState(() {
              _weightKg =
                  (parsed != null && parsed >= 30 && parsed <= 260)
                      ? parsed
                      : null;
            });
          },
          validator: (raw) {
            final parsed = double.tryParse((raw ?? '').trim());
            if (parsed == null || parsed < 30 || parsed > 260) {
              return 'Please enter your body weight (30–260 kg)';
            }
            return null;
          },
        ),
        const SizedBox(height: 16),
        _SpecSlider(
          label: 'Standing Height',
          value: _heightCm,
          min: 100,
          max: 230,
          suffix: 'cm',
          decimals: 0,
          onChanged: (v) => setState(() => _heightCm = v),
        ),
        const SizedBox(height: 16),
        _SpecSlider(
          label: 'Arm Reach (Wingspan)',
          value: _reachCm,
          min: 100,
          max: 230,
          suffix: 'cm',
          decimals: 0,
          onChanged: (v) => setState(() => _reachCm = v),
        ),
        const SizedBox(height: 18),
        DropdownButtonFormField<String>(
          initialValue: _armDominance,
          dropdownColor: tokens.modalSurface,
          style: TextStyle(color: tokens.textPure, fontSize: 14.5, fontWeight: FontWeight.w600),
          decoration: _fieldDecoration(
            tokens: tokens,
            label: 'Dominant Pulling Arm',
            icon: Icons.sports_kabaddi,
          ),
          items: const [
            DropdownMenuItem(value: 'RIGHT', child: Text('Right Arm')),
            DropdownMenuItem(value: 'LEFT', child: Text('Left Arm')),
            DropdownMenuItem(value: 'AMBIDEXTROUS', child: Text('Ambidextrous (Both Arms)')),
          ],
          onChanged: (val) {
            if (val != null) setState(() => _armDominance = val);
          },
        ),
        const SizedBox(height: 18),
        ElevatedActionCard(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(Icons.info_outline, size: 18, color: tokens.primaryAccent),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Officials verify weight at tournament weigh-in. Self-reported metrics calibrate your initial division.',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: tokens.textSecondary,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static String _monthName(int month) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return months[month - 1];
  }
}

class _SpecSlider extends StatelessWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final String suffix;
  final int decimals;
  final String? liveBadgeLabel;
  final ValueChanged<double> onChanged;

  const _SpecSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.suffix,
    required this.decimals,
    this.liveBadgeLabel,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final int currentTick = value.round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: tokens.textPure,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
              decoration: BoxDecoration(
                color: tokens.primaryAccent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                border: Border.all(
                  color: tokens.primaryAccent.withValues(alpha: 0.72),
                  width: 1.0,
                ),
              ),
              child: Text(
                '${value.toStringAsFixed(decimals)} $suffix',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  color: tokens.primaryAccentLight,
                  fontWeight: FontWeight.w800,
                  fontSize: 13.5,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
        if (liveBadgeLabel != null) ...[
          const SizedBox(height: 6),
          Container(
            key: const ValueKey('onboarding_live_weight_class_badge'),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFFD4AF5A).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: const Color(0xFFD4AF5A).withValues(alpha: 0.45),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.emoji_events_outlined,
                  size: 13,
                  color: tokens.primaryAccentLight,
                ),
                const SizedBox(width: 6),
                Text(
                  liveBadgeLabel!,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.25,
                    color: tokens.primaryAccentLight,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: const Color(0xFFD4AF5A),
            inactiveTrackColor: Colors.white.withValues(alpha: 0.16),
            thumbColor: const Color(0xFFE8C46A),
            overlayColor: const Color(0xFFD4AF5A).withValues(alpha: 0.18),
            trackHeight: 5,
            thumbShape: const RoundSliderThumbShape(
              enabledThumbRadius: 9,
              elevation: 3,
            ),
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: (max - min).round(),
            onChanged: (v) {
              if (v.round() != currentTick) {
                HapticFeedback.selectionClick();
              }
              onChanged(v);
            },
          ),
        ),
      ],
    );
  }
}
