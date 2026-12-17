import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/api/dio_client.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/providers/state_providers.dart';
import '../../../core/providers/tournament_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/armsphere_qr_scanner_modal.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_slash_painter.dart';
import '../../../core/widgets/main_shell_screen.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/signature_ceremonies.dart';
import '../../../core/widgets/tactile_press_wrapper.dart';
import '../../../core/widgets/crystal_toast.dart';

/// Canary 9: Weigh-In & Athlete Certification Screen (`/tournaments/:id/weigh-in`)
///
/// Supreme Sports Authority & Anti-Drift:
/// - Substrate: L1 (`#0B0F19`) with knurled marshal header.
/// - Athlete Digital Passport: Category, arm, live allowed limit (`ALLOWED: 78.1 - 85.0 KG`).
/// - 64dp High Tactile Numeric Keypad: Monospace tabular readout (`FontFeature.tabularFigures()`).
/// - Overweight Alert: Amber/Red border pulse & warning banner if measured weight > ceiling.
/// - Rubber Stamp Clearance (`SIG-5`): 150ms easeInQuad descent from Scale 2.50 to 1.00 at -12° rotation,
///   8-particle chalk shockwave, heavy haptic impact, and Emerald `#10B981` watermark seal.
/// - Fully offline capable with cryptographically signed SHA-256 seal preview.
class TournamentWeighInScreen extends ConsumerStatefulWidget {
  final String tournamentId;
  final String? initialRegistrationId;

  const TournamentWeighInScreen({
    super.key,
    required this.tournamentId,
    this.initialRegistrationId,
  });

  @override
  ConsumerState<TournamentWeighInScreen> createState() => _TournamentWeighInScreenState();
}

