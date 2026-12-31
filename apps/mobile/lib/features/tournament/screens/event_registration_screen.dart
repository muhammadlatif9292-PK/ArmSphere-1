import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/api/offline_sync.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/providers/athlete_provider.dart';
import '../../../core/providers/dependency_providers.dart';
import '../../../core/providers/state_providers.dart';
import '../../../core/providers/tournament_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/display_formatters.dart';
import '../../../core/utils/reduced_motion.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/event_status_badge.dart';
import '../../../core/widgets/forged_surface_card.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/mythic_typography.dart';
import '../../../core/widgets/status_chip.dart';
import '../../../core/widgets/sticky_bottom_action_bar.dart';
import '../../../features/auth/providers/auth_provider.dart';
import '../../verification/models/verification_models.dart';
import '../../verification/providers/verification_provider.dart';
import '../../verification/widgets/verification_status_widgets.dart';
import '../services/tournament_offline_store.dart';
import '../widgets/pkr_payment_widgets.dart';
import 'tournament_screens.dart';

class EventRegistrationScreen extends ConsumerStatefulWidget {
  final String tournamentId;
  final Map<String, dynamic>? initialEvent;

  const EventRegistrationScreen({
    super.key,
    required this.tournamentId,
    this.initialEvent,
  });

  @override
  ConsumerState<EventRegistrationScreen> createState() =>
      _EventRegistrationScreenState();
}

class _EventRegistrationScreenState
    extends ConsumerState<EventRegistrationScreen> {
  final _formKey = GlobalKey<FormState>();
  String _selectedDivisionId = '';
  String _selectedDivision = 'SENIOR';
  String _selectedWeightClass = '';
  String _armChoice = 'RIGHT';
  int _guestCount = 0;
  bool _isLoading = false;
  bool _isSubmittingPayment = false;
  bool _didHydrateSelection = false;
  String? _activePaidRegistrationId;

  String _currentAthleteId() {
    final profile = ref.read(athleteProfileProvider).valueOrNull;
    final profileId = profile?['id']?.toString();
    if (profileId != null && profileId.isNotEmpty) {
      return profileId;
    }
    final auth = ref.read(authProvider);
    final user =
        auth.userProfile?['user'] as Map<String, dynamic>? ??
        auth.userProfile ??
        {};
    return (user['athleteProfileId'] ??
            user['id'] ??
            user['userId'] ??
            'ath-pk-local')
        .toString();
  }

  String _currentAthleteName() {
    final profile = ref.read(athleteProfileProvider).valueOrNull;
    final name =
        profile?['displayName'] ?? profile?['fullName'] ?? profile?['name'];
    if (name != null && name.toString().trim().isNotEmpty) {
      return name.toString().trim();
    }
    final auth = ref.read(authProvider);
    final user =
        auth.userProfile?['user'] as Map<String, dynamic>? ??
        auth.userProfile ??
        {};
    return (user['displayName'] ??
            user['fullName'] ??
            user['name'] ??
            'ArmSphere Athlete')
        .toString();
  }

  String _normalizeArmCode(String rawArm) {
    final upper = rawArm.trim().toUpperCase();
    if (upper.startsWith('L')) return 'LEFT';
    if (upper == 'BOTH') return 'BOTH';
    return 'RIGHT';
  }

  void _ensureSelectionHydrated({
    required List<Map<String, dynamic>> realDivisions,
    required Map<String, dynamic>? existingRegistration,
  }) {
    if (realDivisions.isEmpty) return;

    if (!_didHydrateSelection) {
      if (existingRegistration != null) {
        final regDivId = (existingRegistration['divisionId'] ?? '')
            .toString()
            .trim();
        final regWeight =
            (existingRegistration['registeredWeightLabel'] ??
                    existingRegistration['weightCategory'] ??
                    existingRegistration['weightClass'] ??
                    existingRegistration['divisionName'] ??
                    '')
                .toString()
                .trim();
        final regArm = _normalizeArmCode(
          (existingRegistration['registeredArm'] ??
                  existingRegistration['arm'] ??
                  'RIGHT')
              .toString(),
        );
        final regGuests =
            (existingRegistration['guestCount'] as num?)?.toInt() ?? 0;

        Map<String, dynamic>? matched;
        if (regDivId.isNotEmpty) {
          for (final d in realDivisions) {
            if ((d['divisionId'] ?? '').toString() == regDivId) {
              matched = d;
              break;
            }
          }
        }
        if (matched == null && regWeight.isNotEmpty) {
          for (final d in realDivisions) {
            final dWeight = (d['weightClass'] ?? '').toString().trim();
            final dArm = _normalizeArmCode(
              (d['armCode'] ?? d['arm'] ?? 'RIGHT').toString(),
            );
            if (dWeight.toLowerCase() == regWeight.toLowerCase() &&
                dArm == regArm) {
              matched = d;
              break;
            }
          }
        }
        if (matched == null && regWeight.isNotEmpty) {
          for (final d in realDivisions) {
            final dWeight = (d['weightClass'] ?? '').toString().trim();
            if (dWeight.toLowerCase() == regWeight.toLowerCase()) {
              matched = d;
              break;
            }
          }
        }

        final chosen = matched ?? realDivisions.first;
        _selectedDivisionId = (chosen['divisionId'] ?? '').toString();
        _selectedDivision = (chosen['division'] ?? 'SENIOR').toString();
        _selectedWeightClass = (chosen['weightClass'] ?? '').toString();
        _armChoice = _normalizeArmCode(
          (chosen['armCode'] ?? chosen['arm'] ?? 'RIGHT').toString(),
        );
        _guestCount = regGuests;
        _didHydrateSelection = true;
        return;
      }

      final first = realDivisions.first;
      _selectedDivisionId = (first['divisionId'] ?? '').toString();
      _selectedDivision = (first['division'] ?? 'SENIOR').toString();
      _selectedWeightClass = (first['weightClass'] ?? '').toString();
      _armChoice = _normalizeArmCode(
        (first['armCode'] ?? first['arm'] ?? 'RIGHT').toString(),
      );
      _didHydrateSelection = true;
      return;
    }

    final exists = realDivisions.any(
      (d) => (d['divisionId'] ?? '').toString() == _selectedDivisionId,
    );
    if (!exists) {
      final first = realDivisions.first;
      _selectedDivisionId = (first['divisionId'] ?? '').toString();
      _selectedDivision = (first['division'] ?? 'SENIOR').toString();
      _selectedWeightClass = (first['weightClass'] ?? '').toString();
      _armChoice = _normalizeArmCode(
        (first['armCode'] ?? first['arm'] ?? 'RIGHT').toString(),
      );
    }
  }

  void _selectDivisionItem(Map<String, dynamic> division) {
    HapticFeedback.selectionClick();
    setState(() {
      _selectedDivisionId = (division['divisionId'] ?? '').toString();
      _selectedDivision = (division['division'] ?? 'SENIOR').toString();
      _selectedWeightClass = (division['weightClass'] ?? '').toString();
      _armChoice = _normalizeArmCode(
        (division['armCode'] ?? division['arm'] ?? 'RIGHT').toString(),
      );
      _didHydrateSelection = true;
    });
  }

  String _formatEntryFeeLabel(Map<String, dynamic>? event) {
    if (event == null) return 'Free Entry';
    final feePkr =
        (event['entryFeePkr'] as num?)?.toInt() ??
        ((event['step1Config'] is Map)
            ? ((event['step1Config'] as Map)['entryFeePkr'] as num?)?.toInt()
            : null);
    if (feePkr != null) {
      return feePkr <= 0 ? 'Free Entry (0 PKR)' : 'PKR $feePkr';
    }
    final feeCents = (event['registrationFeeCents'] as num?)?.toInt() ?? 0;
    if (feeCents <= 0) return 'Free Entry';
    return formatEventFee(feeCents);
  }

  String _formatMatchFormatLabel(Map<String, dynamic>? event) {
    final step1 = (event?['step1Config'] is Map)
        ? Map<String, dynamic>.from(event!['step1Config'] as Map)
        : const <String, dynamic>{};
    final rawSub =
        (event?['eliminationSubFormat'] ??
                step1['eliminationSubFormat'] ??
                event?['formatCategory'] ??
                step1['formatCategory'] ??
                'DOUBLE_ELIMINATION')
            .toString()
            .trim()
            .toUpperCase();
    return rawSub.replaceAll('_', ' ');
  }

  int _resolveMaxGuests(Map<String, dynamic>? event) {
    if (event == null) return 2;
    final step1 = (event['step1Config'] is Map)
        ? Map<String, dynamic>.from(event['step1Config'] as Map)
        : const <String, dynamic>{};
    final gate = (event['spectatorGateConfig'] is Map)
        ? Map<String, dynamic>.from(event['spectatorGateConfig'] as Map)
        : (step1['spectatorGateConfig'] is Map)
        ? Map<String, dynamic>.from(step1['spectatorGateConfig'] as Map)
        : const <String, dynamic>{};
    final raw = (gate['allowedGuestsPerAthlete'] ??
            event['maxGuestsPerAthlete'] ??
            event['athleteGuestPassAllowance'] ??
            event['guestsPerCompetingAthlete'] ??
            event['athleteGuestAllowance'] ??
            step1['maxGuestsPerAthlete'] ??
            step1['athleteGuestPassAllowance'])
        as num?;
    return (raw?.toInt() ?? 2).clamp(0, 3);
  }

  Future<void> _submit({
    required bool isUpdating,
    required int entryFeePkr,
  }) async {
    if (_formKey.currentState != null && !_formKey.currentState!.validate()) {
      return;
    }
    if (_selectedWeightClass.trim().isEmpty) return;

    // Pre-submit verification check (WO-02 ALWAYS FIRST): do not queue or
    // falsely confirm applications for athletes who have not completed Tier 1 + Tier 2.
    final allowed = await ensureOfficialEventVerified(
      context: context,
      ref: ref,
      returnRoute: '/tournament/${widget.tournamentId}/register',
    );
    if (!allowed || !mounted) return;
    final verificationStatus =
        ref.read(verificationStatusProvider).valueOrNull ??
            VerificationStatusSummary.unverified();

    final athleteId = _currentAthleteId();
    final athleteName = _currentAthleteName();

    setState(() => _isLoading = true);
    HapticFeedback.heavyImpact();

    final hive = ref.read(hiveStorageProvider);
    OfflineSyncManager? syncManager;
    try {
      syncManager = ref.read(offlineSyncManagerProvider);
    } catch (_) {}

    final authProfile = ref.read(authProvider).userProfile;
    final nestedUser = authProfile?['user'];
    final effectiveUserId = (authProfile?['id'] ??
            authProfile?['userId'] ??
            (nestedUser is Map ? nestedUser['id'] : null) ??
            athleteId)
        .toString();
    final canonicalProfileQr = TournamentOfflineStore.buildSettingsIdentityQr(
      authProfile ?? <String, dynamic>{'id': effectiveUserId},
    );

    final athleteProf = ref.read(athleteProfileProvider).valueOrNull;
    final rawClub = (athleteProf?['clubName'] ??
            authProfile?['clubName'] ??
            authProfile?['club'] ??
            '')
        .toString()
        .trim();
    final int? armAwareElo = _armChoice == 'LEFT'
        ? ((athleteProf?['leftArmElo'] as num?)?.toInt() ??
            (authProfile?['leftArmElo'] as num?)?.toInt() ??
            (athleteProf?['eloRating'] as num?)?.toInt() ??
            (authProfile?['eloRating'] as num?)?.toInt() ??
            (authProfile?['elo'] as num?)?.toInt())
        : ((athleteProf?['rightArmElo'] as num?)?.toInt() ??
            (authProfile?['rightArmElo'] as num?)?.toInt() ??
            (athleteProf?['eloRating'] as num?)?.toInt() ??
            (authProfile?['eloRating'] as num?)?.toInt() ??
            (authProfile?['elo'] as num?)?.toInt());
    final double? realPrKg = (athleteProf?['prKg'] as num?)?.toDouble() ??
        (authProfile?['prKg'] as num?)?.toDouble();

    final currentEvent = ref.read(eventDetailProvider(widget.tournamentId)).valueOrNull;
    final maxAllowedGuests = _resolveMaxGuests(currentEvent);
    final effectiveGuests = _guestCount.clamp(0, maxAllowedGuests);

    bool backendSucceeded = false;
    Map<String, dynamic>? backendResponse;
    try {
      backendResponse = await ref.read(tournamentProvider.notifier).registerAthlete(
            eventId: widget.tournamentId,
            athleteId: athleteId,
            division: _selectedDivision,
            divisionId: _selectedDivisionId,
            weightClass: _selectedWeightClass,
            arm: _armChoice,
            guestCount: effectiveGuests,
            paymentMethod: entryFeePkr > 0 ? 'PKR_MANUAL' : null,
          );
      backendSucceeded = true;
    } on DioException catch (e) {
      final statusCode = e.response?.statusCode;
      if (statusCode != null && statusCode >= 400 && statusCode < 500) {
        if (mounted) setState(() => _isLoading = false);
        final apiErr = VerificationApiException.fromDio(e);
        if (!mounted) return;
        if (statusCode == 403 &&
            (apiErr.code == 'PHONE_VERIFICATION_REQUIRED' ||
                apiErr.code == 'IDENTITY_VERIFICATION_REQUIRED' ||
                apiErr.code == 'IDENTITY_PENDING_REVIEW' ||
                apiErr.code == 'IDENTITY_REJECTED' ||
                apiErr.code == 'IDENTITY_NEEDS_RESUBMISSION')) {
          ref.invalidate(verificationStatusProvider);
          await showOfficialEventVerificationGateDialog(
            context: context,
            ref: ref,
            status: verificationStatus,
            returnRoute: '/tournament/${widget.tournamentId}/register',
            customMessage: apiErr.message,
          );
          return;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text(apiErr.message),
            backgroundColor: AppTheme.crimson,
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
      // Genuine connectivity/5xx error: allow offline queue below
    } catch (_) {
      // Allow offline queue below for transient network errors
    }

    final localEntry =
        await TournamentOfflineStore.submitAthleteApplicationOfflineSafe(
          hive: hive,
          syncManager: backendSucceeded ? null : syncManager,
          tournamentId: widget.tournamentId,
          athleteId: athleteId,
          userId: effectiveUserId,
          profileQrCode: canonicalProfileQr,
          athleteName: athleteName,
          clubName: rawClub.isNotEmpty ? rawClub : null,
          weightClass: _selectedWeightClass,
          weightCategory: _selectedWeightClass,
          arm: _armChoice,
          division: _selectedDivision,
          divisionId: _selectedDivisionId,
          guestCount: effectiveGuests,
          elo: armAwareElo,
          prKg: realPrKg,
          queueOfflineSync: !backendSucceeded,
        );

    final createdRegId =
        (backendResponse?['id'] ?? backendResponse?['registrationId'])
            ?.toString()
            .trim();
    final backendStatus =
        (backendResponse?['status'] ?? '').toString().trim().toUpperCase();
    final requiresManualPaymentStep = entryFeePkr > 0 &&
        (backendResponse?['paymentRequired'] == true ||
            backendStatus == 'PENDING_PAYMENT');

    if (mounted) {
      setState(() {
        _isLoading = false;
        if (createdRegId != null && createdRegId.isNotEmpty) {
          _activePaidRegistrationId = createdRegId;
        }
      });
    }

    ref.invalidate(eventDetailProvider(widget.tournamentId));
    ref.invalidate(myRegistrationsProvider);
    ref.invalidate(eventRegistrationsProvider(widget.tournamentId));
    ref.invalidate(athletePaymentOptionsProvider(widget.tournamentId));
    ref.invalidate(tournamentProvider);

    if (!mounted) return;
    final armDisplay = ArmSphereFormatters.formatArmLabel(_armChoice);

    if (requiresManualPaymentStep && !isUpdating) {
      showCrystalSnackBar(
        context,
        message:
            'Division saved • Complete PKR payment below (${formatPkrAmount(entryFeePkr)})',
        type: CrystalToastType.info,
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      CrystalSnackBar(
        content: Text(
          isUpdating
              ? 'Division updated • $_selectedWeightClass ($armDisplay)'
              : 'Registered • $_selectedWeightClass ($armDisplay)',
        ),
        backgroundColor: AppTheme.emerald,
        behavior: SnackBarBehavior.floating,
      ),
    );
    if (context.canPop()) {
      context.pop(localEntry);
    }
  }

  Future<void> _submitManualPkrPayment({
    required String registrationId,
    required PkrPaymentSubmitPayload payload,
  }) async {
    setState(() => _isSubmittingPayment = true);
    try {
      final repo = ref.read(tournamentRepositoryProvider);
      await repo.submitManualPkrPayment(
        eventId: widget.tournamentId,
        registrationId: registrationId,
        paymentMethod: payload.paymentMethod,
        transactionReference: payload.transactionReference,
        receiptImageBase64: payload.receiptImageBase64,
        receiptMimeType: payload.receiptMimeType,
        receiptFileName: payload.receiptFileName,
      );
      ref.invalidate(athletePaymentOptionsProvider(widget.tournamentId));
      ref.invalidate(myRegistrationsProvider);
      ref.invalidate(eventRegistrationsProvider(widget.tournamentId));
      ref.invalidate(eventDetailProvider(widget.tournamentId));
      ref.invalidate(tournamentProvider);
      if (!mounted) return;
      showCrystalSnackBar(
        context,
        message: payload.paymentMethod == 'CASH_AT_VENUE'
            ? 'Cash at Venue selected — pay at check-in desk to finalize entry.'
            : 'Payment proof submitted for organizer verification.',
        type: CrystalToastType.success,
      );
    } on DioException catch (e) {
      final msg = e.response?.data is Map
          ? ((e.response!.data as Map)['error'] ??
                  (e.response!.data as Map)['message'] ??
                  e.message)
              .toString()
          : (e.message ?? 'Could not submit payment proof.');
      if (mounted) {
        showCrystalSnackBar(
          context,
          message: msg,
          type: CrystalToastType.error,
        );
      }
    } catch (e) {
      if (mounted) {
        showCrystalSnackBar(
          context,
          message: e.toString().replaceFirst('Exception: ', ''),
          type: CrystalToastType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmittingPayment = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final hive = ref.watch(hiveStorageProvider);
    final eventAsync = ref.watch(eventDetailProvider(widget.tournamentId));
    final tournamentState = ref.watch(tournamentProvider);
    final myRegistrationsAsync = ref.watch(myRegistrationsProvider);

    // Warm athlete profile provider so canonical profile ID is ready on submit
    ref.watch(athleteProfileProvider);

    final resolvedEvent =
        TournamentOfflineStore.getReleasedTournamentById(
          hive: hive,
          tournamentId: widget.tournamentId,
          serverEvents: [
            ...(tournamentState.valueOrNull ?? const <Map<String, dynamic>>[]),
            if (eventAsync.valueOrNull != null) eventAsync.valueOrNull!,
          ],
          fallbackEvent: eventAsync.valueOrNull ?? widget.initialEvent,
        ) ??
        eventAsync.valueOrNull ??
        widget.initialEvent;

    final isEventLoading = eventAsync.isLoading && resolvedEvent == null;
    final List<Map<String, dynamic>> realDivisions = resolvedEvent != null
        ? TournamentOfflineStore.extractRealTournamentDivisions(resolvedEvent)
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : <Map<String, dynamic>>[];

    final authProfile =
        ref.watch(authProvider).userProfile ?? const <String, dynamic>{};
    final nestedUser = authProfile['user'];
    final currentUserId = (authProfile['id'] ??
            authProfile['userId'] ??
            (nestedUser is Map ? nestedUser['id'] : null) ??
            _currentAthleteId())
        .toString();
    final canonicalProfileQr = TournamentOfflineStore.buildSettingsIdentityQr(
      authProfile,
    );

    final existingRegistration =
        TournamentOfflineStore.findAthleteRegistrationForTournament(
          hive: hive,
          tournamentId: widget.tournamentId,
          tournament: resolvedEvent,
          athleteId: _currentAthleteId(),
          userId: currentUserId,
          profileQrCode: canonicalProfileQr,
          myRegistrations: myRegistrationsAsync.valueOrNull,
        );
    final isUpdating = existingRegistration != null;

    _ensureSelectionHydrated(
      realDivisions: realDivisions,
      existingRegistration: existingRegistration,
    );

    final eventStatus =
        (resolvedEvent?['status'] ?? '').toString().trim().toUpperCase();
    final isEventClosedForNewEntry = !isUpdating &&
        resolvedEvent != null &&
        (resolvedEvent['registrationOpen'] == false ||
            const <String>{
              'COMPLETED',
              'FINISHED',
              'CANCELLED',
              'CANCELED',
              'REGISTRATION_CLOSED',
              'ENTRIES_CLOSED',
              'CLOSED',
              'DRAFT',
              'UNRELEASED',
            }.contains(eventStatus));

    final feeLabel = _formatEntryFeeLabel(resolvedEvent);
    final entryFeePkr = parsePkrFeeFromMaps(resolvedEvent);
    final isPaidPkrEvent = entryFeePkr > 0;
    final paymentOptionsAsync = isPaidPkrEvent
        ? ref.watch(athletePaymentOptionsProvider(widget.tournamentId))
        : null;
    final paymentOptionsData = paymentOptionsAsync?.valueOrNull;
    final paymentOptionReg = paymentOptionsData?['registration'] is Map
        ? Map<String, dynamic>.from(paymentOptionsData!['registration'] as Map)
        : null;
    final latestSubmission = paymentOptionsData?['latestSubmission'] is Map
        ? Map<String, dynamic>.from(
            paymentOptionsData!['latestSubmission'] as Map,
          )
        : null;

    final effectiveRegistrationForPayment = <String, dynamic>{
      if (existingRegistration != null) ...existingRegistration,
      if (paymentOptionReg != null) ...paymentOptionReg,
      if (latestSubmission != null) ...{
        if (latestSubmission['status'] != null)
          'paymentStatus': latestSubmission['status'],
        if (latestSubmission['rejectionReason'] != null)
          'paymentRejectionReason': latestSubmission['rejectionReason'],
      },
    };
    final activeRegistrationId = (_activePaidRegistrationId ??
            paymentOptionReg?['id'] ??
            existingRegistration?['id'] ??
            existingRegistration?['registrationId'])
        ?.toString()
        .trim();
    final hasPaidRegRecord = isPaidPkrEvent &&
        activeRegistrationId != null &&
        activeRegistrationId.isNotEmpty;
    final paymentState = hasPaidRegRecord
        ? resolveRegistrationPaymentState(
            effectiveRegistrationForPayment,
            event: resolvedEvent,
          )
        : null;

    final formatLabel = _formatMatchFormatLabel(resolvedEvent);
    final maxGuests = _resolveMaxGuests(resolvedEvent);
    final appliedList = (resolvedEvent?['appliedAthletes'] is List)
        ? (resolvedEvent!['appliedAthletes'] as List)
        : const [];
    final registeredCount = appliedList.isNotEmpty
        ? appliedList.length
        : ((resolvedEvent?['registeredCount'] as num?)?.toInt() ?? 0);
    final capacity = (resolvedEvent?['capacity'] as num?)?.toInt() ?? 64;
    final remainingSlots = (capacity - registeredCount) < 0
        ? 0
        : (capacity - registeredCount);

    final selectedDivisionLabel = _selectedWeightClass.isNotEmpty
        ? '$_selectedWeightClass • ${ArmSphereFormatters.formatArmLabel(_armChoice)}'
        : 'Select a Created Division';

    final venueSummary = ArmSphereFormatters.formatPublicLocation(
      venueName: (resolvedEvent?['venue'] ??
              resolvedEvent?['venueName'] ??
              resolvedEvent?['location'])
          ?.toString(),
      city: resolvedEvent?['city']?.toString(),
      province: resolvedEvent?['province']?.toString(),
      fallback: '',
    );

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.championshipBelt,
      enableEmberVignette: true,
      extendBodyBehindAppBar: true,
      safeAreaTop: true,
      safeAreaBottom: true,
      backdropDimming: 0.18,
      appBar: MythicAppBar(
        leading: const CrystalBackButton(fallbackRoute: '/tournaments'),
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            isUpdating
                ? 'Update Tournament Division'
                : 'Official Event Registration',
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontWeight: FontWeight.bold,
              color: tokens.textPure,
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                AppTheme.space16,
                AppTheme.space16,
                AppTheme.space16,
                AppTheme.space24,
              ),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (isUpdating) ...[
                      ForgedSurfaceCard(
                        padding: const EdgeInsets.all(14),
                        borderRadius: 14,
                        borderColor: tokens.semanticEmerald.withValues(
                          alpha: 0.65,
                        ),
                        edgeAccentColor: tokens.semanticEmerald,
                        child: Row(
                          children: [
                            Icon(
                              Icons.verified_rounded,
                              color: tokens.semanticEmerald,
                              size: 20,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'ACTIVE REGISTRATION • UPDATE MODE',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontWeight: FontWeight.w900,
                                      fontSize: 11,
                                      letterSpacing: 0.6,
                                      color: tokens.semanticEmerald,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    'Currently registered in ${(existingRegistration['registeredWeightLabel'] ?? existingRegistration['weightCategory'] ?? existingRegistration['weightClass'] ?? _selectedWeightClass)} • ${ArmSphereFormatters.formatArmLabel((existingRegistration['registeredArm'] ?? existingRegistration['arm'] ?? _armChoice).toString())}',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12.5,
                                      color: tokens.textPure,
                                    ),
                                  ),
                                  if (paymentState != null &&
                                      paymentState.status !=
                                          PkrPaymentUiStatus.free) ...[
                                    const SizedBox(height: 6),
                                    PkrPaymentStatusChip(
                                      paymentState: paymentState,
                                      compact: true,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Updating your division preserves your existing payment status safely.',
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontBody,
                                        fontSize: 11,
                                        color: tokens.textSecondary,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppTheme.space16),
                    ],

                    // Tournament Overview & Real Metadata Card
                    if (resolvedEvent != null) ...[
                      ForgedSurfaceCard(
                        padding: const EdgeInsets.all(AppTheme.space16),
                        borderColor: tokens.cardBorder,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: StaticSafeNameText(
                                    resolvedEvent['name']?.toString() ??
                                        'Sanctioned Tournament',
                                    maxLines: 2,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                      color: tokens.textPure,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                StatusChip(
                                  label: feeLabel,
                                  color: tokens.primaryAccent,
                                ),
                              ],
                            ),
                            if (venueSummary.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Icon(
                                    Icons.location_on_outlined,
                                    size: 13,
                                    color: tokens.textMuted,
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      venueSummary,
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontBody,
                                        color: tokens.textSecondary,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                if (eventStatus.isNotEmpty)
                                  EventStatusBadge(
                                    status: eventStatus,
                                    registrationOpen:
                                        resolvedEvent['registrationOpen']
                                            as bool?,
                                    compact: true,
                                  ),
                                StatusChip(
                                  label:
                                      '$registeredCount / $capacity Athletes • $remainingSlots Slots Open',
                                  color: tokens.semanticEmerald,
                                ),
                                StatusChip(
                                  label: formatLabel,
                                  color: tokens.combatSteelBlue,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppTheme.space16),
                    ],

                    // Created Bracket Categories Matrix (ONLY Real Created Divisions)
                    ForgedSurfaceCard(
                      padding: const EdgeInsets.all(AppTheme.space16),
                      borderColor: tokens.primaryAccent.withValues(alpha: 0.4),
                      edgeAccentColor: tokens.primaryAccent,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  'CREATED TOURNAMENT DIVISIONS',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 11.5,
                                    letterSpacing: 0.8,
                                    color: tokens.primaryAccent,
                                  ),
                                ),
                              ),
                              StatusChip(
                                label: '${realDivisions.length} ACTIVE',
                                color: tokens.semanticEmerald,
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Select from the official divisions created by the host organization for this tournament.',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: tokens.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 12),
                          if (realDivisions.isEmpty)
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: tokens.canvas.withValues(alpha: 0.72),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: tokens.cardBorder),
                              ),
                              child: Text(
                                'No active divisions have been published for this tournament yet.',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: tokens.textSecondary,
                                ),
                              ),
                            )
                          else
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final div in realDivisions)
                                  Builder(
                                    builder: (context) {
                                      final divId = (div['divisionId'] ?? '')
                                          .toString();
                                      final divWeight =
                                          (div['weightClass'] ?? '').toString();
                                      final divArm = _normalizeArmCode(
                                        (div['armCode'] ??
                                                div['arm'] ??
                                                'RIGHT')
                                            .toString(),
                                      );
                                      final isSelected =
                                          _selectedDivisionId == divId ||
                                              (_selectedWeightClass ==
                                                      divWeight &&
                                                  _armChoice == divArm);
                                      return GestureDetector(
                                        key: ValueKey<String>(
                                          'division_tile_${divId.isNotEmpty ? divId : '${divWeight}_$divArm'}',
                                        ),
                                        onTap: () => _selectDivisionItem(div),
                                        child: AnimatedContainer(
                                          duration: ReducedMotion.duration(
                                            context,
                                            const Duration(milliseconds: 140),
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 10,
                                          ),
                                          decoration: BoxDecoration(
                                            color: isSelected
                                                ? tokens.primaryAccent
                                                    .withValues(alpha: 0.16)
                                                : tokens.canvas.withValues(
                                                    alpha: 0.72,
                                                  ),
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            border: Border.all(
                                              color: isSelected
                                                  ? tokens.primaryAccent
                                                  : tokens.cardBorder,
                                              width: isSelected ? 1.5 : 1.0,
                                            ),
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                (div['label'] ??
                                                        '$divWeight • ${ArmSphereFormatters.formatArmLabel(divArm)}')
                                                    .toString(),
                                                style: TextStyle(
                                                  fontFamily:
                                                      AppTheme.fontDisplay,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w800,
                                                  color: isSelected
                                                      ? tokens.primaryAccentLight
                                                      : tokens.textPure,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                isSelected
                                                    ? 'Selected Division ✓'
                                                    : 'Sanctioned Bracket',
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: isSelected
                                                      ? FontWeight.w700
                                                      : FontWeight.w500,
                                                  color: isSelected
                                                      ? tokens.semanticEmerald
                                                      : tokens.textSecondary,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                              ],
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppTheme.space16),

                    // WO-08: Visual division tile selection above is the single source
                    // of truth (no redundant Division/Weight/Arm dropdown triplication).
                    if (realDivisions.isNotEmpty && maxGuests > 0) ...[
                      ForgedSurfaceCard(
                        padding: const EdgeInsets.all(AppTheme.space16),
                        borderColor: tokens.cardBorder,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Spectator Guests Allowance',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                      color: tokens.textPure,
                                    ),
                                  ),
                                  Text(
                                    'Up to $maxGuests accompanied guests verified via your Profile QR',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: tokens.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Row(
                              children: [
                                IconButton(
                                  onPressed: _guestCount.clamp(0, maxGuests) > 0
                                      ? () => setState(() => _guestCount =
                                          (_guestCount.clamp(0, maxGuests)) - 1)
                                      : null,
                                  icon: Icon(
                                    Icons.remove_circle_outline,
                                    color: _guestCount.clamp(0, maxGuests) > 0
                                        ? tokens.textPure
                                        : tokens.textMuted,
                                  ),
                                ),
                                TabularMetricText(
                                  '${_guestCount.clamp(0, maxGuests)}',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 15,
                                    color: tokens.primaryAccentLight,
                                  ),
                                ),
                                IconButton(
                                  onPressed: _guestCount.clamp(0, maxGuests) < maxGuests
                                      ? () => setState(() => _guestCount =
                                          (_guestCount.clamp(0, maxGuests)) + 1)
                                      : null,
                                  icon: Icon(
                                    Icons.add_circle_outline,
                                    color: _guestCount.clamp(0, maxGuests) < maxGuests
                                        ? tokens.textPure
                                        : tokens.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppTheme.space16),
                    ] else if (realDivisions.isNotEmpty && maxGuests == 0) ...[
                      ForgedSurfaceCard(
                        padding: const EdgeInsets.all(AppTheme.space16),
                        borderColor: tokens.cardBorder,
                        child: Row(
                          children: [
                            Icon(
                              Icons.no_accounts_outlined,
                              size: 20,
                              color: tokens.textSecondary,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Accompanied Guests: Not Permitted (0)',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                      color: tokens.textPure,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'The organizer set accompanied guest passes to 0 for this tournament.',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: tokens.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppTheme.space16),
                    ],

                    // Registration Summary & Permanent Profile QR Notice Card
                    _RegistrationSummaryCard(
                      selectedDivisionLabel: selectedDivisionLabel,
                      feeLabel: feeLabel,
                      formatLabel: formatLabel,
                      guestCount: _guestCount.clamp(0, maxGuests),
                      isUpdating: isUpdating,
                      isLoading: isEventLoading,
                    ),

                    // Manual PKR Tournament Payment Section (Paid events ONLY; Free 0 PKR bypasses completely)
                    if (hasPaidRegRecord && paymentState != null) ...[
                      const SizedBox(height: AppTheme.space16),
                      if (paymentOptionsAsync != null &&
                          paymentOptionsAsync.isLoading &&
                          paymentOptionsData == null)
                        ForgedSurfaceCard(
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              child: CircularProgressIndicator(
                                color: tokens.primaryAccent,
                              ),
                            ),
                          ),
                        )
                      else
                        PkrPaymentSubmissionPanel(
                          entryFeePkr: entryFeePkr,
                          paymentOptions:
                              paymentOptionsData ?? const <String, dynamic>{},
                          paymentState: paymentState,
                          latestSubmission: latestSubmission,
                          isSubmitting: _isSubmittingPayment,
                          onSubmitPayment: (payload) => _submitManualPkrPayment(
                            registrationId: activeRegistrationId!,
                            payload: payload,
                          ),
                        ),
                    ] else if (isPaidPkrEvent && !isUpdating) ...[
                      const SizedBox(height: AppTheme.space16),
                      ForgedSurfaceCard(
                        edgeAccentColor: tokens.primaryAccent,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              Icons.account_balance_wallet_outlined,
                              size: 18,
                              color: tokens.primaryAccent,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Paid Tournament (${formatPkrAmount(entryFeePkr)}): after locking your division below, submit your manual PKR transfer receipt (or select Cash at Venue if enabled) for organizer verification.',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontBody,
                                  fontSize: 12,
                                  height: 1.4,
                                  color: tokens.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          StickyBottomActionBar(
            primaryActionLabel: isEventLoading
                ? 'Loading Event Details...'
                : (isEventClosedForNewEntry
                    ? 'Registration Closed'
                    : (isUpdating
                        ? 'Update Registration'
                        : (isPaidPkrEvent
                            ? 'Lock Division & Continue to PKR Payment'
                            : 'Apply to Compete — $feeLabel'))),
            primaryActionIcon: isEventClosedForNewEntry
                ? Icons.lock_clock_outlined
                : (isUpdating
                    ? Icons.edit_note_rounded
                    : Icons.how_to_reg_outlined),
            isLoading: _isLoading,
            disclaimerText: isPaidPkrEvent
                ? 'Manual PKR verification required before weigh-in clearance'
                : 'Verified via your single permanent Profile QR Code at weigh-in, gate & table',
            onPrimaryAction: (_isLoading ||
                    isEventLoading ||
                    realDivisions.isEmpty ||
                    isEventClosedForNewEntry)
                ? null
                : () => _submit(
                      isUpdating: isUpdating,
                      entryFeePkr: entryFeePkr,
                    ),
          ),
        ],
      ),
    );
  }
}

class _RegistrationSummaryCard extends StatelessWidget {
  final String selectedDivisionLabel;
  final String feeLabel;
  final String formatLabel;
  final int guestCount;
  final bool isUpdating;
  final bool isLoading;

  const _RegistrationSummaryCard({
    required this.selectedDivisionLabel,
    required this.feeLabel,
    required this.formatLabel,
    required this.guestCount,
    required this.isUpdating,
    this.isLoading = false,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return ForgedSurfaceCard(
      key: const ValueKey('registration_summary_card'),
      padding: const EdgeInsets.all(AppTheme.space16),
      borderRadius: AppTheme.radiusMedium,
      borderColor: tokens.primaryAccent.withValues(alpha: 0.4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: tokens.primaryAccent.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
                      ),
                      child: Icon(
                        Icons.receipt_long_outlined,
                        size: 16,
                        color: tokens.primaryAccent,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'REGISTRATION SUMMARY',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                          letterSpacing: 0.8,
                          color: tokens.textPure,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              StatusChip(
                label: isUpdating ? 'UPDATE MODE' : 'SANCTIONED ENTRY',
                type: StatusType.success,
              ),
            ],
          ),
          const SizedBox(height: AppTheme.space12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: tokens.canvas.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
              border: Border.all(color: tokens.cardBorder, width: 0.9),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.sports_kabaddi,
                  size: 16,
                  color: tokens.primaryAccent,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '$selectedDivisionLabel • $formatLabel',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontWeight: FontWeight.bold,
                      fontSize: 12.5,
                      color: tokens.textPure,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTheme.space12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  'Accompanied Spectator Guests',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontBody,
                    fontSize: 12.5,
                    color: tokens.textSecondary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              TabularMetricText(
                '$guestCount Guests',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: tokens.textPure,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  'Total Entry Fee Due',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    letterSpacing: 0.5,
                    color: tokens.textPure,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  isLoading ? 'Loading...' : feeLabel,
                  key: const ValueKey('registration_total_fee_text'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    color: tokens.primaryAccentLight,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