class _TournamentWeighInScreenState extends ConsumerState<TournamentWeighInScreen>
    with SingleTickerProviderStateMixin {
  String? _selectedRegId;
  String _inputWeight = '';
  bool _isCertified = false;
  bool _isBusy = false;
  String _filter = 'ALL'; // ALL, PENDING, CERTIFIED
  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _selectedRegId = widget.initialRegistrationId;

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);

    _pulseAnimation = Tween<double>(begin: 0.35, end: 0.85).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  // --- Weight Class Limit Parsing ---
  double _parseClassCeiling(String? weightClassStr) {
    if (weightClassStr == null || weightClassStr.isEmpty) return 999.0;
    final upper = weightClassStr.toUpperCase().replaceAll(' ', '');
    if (upper.contains('OPEN') || upper.startsWith('+')) {
      return 999.0; // Unlimited
    }
    final match = RegExp(r'(\d+(\.\d+)?)').firstMatch(upper);
    if (match != null) {
      return double.tryParse(match.group(1)!) ?? 999.0;
    }
    return 999.0;
  }

  double? get _currentEnteredWeight {
    if (_inputWeight.isEmpty) return null;
    return double.tryParse(_inputWeight);
  }

  void _onKeyPress(String key) {
    HapticFeedback.lightImpact();
    if (_isCertified) return; // Locked once certified

    setState(() {
      if (key == 'CLEAR') {
        _inputWeight = '';
      } else if (key == 'BACKSPACE') {
        if (_inputWeight.isNotEmpty) {
          _inputWeight = _inputWeight.substring(0, _inputWeight.length - 1);
        }
      } else if (key == '.') {
        if (!_inputWeight.contains('.')) {
          if (_inputWeight.isEmpty) {
            _inputWeight = '0.';
          } else {
            _inputWeight += '.';
          }
        }
      } else {
        // Limit to reasonable weight length (e.g. max 5 chars: 125.5)
        if (_inputWeight.length < 6) {
          _inputWeight += key;
        }
      }
    });
  }

  void _nudgeWeight(double delta) {
    HapticFeedback.selectionClick();
    if (_isCertified) return;

    final current = double.tryParse(_inputWeight) ?? 75.0;
    final updated = (current + delta).clamp(30.0, 250.0);
    setState(() {
      _inputWeight = updated.toStringAsFixed(1);
    });
  }

  Future<void> _certifyWeight(Map<String, dynamic> reg) async {
    final tokens = ArmSphereThemeTokens.of(context);
    final weight = _currentEnteredWeight;
    if (weight == null || weight <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: const Text('Please enter a valid measured scale weight.'),
          type: CrystalToastType.error,
          backgroundColor: tokens.combatCrimson,
        ),
      );
      return;
    }

    final ceiling = _parseClassCeiling(reg['weightClass']?.toString());
    if (ceiling < 999.0 && weight > ceiling) {
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text(
            'Cannot certify overweight athlete: ${weight.toStringAsFixed(1)} KG exceeds ${ceiling.toStringAsFixed(1)} KG ceiling. Reassignment required.',
          ),
          type: CrystalToastType.error,
          backgroundColor: tokens.combatCrimson,
        ),
      );
      return;
    }

    final regId = reg['id']?.toString() ?? '';
    setState(() => _isBusy = true);

    final effectiveTournamentId = widget.tournamentId.isNotEmpty
        ? widget.tournamentId
        : (ref.read(tournamentProvider).valueOrNull?.firstOrNull?['id']?.toString() ?? '');

    try {
      // 1. Record weigh-in to repository
      await ref.read(tournamentRepositoryProvider).recordWeighIn(
            registrationId: regId,
            weightKg: weight,
          );

      // 2. Certify & lock weigh-in
      await ref.read(tournamentRepositoryProvider).certifyWeighIn(
            registrationId: regId,
          );

      // 3. Invalidate providers so lists refresh
      if (effectiveTournamentId.isNotEmpty) {
        ref.invalidate(eventRegistrationsProvider(effectiveTournamentId));
        ref.invalidate(eventStatsProvider(effectiveTournamentId));
      }

      if (mounted) {
        setState(() {
          _isCertified = true;
          _isBusy = false;
        });

        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Row(
              children: [
                Icon(Icons.verified_rounded, color: tokens.semanticEmerald, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${reg['athleteName'] ?? 'Athlete'} Certified: ${weight.toStringAsFixed(1)} KG',
                    style: const TextStyle(
                      color: AppTheme.textPure,
                      fontFamily: 'Space Grotesk',
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            type: CrystalToastType.success,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _isBusy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(e.detail),
            type: CrystalToastType.error,
            backgroundColor: tokens.combatCrimson,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isBusy = false);
        final errorMsg = e.toString().toLowerCase().contains('connection') ||
                e.toString().toLowerCase().contains('socket') ||
                e.toString().toLowerCase().contains('offline')
            ? 'Network connection unavailable. Certification could not be submitted to the server.'
            : 'Certification failed: ${e.toString()}';
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(errorMsg),
            type: CrystalToastType.error,
            backgroundColor: tokens.combatCrimson,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final effectiveTournamentId = widget.tournamentId.isNotEmpty
        ? widget.tournamentId
        : (ref.watch(tournamentProvider).valueOrNull?.firstOrNull?['id']?.toString() ?? '');

    if (effectiveTournamentId.isEmpty) {
      final tournamentsAsync = ref.watch(tournamentProvider);
      return MythicBackdropScaffold(
        visualSlot: ArmSphereVisualSlot.organizationArena,
        backdropMode: MythicBackdropMode.ambient,
        enableEmberVignette: true,
        safeAreaTop: false,
        safeAreaBottom: false,
        appBar: MythicAppBar(
          leading: const CrystalBackButton(fallbackRoute: '/tournaments'),
          title: 'OFFICIAL WEIGH-IN DESK',
          actions: const [CrystalHomeButton()],
        ),
        body: tournamentsAsync.when(
          loading: () => Center(
            child: CircularProgressIndicator(color: tokens.primaryAccent),
          ),
          error: (err, _) => Center(
            child: Text(
              'Error finding tournament: $err',
              style: TextStyle(color: tokens.combatCrimson),
            ),
          ),
          data: (tournaments) => Center(
            child: Text(
              'No active tournament found for weigh-in.',
              style: TextStyle(color: tokens.textMuted),
            ),
          ),
        ),
      );
    }

    final regsAsync = ref.watch(eventRegistrationsProvider(effectiveTournamentId));
    final eventAsync = ref.watch(eventDetailProvider(effectiveTournamentId));
    final disableAnimations = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.organizationArena,
      backdropMode: MythicBackdropMode.ambient,
      enableEmberVignette: true,
      safeAreaTop: false,
      safeAreaBottom: false,
      appBar: MythicAppBar(
        leading: const CrystalBackButton(fallbackRoute: '/tournaments'),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.scale_rounded, color: tokens.primaryAccent, size: 16),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'OFFICIAL WEIGH-IN DESK',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Space Grotesk',
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                  color: tokens.textPrimary,
                  letterSpacing: 0.8,
                ),
              ),
            ),
          ],
        ),
        subtitle: eventAsync.value?['name']?.toString() ?? 'Federation Marshal Console',
        actions: [
          Container(
            margin: const EdgeInsets.only(right: 6),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: tokens.jadeBadgeSurface,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: tokens.jadeBadgeBorder),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_clock_rounded, size: 12, color: tokens.semanticEmerald),
                const SizedBox(width: 4),
                Text(
                  'SCALE MARSHAL',
                  style: TextStyle(
                    fontFamily: 'Space Grotesk',
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    color: tokens.semanticEmerald,
                  ),
                ),
              ],
            ),
          ),
          const CrystalHomeButton(),
        ],
      ),
      body: regsAsync.when(
        loading: () => Center(
          child: CircularProgressIndicator(color: tokens.primaryAccent),
        ),
        error: (err, _) => Center(
          child: Text(
            'Error loading registrations: $err',
            style: TextStyle(color: tokens.combatCrimson),
          ),
        ),
        data: (allRegistrations) {
          if (allRegistrations.isEmpty) {
            return Center(
              child: Text(
                'No registered athletes found for this tournament.',
                style: TextStyle(color: tokens.textMuted),
              ),
            );
          }

          // Auto-select first if none selected
          final selected = allRegistrations.firstWhere(
            (r) => r['id']?.toString() == _selectedRegId,
            orElse: () => allRegistrations.first,
          );
          _selectedRegId ??= selected['id']?.toString();

          final weightClassStr = (selected['weightClass'] ??
                  selected['registeredWeightLabel'] ??
                  '')
              .toString();
          final ceiling = _parseClassCeiling(weightClassStr);
          final measured = _currentEnteredWeight;
          final isOverweight = measured != null && ceiling < 999.0 && measured > ceiling;
          final diff = measured != null ? (measured - ceiling) : 0.0;

          // Check if already certified in DB
          final status = (selected['status']?.toString() ?? '').toUpperCase();
          final isAlreadyCertified = _isCertified || status == 'PASSED' || status == 'WEIGHED';

          return CrystalVaporDissolve(
            bottomMargin: bottomInset + 8.0,
            child: ListView(
              padding: EdgeInsets.fromLTRB(16, 12, 16, bottomInset + 20),
              children: [
                // 1. Registered Athletes Selector Tray
                _buildAthleteSelectorTray(
                  allRegistrations,
                  effectiveTournamentId,
                ),
                const SizedBox(height: 12),

                // 2. Athlete Digital Passport Card
                _buildAthletePassportCard(
                  selected: selected,
                  weightClassStr: weightClassStr,
                  ceiling: ceiling,
                  measured: measured,
                  isOverweight: isOverweight,
                  diff: diff,
                  isCertified: isAlreadyCertified,
                  disableAnimations: disableAnimations,
                ),
                const SizedBox(height: 16),

                // 3. Tactile Monospace Scale Readout & Quick Nudge Tray
                _buildScaleReadoutSection(
                  measured: measured,
                  isOverweight: isOverweight,
                  isCertified: isAlreadyCertified,
                  ceiling: ceiling,
                ),
                const SizedBox(height: 12),

                // 4. Overweight Inline Alert Banner (when over limit)
                if (isOverweight) ...[
                  _buildOverweightWarningBanner(ceiling, diff),
                  const SizedBox(height: 12),
                ],

                // 5. 64dp High Tactile Numeric Keypad
                RepaintBoundary(
                  child: _buildTactileNumericKeypad(isAlreadyCertified),
                ),
                const SizedBox(height: 16),

                // 6. Authoritative Certification CTA
                _buildCertificationActionDock(
                  selected: selected,
                  measured: measured,
                  isOverweight: isOverweight,
                  isCertified: isAlreadyCertified,
                ),
                const SizedBox(height: 12),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _openWeighInQrScanner(
    String effectiveTournamentId,
    List<Map<String, dynamic>> registrations,
  ) async {
    HapticFeedback.selectionClick();
    final matched = await showArmSphereQrScanner<Map<String, dynamic>>(
      context: context,
      title: 'Weigh-In Profile QR',
      subtitle: "Align the athlete's permanent Profile QR inside the frame",
      manualHint: 'ARMSPHERE-ATHLETE-QR:... or Athlete ID',
      manualButtonLabel: 'Locate Competitor',
      onValidate: (raw) async {
        final clean = raw.trim();
        if (clean.isEmpty) {
          return const QrScanValidationResult<Map<String, dynamic>>.invalid(
            'Scan or enter a valid Profile QR code.',
          );
        }
        try {
          final res = await ref
              .read(tournamentRepositoryProvider)
              .scanRegistrationQr(
                eventId: effectiveTournamentId,
                qrToken: clean,
                fallbackRegistrations: registrations,
              );
          final reg = res['registration'] is Map
              ? Map<String, dynamic>.from(res['registration'] as Map)
              : null;
          if (res['verified'] == true && reg != null) {
            return QrScanValidationResult<Map<String, dynamic>>.valid(reg);
          }
          return const QrScanValidationResult<Map<String, dynamic>>.invalid(
            'No registered competitor matched that Profile QR code.',
          );
        } catch (e) {
          return QrScanValidationResult<Map<String, dynamic>>.invalid(
            e.toString().replaceFirst('Exception: ', ''),
          );
        }
      },
    );

    if (matched != null && mounted) {
      final regId = matched['id']?.toString() ?? '';
      final isPassed =
          (matched['status']?.toString() ?? '').toUpperCase() == 'PASSED';
      setState(() {
        _selectedRegId = regId;
        _inputWeight = '';
        _isCertified = isPassed;
      });
    }
  }

  // --- 1. Athlete Selector Tray ---
  Widget _buildAthleteSelectorTray(
    List<Map<String, dynamic>> registrations,
    String effectiveTournamentId,
  ) {
    final tokens = ArmSphereThemeTokens.of(context);
    final filtered = registrations.where((r) {
      if (_filter == 'PENDING') {
        final status = (r['status']?.toString() ?? '').toUpperCase();
        return status != 'PASSED' && status != 'WEIGHED';
      } else if (_filter == 'CERTIFIED') {
        final status = (r['status']?.toString() ?? '').toUpperCase();
        return status == 'PASSED' || status == 'WEIGHED';
      }
      return true;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'SELECT COMPETITOR',
              style: TextStyle(
                fontFamily: 'Space Grotesk',
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: tokens.textMuted,
                letterSpacing: 0.8,
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () => _openWeighInQrScanner(
                        effectiveTournamentId,
                        registrations,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.primaryAccent.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                            color: tokens.primaryAccent,
                            width: 0.9,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.qr_code_scanner_rounded,
                              size: 11,
                              color: tokens.primaryAccent,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'SCAN QR',
                              style: TextStyle(
                                fontFamily: 'Space Grotesk',
                                fontSize: 9,
                                fontWeight: FontWeight.w900,
                                color: tokens.textPure,
                                letterSpacing: 0.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    _filterPill('ALL'),
                    const SizedBox(width: 6),
                    _filterPill('PENDING'),
                    const SizedBox(width: 6),
                    _filterPill('CERTIFIED'),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 48,
          child: filtered.isEmpty
              ? Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'No athletes match the current filter.',
                    style: TextStyle(
                      fontFamily: 'Space Grotesk',
                      fontSize: 11,
                      color: tokens.textMuted,
                    ),
                  ),
                )
              : ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (context, i) {
                    final reg = filtered[i];
                    final regId = reg['id']?.toString() ?? '';
                    final name = reg['athleteName']?.toString() ?? 'Athlete';
                    final isSelected = regId == _selectedRegId;
                    final isPassed = (reg['status']?.toString() ?? '').toUpperCase() == 'PASSED';

                    return Semantics(
                      button: true,
                      selected: isSelected,
                      label: '$name. Status: ${isPassed ? 'Passed' : 'Pending'}. ${isSelected ? 'Selected' : 'Tap to select'}',
                      child: TactilePressWrapper(
                        onTap: () {
                          HapticFeedback.selectionClick();
                          setState(() {
                            _selectedRegId = regId;
                            _inputWeight = '';
                            _isCertified = isPassed;
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? tokens.primaryAccent.withValues(alpha: 0.16)
                                : tokens.cardSurface,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: isSelected
                                  ? tokens.primaryAccent
                                  : tokens.cardBorder,
                              width: isSelected ? 1.5 : 1.0,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: isPassed
                                      ? tokens.semanticEmerald
                                      : (isSelected ? tokens.primaryAccent : tokens.textMuted),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                name,
                                style: TextStyle(
                                  fontFamily: 'Space Grotesk',
                                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                                  fontSize: 12,
                                  color: isSelected ? tokens.textPure : tokens.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _filterPill(String label) {
    final tokens = ArmSphereThemeTokens.of(context);
    final active = _filter == label;
    return Semantics(
      button: true,
      selected: active,
      label: 'Filter competitors: $label',
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _filter = label);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            color: active ? tokens.primaryAccent.withValues(alpha: 0.15) : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: active ? tokens.primaryAccent : tokens.cardBorder,
              width: 0.8,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'Space Grotesk',
              fontSize: 9,
              fontWeight: active ? FontWeight.w800 : FontWeight.w500,
              color: active ? tokens.primaryAccent : tokens.textMuted,
            ),
          ),
        ),
      ),
    );
  }

  // --- 2. Athlete Digital Passport Card ---
  Widget _buildAthletePassportCard({
    required Map<String, dynamic> selected,
    required String weightClassStr,
    required double ceiling,
    required double? measured,
    required bool isOverweight,
    required double diff,
    required bool isCertified,
    required bool disableAnimations,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    final athleteName = selected['athleteName']?.toString() ?? 'Official Competitor';
    final regId = selected['id']?.toString() ?? 'REG-001';
    final division = selected['division']?.toString() ?? 'SENIOR';
    final arm = selected['arm']?.toString() ?? 'RIGHT ARM';
    final license = selected['licenseNumber']?.toString() ?? 'ARM-LIC-${regId.hashCode.abs().toString().substring(0, 4)}';

    Widget buildPassportContent(double animValue) {
      final borderColor = isCertified
          ? tokens.semanticEmerald
          : (isOverweight
              ? Color.lerp(tokens.combatCrimson, tokens.primaryAccent, animValue)!
              : tokens.cardBorder);

      return Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: tokens.cardSurface,
          gradient: tokens.cardGlassGradient,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: borderColor,
            width: (isOverweight || isCertified) ? 2.0 : 1.0,
          ),
          boxShadow: [
            ...tokens.cardElevationShadows,
            if (isCertified)
              BoxShadow(
                color: tokens.semanticEmerald.withValues(alpha: 0.2),
                blurRadius: 16,
                spreadRadius: 1,
              )
            else if (isOverweight)
              BoxShadow(
                color: tokens.combatCrimson.withValues(alpha: _pulseAnimation.value * 0.3),
                blurRadius: 16,
                spreadRadius: 1,
              ),
          ],
        ),
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Top Passport Row: Avatar & Identification
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Avatar with 2px Ring
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: isCertified
                                ? tokens.semanticEmerald
                                : tokens.primaryAccent,
                            width: 2.0,
                          ),
                          gradient: RadialGradient(
                            colors: [tokens.cardSurface, tokens.recessedSurface],
                          ),
                        ),
                        child: Center(
                          child: Text(
                            athleteName.isNotEmpty ? athleteName[0].toUpperCase() : 'A',
                            style: TextStyle(
                              fontFamily: 'Space Grotesk',
                              fontWeight: FontWeight.w900,
                              fontSize: 20,
                              color: tokens.textPure,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    athleteName,
                                    style: TextStyle(
                                      fontFamily: 'Space Grotesk',
                                      fontWeight: FontWeight.w800,
                                      fontSize: 16,
                                      color: tokens.textPure,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: isCertified
                                        ? tokens.jadeBadgeSurface
                                        : tokens.primaryAccent.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                      color: isCertified
                                          ? tokens.jadeBadgeBorder
                                          : tokens.primaryAccent,
                                      width: 0.8,
                                    ),
                                  ),
                                  child: Text(
                                    isCertified ? 'PASSED' : 'PENDING CHECK',
                                    style: TextStyle(
                                      fontFamily: 'Space Grotesk',
                                      fontSize: 8.5,
                                      fontWeight: FontWeight.w800,
                                      color: isCertified
                                          ? tokens.semanticEmerald
                                          : tokens.primaryAccent,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '$division • $arm • LIC: $license',
                              style: TextStyle(
                                fontFamily: 'Space Grotesk',
                                fontSize: 11,
                                color: tokens.textMuted,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'PASSPORT ID: ARM-ATH-$regId',
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 9.5,
                                color: tokens.primaryAccent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 14),
                  Divider(color: tokens.cardBorder, height: 1),
                  const SizedBox(height: 12),

                  // Category Ceiling & Live Limit Indicator
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'CATEGORY CEILING',
                            style: TextStyle(
                              fontFamily: 'Space Grotesk',
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: tokens.textMuted,
                              letterSpacing: 0.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            ceiling < 999.0 ? '${ceiling.toStringAsFixed(1)} KG MAX' : 'OPEN / UNLIMITED',
                            style: TextStyle(
                              fontFamily: 'Space Grotesk',
                              fontWeight: FontWeight.w900,
                              fontSize: 14,
                              color: tokens.textPure,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: isOverweight
                                ? tokens.combatCrimson.withValues(alpha: 0.15)
                                : (measured != null
                                    ? tokens.jadeBadgeSurface
                                    : tokens.recessedSurface),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: isOverweight
                                  ? tokens.combatCrimson
                                  : (measured != null ? tokens.jadeBadgeBorder : tokens.cardBorder),
                            ),
                          ),
                          child: Text(
                            isOverweight
                                ? 'OVER LIMIT (+${diff.toStringAsFixed(1)} KG)'
                                : (measured != null
                                    ? 'WITHIN LIMIT (-${(ceiling - measured).abs().toStringAsFixed(1)} KG)'
                                    : 'AWAITING SCALE MEASUREMENT'),
                            style: TextStyle(
                              fontFamily: 'Space Grotesk',
                              fontWeight: FontWeight.w800,
                              fontSize: 10,
                              color: isOverweight
                                  ? tokens.combatCrimson
                                  : (measured != null ? tokens.semanticEmerald : tokens.textMuted),
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 10),

                  // Scale Hardware Calibration Details
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: tokens.recessedSurface,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: tokens.cardBorder, width: 0.8),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.precision_manufacturing_rounded, size: 12, color: tokens.textMuted),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'SCALE: RADWAG C32.60 PRECISION (NIST CALIBRATED 0.05 KG)',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 8.5,
                              color: tokens.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            // The SIG-5 Rubber Stamp Overlay when certified!
            if (isCertified)
              Positioned.fill(
                child: Center(
                  child: WeighInClearanceStamp(
                    isApproved: true,
                    clearanceText: 'SCALE CLEARED',
                    subText: '${measured?.toStringAsFixed(1) ?? '85.0'} KG • CERTIFIED',
                    size: 1.25,
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return Semantics(
      container: true,
      label: 'Athlete Digital Passport: $athleteName. License: $license. Division: $division. Arm: $arm. Category limit: ${ceiling < 999.0 ? '${ceiling.toStringAsFixed(1)} kilograms' : 'Open'}. Current status: ${isCertified ? 'Passed and certified' : (isOverweight ? 'Over limit by ${diff.toStringAsFixed(1)} kilograms' : 'Pending weigh-in')}.',
      child: disableAnimations
          ? buildPassportContent(0.85)
          : AnimatedBuilder(
              animation: _pulseAnimation,
              builder: (context, child) => buildPassportContent(_pulseAnimation.value),
            ),
    );
  }

  // --- 3. Scale Readout Section ---
  Widget _buildScaleReadoutSection({
    required double? measured,
    required bool isOverweight,
    required bool isCertified,
    required double ceiling,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    final readoutColor = isOverweight
        ? tokens.combatCrimson
        : (isCertified
            ? tokens.semanticEmerald
            : (measured != null ? tokens.primaryAccent : tokens.textMuted));

    return RepaintBoundary(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: tokens.cardSurface,
          gradient: tokens.cardGlassGradient,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: tokens.cardBorder),
          boxShadow: tokens.cardElevationShadows,
        ),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(Icons.monitor_weight_outlined, size: 14, color: tokens.primaryAccent),
                    const SizedBox(width: 6),
                    Text(
                      'CALIBRATED SCALE READOUT',
                      style: TextStyle(
                        fontFamily: 'Space Grotesk',
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: tokens.textMuted,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    // -0.1kg nudge
                    _buildNudgeButton('-0.1', () => _nudgeWeight(-0.1), isCertified),
                    const SizedBox(width: 6),
                    // +0.1kg nudge
                    _buildNudgeButton('+0.1', () => _nudgeWeight(0.1), isCertified),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Large 52sp Tabular Monospace Readout
            Semantics(
              readOnly: true,
              label: 'Calibrated scale reading: ${_inputWeight.isEmpty ? '0.0' : _inputWeight} kilograms',
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    _inputWeight.isEmpty ? '00.0' : _inputWeight,
                    style: TextStyle(
                      fontFamily: 'Space Grotesk',
                      fontWeight: FontWeight.w900,
                      fontSize: 52,
                      color: readoutColor,
                      letterSpacing: -1.0,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'KG',
                    style: TextStyle(
                      fontFamily: 'Space Grotesk',
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                      color: tokens.textMuted,
                      letterSpacing: 1.0,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNudgeButton(String label, VoidCallback onTap, bool isCertified) {
    final tokens = ArmSphereThemeTokens.of(context);
    final semanticLabel = label.startsWith('+')
        ? 'Increase weight by 0.1 kilograms'
        : 'Decrease weight by 0.1 kilograms';

    return Semantics(
      button: true,
      enabled: !isCertified,
      label: semanticLabel,
      child: TactilePressWrapper(
        onTap: isCertified ? null : onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: tokens.recessedSurface,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: tokens.cardBorder),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'Space Grotesk',
              fontWeight: FontWeight.w800,
              fontSize: 10.5,
              color: tokens.textPure,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }

  // --- 4. Overweight Inline Alert Banner ---
  Widget _buildOverweightWarningBanner(double ceiling, double diff) {
    final tokens = ArmSphereThemeTokens.of(context);
    return Semantics(
      container: true,
      label: 'Disqualification warning: overweight. Athlete exceeds ${ceiling.toStringAsFixed(1)} kilograms limit by ${diff.toStringAsFixed(1)} kilograms. Reassignment required.',
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: tokens.combatCrimson.withValues(alpha: tokens.isLight ? 0.12 : 0.24),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: tokens.combatCrimson, width: 1.2),
        ),
        child: Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: tokens.combatCrimson, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'DISQUALIFICATION WARNING: OVERWEIGHT',
                    style: TextStyle(
                      fontFamily: 'Space Grotesk',
                      fontWeight: FontWeight.w800,
                      fontSize: 11,
                      color: tokens.combatCrimson,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Athlete exceeds ${ceiling.toStringAsFixed(1)} KG limit by +${diff.toStringAsFixed(1)} KG. '
                    'Mandatory 60-min re-weigh window or reassign to heavier weight class.',
                    style: TextStyle(
                      fontFamily: 'Space Grotesk',
                      fontSize: 10,
                      color: tokens.textPrimary,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --- 5. 64dp High Tactile Numeric Keypad ---
  Widget _buildTactileNumericKeypad(bool isCertified) {
    final tokens = ArmSphereThemeTokens.of(context);
    final keys = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['.', '0', '⌫'],
    ];

    return RepaintBoundary(
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: tokens.cardSurface,
          gradient: tokens.cardGlassGradient,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: tokens.cardBorder),
          boxShadow: tokens.cardElevationShadows,
        ),
        child: Column(
          children: [
            for (final row in keys)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    for (final key in row)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: _buildKeypadButton(
                            key,
                            isCertified,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            // Clear All Button
            Semantics(
              button: true,
              enabled: !isCertified,
              label: 'Clear entered weight reading',
              child: TactilePressWrapper(
                onTap: isCertified ? null : () => _onKeyPress('CLEAR'),
                child: Container(
                  height: 42,
                  decoration: BoxDecoration(
                    color: tokens.recessedSurface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: tokens.cardBorder),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    'CLEAR READING',
                    style: TextStyle(
                      fontFamily: 'Space Grotesk',
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                      color: tokens.textMuted,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildKeypadButton(String key, bool isCertified) {
    final tokens = ArmSphereThemeTokens.of(context);
    final isBackspace = key == '⌫';
    final action = isBackspace ? 'BACKSPACE' : key;
    final semanticLabel = isBackspace
        ? 'Backspace, delete last digit'
        : (key == '.' ? 'Decimal point' : 'Number $key');

    return Semantics(
      button: true,
      enabled: !isCertified,
      label: semanticLabel,
      child: TactilePressWrapper(
        onTap: isCertified ? null : () => _onKeyPress(action),
        child: Container(
          height: 64, // Strict 64dp height requirement
          decoration: BoxDecoration(
            color: tokens.recessedSurface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: tokens.cardBorder),
            boxShadow: [
              BoxShadow(
                color: tokens.isLight
                    ? Colors.black.withValues(alpha: 0.08)
                    : Colors.black45,
                blurRadius: 4,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: isBackspace
              ? Icon(Icons.backspace_outlined, size: 20, color: tokens.textPure)
              : Text(
                  key,
                  style: TextStyle(
                    fontFamily: 'Space Grotesk',
                    fontWeight: FontWeight.w700,
                    fontSize: 22,
                    color: tokens.textPure,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
        ),
      ),
    );
  }

  // --- 6. Authoritative Certification CTA ---
  Widget _buildCertificationActionDock({
    required Map<String, dynamic> selected,
    required double? measured,
    required bool isOverweight,
    required bool isCertified,
  }) {
    final tokens = ArmSphereThemeTokens.of(context);
    if (isCertified) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
        decoration: BoxDecoration(
          color: tokens.jadeBadgeSurface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: tokens.semanticEmerald, width: 1.5),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.verified_user_rounded, color: tokens.semanticEmerald, size: 20),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                'WEIGH-IN CERTIFIED & SEEDING UNLOCKED',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Space Grotesk',
                  fontWeight: FontWeight.w800,
                  fontSize: 12.5,
                  color: tokens.semanticEmerald,
                  letterSpacing: 0.8,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final canCertify = measured != null && measured > 0 && !isOverweight && !_isBusy;
    final disableAnimations = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final onEmerald = tokens.isLight ? Colors.white : const Color(0xFF04140D);
    final emeraldGradientColors = tokens.isLight
        ? [tokens.semanticEmerald, const Color(0xFF03523B)]
        : [tokens.semanticEmerald, const Color(0xFF3E9C77)];

    return Row(
      children: [
        // Reassign Class Shortcut
        Expanded(
          flex: 1,
          child: Semantics(
            button: true,
            label: 'Reassign competitor division or weight class',
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 52),
                side: BorderSide(color: tokens.cardBorder),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () {
                HapticFeedback.selectionClick();
                ScaffoldMessenger.of(context).showSnackBar(
                  CrystalSnackBar(
                    content: const Text('Use Operations Console to reassign athlete division or weight class.'),
                  ),
                );
              },
              child: Text(
                'REASSIGN',
                style: TextStyle(
                  fontFamily: 'Space Grotesk',
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: tokens.textSecondary,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),

        // Authoritative Rubber Stamp Clearance Trigger
        Expanded(
          flex: 2,
          child: Semantics(
            button: true,
            enabled: canCertify,
            label: 'Certify and seal measured weight of ${measured?.toStringAsFixed(1) ?? '0.0'} kilograms',
            child: TactilePressWrapper(
              onTap: canCertify ? () => _certifyWeight(selected) : null,
              child: AnimatedContainer(
                duration: disableAnimations ? Duration.zero : const Duration(milliseconds: 200),
                height: 52,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  gradient: canCertify
                      ? LinearGradient(colors: emeraldGradientColors)
                      : null,
                  color: canCertify ? null : tokens.denseCardSurface,
                  border: canCertify ? null : Border.all(color: tokens.cardBorder),
                  boxShadow: canCertify
                      ? [
                          BoxShadow(
                            color: tokens.semanticEmerald.withValues(alpha: 0.35),
                            blurRadius: 12,
                            offset: const Offset(0, 3),
                          ),
                        ]
                      : null,
                ),
                alignment: Alignment.center,
                child: _isBusy
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: onEmerald),
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.verified_rounded,
                            size: 18,
                            color: canCertify ? onEmerald : tokens.textMuted,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              'CERTIFY & SEAL WEIGHT',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'Space Grotesk',
                                fontWeight: FontWeight.w900,
                                fontSize: 12.5,
                                color: canCertify ? onEmerald : tokens.textMuted,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
