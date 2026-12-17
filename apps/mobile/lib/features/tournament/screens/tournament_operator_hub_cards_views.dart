import 'dart:async';
import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/state_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/armsphere_qr_scanner_modal.dart';
import '../../../core/widgets/crystal_horizontal_chip_strip.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/status_chip.dart';
import '../services/tournament_offline_store.dart';

// =============================================================================
// SHARED HOLD-TO-READ (LONG PRESS FULL TEXT PREVIEW) & WEIGHT/DIVISION HELPERS
// =============================================================================

void showHoldFullTextPopup(
  BuildContext context, {
  String? title,
  required String fullText,
}) {
  final cleaned = fullText.trim();
  if (cleaned.isEmpty) return;
  HapticFeedback.mediumImpact();
  showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.65),
    builder: (ctx) {
      final tokens = ArmSphereThemeTokens.of(ctx);
      return Dialog(
        backgroundColor: tokens.modalSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: tokens.primaryAccent, width: 1.4),
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title != null && title.trim().isNotEmpty) ...[
                Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      color: tokens.primaryAccent,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        title.trim().toUpperCase(),
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                          letterSpacing: 0.6,
                          color: tokens.primaryAccent,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              Text(
                cleaned,
                style: TextStyle(
                  fontSize: 15,
                  height: 1.4,
                  fontWeight: FontWeight.w700,
                  color: tokens.textPrimary,
                ),
              ),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(
                    'CLOSE',
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontWeight: FontWeight.w900,
                      fontSize: 12,
                      color: tokens.primaryAccent,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class HoldToInspectText extends StatelessWidget {
  final String fullText;
  final String? title;
  final Widget child;

  const HoldToInspectText({
    super.key,
    required this.fullText,
    this.title,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final trimmed = fullText.trim();
    if (trimmed.isEmpty) return child;
    final tokens = ArmSphereThemeTokens.of(context);
    return Tooltip(
      message: trimmed,
      preferBelow: false,
      decoration: BoxDecoration(
        color: tokens.modalSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: tokens.primaryAccent, width: 1.2),
      ),
      textStyle: TextStyle(
        color: tokens.textPrimary,
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
      ),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onLongPress: () => showHoldFullTextPopup(
          context,
          title: title,
          fullText: trimmed,
        ),
        child: child,
      ),
    );
  }
}

double parseWeightClassCeilingKg(String? label) {
  if (label == null || label.trim().isEmpty) return 999.0;
  final upper = label.toUpperCase();
  if (upper.contains('OPEN') ||
      upper.contains('+') ||
      upper.contains('UNLIMITED')) {
    return 999.0;
  }
  final match = RegExp(r'(\d+(\.\d+)?)').firstMatch(upper);
  if (match != null) {
    return double.tryParse(match.group(1)!) ?? 999.0;
  }
  return 999.0;
}

String resolveAthleteWeightLimitLabel(Map<String, dynamic> athlete) {
  final reg = (athlete['registeredWeightLabel'] ?? '').toString().trim();
  if (reg.isNotEmpty && reg.toLowerCase() != 'null') return reg;
  final wc = (athlete['weightClass'] ?? '').toString().trim();
  if (wc.isNotEmpty && wc.toLowerCase() != 'null') return wc;
  final cat = (athlete['categoryLabel'] ?? '').toString().trim();
  if (cat.isNotEmpty) {
    return cat.split('•').first.trim();
  }
  return '80 kg';
}

int? resolveAthleteElo(Map<String, dynamic> athlete) {
  final armUpper =
      (athlete['armCode'] ?? athlete['arm'] ?? athlete['categoryLabel'] ?? '')
          .toString()
          .toUpperCase();
  final dynamic v = armUpper.contains('LEFT')
      ? (athlete['leftArmElo'] ?? athlete['eloRating'] ?? athlete['elo'])
      : (athlete['rightArmElo'] ?? athlete['eloRating'] ?? athlete['elo']);
  if (v is num) return v.toInt() > 0 ? v.toInt() : null;
  final parsed = int.tryParse(v?.toString() ?? '');
  return (parsed != null && parsed > 0) ? parsed : null;
}

String formatAthleteEloLabel(int? elo) {
  return elo != null ? 'ELO $elo' : 'Unrated';
}

String? resolveAthleteClub(Map<String, dynamic> athlete) {
  final c = (athlete['clubName'] ?? athlete['club'] ?? '').toString().trim();
  if (c.isEmpty ||
      c.toLowerCase() == 'null' ||
      c.toLowerCase() == 'armsphere club' ||
      c.toLowerCase() == 'armsphere official athlete') {
    return null;
  }
  return c;
}

double? resolveAthletePrKg(Map<String, dynamic> athlete) {
  final dynamic raw = athlete['prKg'] ?? athlete['maxLiftKg'];
  if (raw is num) {
    final val = raw.toDouble();
    return val > 0 ? val : null;
  }
  final parsed = double.tryParse(raw?.toString() ?? '');
  return (parsed != null && parsed > 0) ? parsed : null;
}

String resolveAthleteQr(Map<String, dynamic> athlete) {
  final explicit = (athlete['profileQrCode'] ??
          athlete['settingsIdentityQr'] ??
          athlete['qrCode'] ??
          athlete['qrCodePayload'] ??
          '')
      .toString()
      .trim();
  if (explicit.isNotEmpty) return explicit;
  final uid =
      (athlete['userId'] ?? athlete['athleteId'] ?? athlete['id'] ?? '')
          .toString()
          .trim();
  if (uid.isNotEmpty) {
    return TournamentOfflineStore.buildSettingsAthleteIdentityQr(
      athleteId: uid,
    );
  }
  return '';
}

String eloTierBadgeForRating(int elo) {
  if (elo >= 1800) return 'GRANDMASTER';
  if (elo >= 1650) return 'MASTER';
  if (elo >= 1500) return 'ELITE CONTENDER';
  return 'PROSPECT';
}

String compactDivisionTag(String rawLabel) {
  final trimmed = rawLabel.trim();
  if (trimmed.isEmpty ||
      trimmed.toUpperCase() == 'ALL' ||
      trimmed == 'All Categories') {
    return 'All';
  }
  String weightPart = trimmed.split('•').first.trim();
  weightPart = weightPart.replaceAll(' ', '');
  final upper = trimmed.toUpperCase();
  if (upper.contains('RIGHT')) {
    return '$weightPart R';
  }
  if (upper.contains('LEFT')) {
    return '$weightPart L';
  }
  return trimmed;
}

// =============================================================================
// 1. CARD 2 — ATHLETE REGISTRY SCREEN (SCROLLABLE, TOP CAROUSEL & ROSTER)
// =============================================================================
class Card2AppliedAthletesView extends StatefulWidget {
  final Map<String, dynamic> tournament;
  final List<Map<String, String>> separatedDivisions;
  final List<Map<String, dynamic>> appliedAthletes;
  final String autoSaveBannerText;
  final ValueChanged<List<Map<String, dynamic>>> onUpdateAthletes;
  final ValueChanged<String> onOpenWeighInForAthlete;
  final VoidCallback onBackToHub;

  const Card2AppliedAthletesView({
    super.key,
    required this.tournament,
    required this.separatedDivisions,
    required this.appliedAthletes,
    required this.autoSaveBannerText,
    required this.onUpdateAthletes,
    required this.onOpenWeighInForAthlete,
    required this.onBackToHub,
  });

  static Future<void> showRegisterAthleteModal({
    required BuildContext context,
    required Map<String, dynamic> tournament,
    required List<Map<String, String>> separatedDivisions,
    required List<Map<String, dynamic>> appliedAthletes,
    required ValueChanged<List<Map<String, dynamic>>> onUpdateAthletes,
    WidgetRef? ref,
  }) async {
    final nameCtrl = TextEditingController();
    final clubCtrl = TextEditingController();
    final eloCtrl = TextEditingController();
    final prCtrl = TextEditingController();
    final maxLiftCtrl = TextEditingController();
    String? selectedAthleteId;
    String? selectedProfileQrCode;
    List<Map<String, dynamic>> searchMatches = [];
    bool isSearching = false;
    Timer? debounceTimer;

    final divisions = separatedDivisions.isNotEmpty
        ? separatedDivisions
        : [
            {
              'weightLabel': '80 kg',
              'arm': 'RIGHT',
              'label': '80 kg • Right Arm',
            }
          ];
    Map<String, String> selectedDiv = divisions.first;

    void onNameChanged(String val, void Function(void Function()) setModalState) {
      debounceTimer?.cancel();
      final q = val.trim();
      if (q.isEmpty || ref == null) {
        setModalState(() {
          searchMatches = [];
          isSearching = false;
        });
        return;
      }
      setModalState(() => isSearching = true);
      debounceTimer = Timer(const Duration(milliseconds: 300), () async {
        try {
          final results = await ref.read(athleteRepositoryProvider).searchAthletes(q);
          setModalState(() {
            searchMatches = results;
            isSearching = false;
          });
        } catch (_) {
          setModalState(() => isSearching = false);
        }
      });
    }

    final hostTokens = ArmSphereThemeTokens.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: hostTokens.modalSurface,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        side: BorderSide(color: hostTokens.cardBorder, width: 1.0),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final tokens = ArmSphereThemeTokens.of(ctx);
            return GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  20,
                  20,
                  MediaQuery.viewInsetsOf(ctx).bottom + 24,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color:
                                  tokens.primaryAccent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: tokens.primaryAccent
                                    .withValues(alpha: 0.45),
                              ),
                            ),
                            child: Icon(
                              Icons.person_add_alt_1_rounded,
                              color: tokens.primaryAccent,
                              size: 18,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'ADD ATHLETE TO REGISTRY',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontWeight: FontWeight.w900,
                                fontSize: 16,
                                color: tokens.textPrimary,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(sheetCtx).pop(),
                            icon: Icon(
                              Icons.close_rounded,
                              color: tokens.textSecondary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),

                      // Clean non-colliding Athlete Full Name Field
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'ATHLETE FULL NAME',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.w800,
                              fontSize: 11,
                              color: tokens.primaryAccent,
                              letterSpacing: 0.6,
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextField(
                            controller: nameCtrl,
                            onTapOutside: (_) =>
                                FocusManager.instance.primaryFocus?.unfocus(),
                            style: TextStyle(
                              color: tokens.textPrimary,
                              fontSize: 14,
                            ),
                            decoration: const InputDecoration(
                              hintText: 'e.g. Tariq Mehmood',
                              prefixIcon: Icon(Icons.badge_outlined, size: 18),
                              isDense: true,
                            ),
                            onChanged: (val) => onNameChanged(val, setModalState),
                          ),
                        ],
                      ),

                      if (isSearching)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(tokens.primaryAccent),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Searching athlete database...',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: tokens.primaryAccent,
                                ),
                              ),
                            ],
                          ),
                        ),

                      if (searchMatches.isNotEmpty)
                        Container(
                          margin: const EdgeInsets.only(top: 8),
                          constraints: const BoxConstraints(maxHeight: 140),
                          decoration: BoxDecoration(
                            color: tokens.cardSurface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: tokens.cardBorder),
                          ),
                          child: ListView.separated(
                            shrinkWrap: true,
                            padding: const EdgeInsets.all(6),
                            itemCount: searchMatches.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 4),
                            itemBuilder: (ctx, idx) {
                              final athlete = searchMatches[idx];
                              final aName = (athlete['displayName'] ?? athlete['fullName'] ?? athlete['name'] ?? '').toString();
                              final aClub = (athlete['clubName'] ?? athlete['club'] ?? athlete['city'] ?? '').toString().trim();
                              final rawElo = athlete['eloRating'] ?? athlete['rightArmElo'] ?? athlete['elo'];
                              final aElo = rawElo != null ? rawElo.toString() : '';
                              return InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setModalState(() {
                                    nameCtrl.text = aName;
                                    clubCtrl.text = aClub;
                                    eloCtrl.text = aElo;
                                    selectedAthleteId = (athlete['userId'] ??
                                            athlete['id'] ??
                                            athlete['athleteId'] ??
                                            '')
                                        .toString();
                                    selectedProfileQrCode =
                                        athlete['profileQrCode']?.toString();
                                    searchMatches = [];
                                  });
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                  decoration: BoxDecoration(
                                    color: tokens.recessedSurface,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(Icons.check_circle_outline_rounded, size: 14, color: tokens.primaryAccent),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          aClub.isNotEmpty ? '$aName • $aClub' : aName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: tokens.textPrimary),
                                        ),
                                      ),
                                      if (aElo.isNotEmpty)
                                        Text('ELO $aElo', style: TextStyle(fontFamily: AppTheme.fontMono, fontSize: 11, color: tokens.primaryAccent)),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),

                      const SizedBox(height: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'WEIGHT & ARM DIVISION',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.w800,
                              fontSize: 11,
                              color: tokens.primaryAccent,
                              letterSpacing: 0.6,
                            ),
                          ),
                          const SizedBox(height: 6),
                          DropdownButtonFormField<String>(
                            initialValue: selectedDiv['label'],
                            dropdownColor: tokens.modalSurface,
                            borderRadius: BorderRadius.circular(12),
                            elevation: 8,
                            style: TextStyle(
                              color: tokens.textPrimary,
                              fontSize: 13,
                            ),
                            decoration: const InputDecoration(
                              isDense: true,
                              prefixIcon:
                                  Icon(Icons.fitness_center_rounded, size: 18),
                            ),
                            items: [
                              for (final d in divisions)
                                DropdownMenuItem(
                                  value: d['label'],
                                  child: Text(d['label'] ?? ''),
                                ),
                            ],
                            onChanged: (v) {
                              if (v == null) return;
                              final match = divisions.firstWhere(
                                (d) => d['label'] == v,
                                orElse: () => divisions.first,
                              );
                              setModalState(() => selectedDiv = match);
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'ELO RATING',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 11,
                                    color: tokens.primaryAccent,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                TextField(
                                  controller: eloCtrl,
                                  keyboardType: TextInputType.number,
                                  onTapOutside: (_) =>
                                      FocusManager.instance.primaryFocus?.unfocus(),
                                  style:
                                      TextStyle(color: tokens.textPrimary),
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    prefixIcon:
                                        Icon(Icons.leaderboard_rounded, size: 18),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'CLUB / CITY',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 11,
                                    color: tokens.primaryAccent,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                TextField(
                                  controller: clubCtrl,
                                  onTapOutside: (_) =>
                                      FocusManager.instance.primaryFocus?.unfocus(),
                                  style:
                                      TextStyle(color: tokens.textPrimary),
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    prefixIcon:
                                        Icon(Icons.shield_outlined, size: 18),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'VERIFIED PR SUMMARY',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 11,
                                    color: tokens.primaryAccent,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                TextField(
                                  controller: prCtrl,
                                  onTapOutside: (_) =>
                                      FocusManager.instance.primaryFocus?.unfocus(),
                                  style:
                                      TextStyle(color: tokens.textPrimary),
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    prefixIcon: Icon(Icons.bolt_rounded, size: 18),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'MAX LIFT (KG)',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 11,
                                    color: tokens.primaryAccent,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                TextField(
                                  controller: maxLiftCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                                  onTapOutside: (_) =>
                                      FocusManager.instance.primaryFocus?.unfocus(),
                                  style:
                                      TextStyle(color: tokens.textPrimary),
                                  decoration: const InputDecoration(
                                    isDense: true,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      GestureDetector(
                        onTap: () {
                          final name = nameCtrl.text.trim();
                          if (name.isEmpty) return;
                          final elo = int.tryParse(eloCtrl.text.trim());
                          final maxLiftKg =
                              double.tryParse(maxLiftCtrl.text.trim());
                          final cleanClub = clubCtrl.text.trim();
                          final prSummary = prCtrl.text.trim().isNotEmpty
                              ? prCtrl.text.trim()
                              : (maxLiftKg != null && maxLiftKg > 0
                                  ? '${maxLiftKg.toStringAsFixed(0)} kg Max Lift'
                                  : null);
                          final rawDivLabel =
                              selectedDiv['label'] ?? '80 kg • Right Arm';
                          final weightPart =
                              selectedDiv['weightClass'] ??
                                  selectedDiv['weightLabel'] ??
                                  rawDivLabel.split('•').first.trim();
                          final armPart = selectedDiv['armCode'] ??
                              selectedDiv['arm'] ??
                              (rawDivLabel.toUpperCase().contains('LEFT')
                                  ? 'LEFT'
                                  : 'RIGHT');
                          final effectiveAthleteId = (selectedAthleteId != null &&
                                  selectedAthleteId!.trim().isNotEmpty)
                              ? selectedAthleteId!.trim()
                              : 'ath-reg-${DateTime.now().millisecondsSinceEpoch}';
                          final canonicalProfileQr = (selectedProfileQrCode !=
                                      null &&
                                  selectedProfileQrCode!.trim().isNotEmpty)
                              ? selectedProfileQrCode!.trim()
                              : TournamentOfflineStore
                                  .buildSettingsAthleteIdentityQr(
                                  athleteId: effectiveAthleteId,
                                );
                          final newAthlete = <String, dynamic>{
                            'id': effectiveAthleteId,
                            'userId': effectiveAthleteId,
                            'athleteId': effectiveAthleteId,
                            'athleteName': name,
                            'club': cleanClub.isEmpty ? null : cleanClub,
                            'clubName': cleanClub.isEmpty ? null : cleanClub,
                            'elo': elo,
                            'eloRating': elo,
                            if (prSummary != null) 'prSummary': prSummary,
                            'prKg': (maxLiftKg != null && maxLiftKg > 0)
                                ? maxLiftKg
                                : null,
                            'maxLiftKg': (maxLiftKg != null && maxLiftKg > 0)
                                ? maxLiftKg
                                : null,
                            if (selectedDiv['divisionId'] != null)
                              'divisionId': selectedDiv['divisionId'],
                            'registeredWeightLabel': weightPart,
                            'weightClass': weightPart,
                            'registeredArm': armPart,
                            'arm': armPart,
                            'divisionLabel': rawDivLabel,
                            'categoryLabel': rawDivLabel,
                            'profileQrCode': canonicalProfileQr,
                            'settingsIdentityQr': canonicalProfileQr,
                            'qrCode': canonicalProfileQr,
                            'qrCodePayload': canonicalProfileQr,
                            'appliedAt': DateTime.now().toIso8601String(),
                            'weighInStatus': 'PENDING',
                            'measuredWeightKg': null,
                            'guestPassesAllowed':
                                (tournament['athleteGuestPassAllowance']
                                            as num?)
                                        ?.toInt() ??
                                    1,
                            'checkedInAtGate': false,
                          };
                          final next = [
                            newAthlete,
                            ...appliedAthletes,
                          ];
                          onUpdateAthletes(next);
                          Navigator.of(sheetCtx).pop();
                          CrystalToast.show(
                            context,
                            title: 'Athlete Added',
                            message: '$name registered in $rawDivLabel.',
                            type: CrystalToastType.success,
                          );
                        },
                        child: Container(
                          height: 48,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                tokens.primaryAccent.withValues(
                                  alpha: tokens.isLight ? 0.16 : 0.22,
                                ),
                                tokens.recessedSurface,
                              ],
                            ),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: tokens.primaryAccent,
                              width: 1.3,
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.person_add_alt_1_rounded,
                                color: tokens.primaryAccent,
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'ADD ATHLETE TO REGISTRY',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12.5,
                                  color: tokens.textPrimary,
                                  letterSpacing: 0.6,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  State<Card2AppliedAthletesView> createState() =>
      _Card2AppliedAthletesViewState();
}

class _Card2AppliedAthletesViewState extends State<Card2AppliedAthletesView> {
  String _selectedCategoryFilter = 'ALL'; // 'ALL' or categoryLabel
  String _searchQuery = '';

  bool _athleteMatchesDivisionLabel(
    Map<String, dynamic> athlete,
    String targetLabel,
  ) {
    final rawCat = (athlete['divisionLabel'] ?? athlete['categoryLabel'] ?? '')
        .toString()
        .trim();
    if (rawCat == targetLabel) return true;
    return TournamentOfflineStore.divisionsMatch(
      labelA: targetLabel,
      weightB:
          (athlete['weightClass'] ?? athlete['registeredWeightLabel'] ?? '')
              .toString(),
      armB: (athlete['armCode'] ?? athlete['arm'] ?? '').toString(),
      labelB: rawCat,
    );
  }

  String _canonicalLabelForAthlete(
    Map<String, dynamic> athlete,
    List<String> canonicalLabels,
  ) {
    for (final lbl in canonicalLabels) {
      if (_athleteMatchesDivisionLabel(athlete, lbl)) {
        return lbl;
      }
    }
    return (athlete['divisionLabel'] ?? athlete['categoryLabel'] ?? '')
        .toString()
        .trim();
  }

  List<Map<String, String>> _buildCategoryChipsData() {
    final countsByLabel = <String, int>{};
    final orderedLabels = <String>[];

    final canonicalDivs = widget.separatedDivisions.isNotEmpty
        ? widget.separatedDivisions
        : TournamentOfflineStore.extractRealTournamentDivisions(
            widget.tournament,
          );

    for (final div in canonicalDivs) {
      final lbl = (div['label'] ?? '').trim();
      if (lbl.isNotEmpty && !orderedLabels.contains(lbl)) {
        orderedLabels.add(lbl);
        countsByLabel[lbl] = 0;
      }
    }

    for (final a in widget.appliedAthletes) {
      final matched = _canonicalLabelForAthlete(a, orderedLabels);
      if (matched.isEmpty) continue;
      if (countsByLabel.containsKey(matched)) {
        countsByLabel[matched] = (countsByLabel[matched] ?? 0) + 1;
      } else if (orderedLabels.isEmpty) {
        orderedLabels.add(matched);
        countsByLabel[matched] = 1;
      }
    }

    return [
      {
        'key': 'ALL',
        'label': 'All',
        'fullLabel': 'All Divisions (${widget.appliedAthletes.length} Athletes)',
        'count': widget.appliedAthletes.length.toString(),
      },
      for (final lbl in orderedLabels)
        {
          'key': lbl,
          'label': compactDivisionTag(lbl),
          'fullLabel': '$lbl (${countsByLabel[lbl] ?? 0} Athletes)',
          'count': (countsByLabel[lbl] ?? 0).toString(),
        },
    ];
  }

  List<Map<String, dynamic>> _getFilteredAthletes() {
    final q = _searchQuery.trim().toLowerCase();
    return widget.appliedAthletes.where((a) {
      if (_selectedCategoryFilter != 'ALL') {
        if (!_athleteMatchesDivisionLabel(a, _selectedCategoryFilter)) {
          return false;
        }
      }
      if (q.isNotEmpty) {
        final name = (a['athleteName'] ?? '').toString().toLowerCase();
        final qr = resolveAthleteQr(a).toLowerCase();
        final club = (resolveAthleteClub(a) ?? '').toLowerCase();
        final cat = (a['divisionLabel'] ?? a['categoryLabel'] ?? '')
            .toString()
            .toLowerCase();
        return name.contains(q) ||
            qr.contains(q) ||
            club.contains(q) ||
            cat.contains(q);
      }
      return true;
    }).toList();
  }

  List<Map<String, dynamic>> _getEloRankedAthletes() {
    final base = _selectedCategoryFilter == 'ALL'
        ? List<Map<String, dynamic>>.from(widget.appliedAthletes)
        : widget.appliedAthletes
            .where((a) => _athleteMatchesDivisionLabel(a, _selectedCategoryFilter))
            .toList();

    base.sort((a, b) {
      final eloA = resolveAthleteElo(a) ?? 0;
      final eloB = resolveAthleteElo(b) ?? 0;
      return eloB.compareTo(eloA);
    });
    return base;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final disableAnimations =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    final chips = _buildCategoryChipsData();
    final eloRanked = _getEloRankedAthletes();
    final filteredAthletes = _getFilteredAthletes();

    final seedIndexById = <String, int>{};
    for (int i = 0; i < eloRanked.length; i++) {
      final id = (eloRanked[i]['id'] ?? '').toString();
      if (id.isNotEmpty) {
        seedIndexById[id] = i + 1;
      }
    }

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: ListView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(
          AppTheme.space16,
          8,
          AppTheme.space16,
          120,
        ),
        children: [
          // 1. Division Filter Bar (Horizontally Scrollable Forged-Crystal Chips with Live Counts)
          CrystalHorizontalChipStrip(
            key: const ValueKey('card2_category_filter_bar'),
            padding: const EdgeInsets.symmetric(horizontal: 2),
            spacing: 8,
            children: [
              for (int i = 0; i < chips.length; i++)
                Builder(
                  builder: (_) {
                    final chip = chips[i];
                    final isSelected = _selectedCategoryFilter == chip['key'];
                    final isAll = chip['key'] == 'ALL';
                    final activeColor = isAll
                        ? tokens.combatCrimson
                        : tokens.primaryAccent;
                    final fullChipText =
                        chip['fullLabel'] ?? '${chip['label']} (${chip['count']})';
                    return HoldToInspectText(
                      title: 'Division Filter',
                      fullText: fullChipText,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(11),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          FocusManager.instance.primaryFocus?.unfocus();
                          setState(() {
                            _selectedCategoryFilter = chip['key'] ?? 'ALL';
                          });
                        },
                        child: AnimatedContainer(
                          duration: disableAnimations
                              ? Duration.zero
                              : const Duration(milliseconds: 160),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            gradient: isSelected
                                ? LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: isAll
                                        ? [
                                            tokens.combatCrimson.withValues(
                                              alpha: tokens.isLight ? 0.16 : 0.24,
                                            ),
                                            tokens.denseCardSurface,
                                          ]
                                        : [
                                            tokens.primaryAccent.withValues(
                                              alpha: tokens.isLight ? 0.18 : 0.24,
                                            ),
                                            tokens.denseCardSurface,
                                          ],
                                  )
                                : LinearGradient(
                                    colors: [
                                      tokens.cardSurface,
                                      tokens.recessedSurface,
                                    ],
                                  ),
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(
                              color: isSelected
                                  ? activeColor
                                  : tokens.cardBorder,
                              width: isSelected ? 1.3 : 1.0,
                            ),
                          ),
                          child: Text(
                            '${chip['label']} (${chip['count']})',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 12,
                              fontWeight: FontWeight.w900,
                              color: isSelected
                                  ? tokens.textPrimary
                                  : tokens.textSecondary,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
          ),
          const SizedBox(height: 12),

          // 2. Compact Roster Search Bar (Unfocuses on tap outside)
          TextField(
            onChanged: (v) => setState(() => _searchQuery = v),
            onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
            style: TextStyle(color: tokens.textPrimary, fontSize: 13.5),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Search name, club, or division',
              prefixIcon: Icon(
                Icons.search_rounded,
                size: 18,
                color: tokens.primaryAccent,
              ),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      onPressed: () {
                        setState(() => _searchQuery = '');
                        FocusManager.instance.primaryFocus?.unfocus();
                      },
                      icon: const Icon(Icons.clear_rounded, size: 16),
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 12),

          // 3. Clean Division Roster List (Gold-Standard G1 Rhythm)
          if (filteredAthletes.isEmpty)
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: tokens.cardSurface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: tokens.cardBorder, width: 1.0),
              ),
              child: Center(
                child: Text(
                  'No athletes match the selected division or search query.',
                  style: TextStyle(color: tokens.textMuted, fontSize: 12.5),
                ),
              ),
            )
          else
            for (int idx = 0; idx < filteredAthletes.length; idx++) ...[
              Builder(
                builder: (_) {
                  final athlete = filteredAthletes[idx];
                  final id = (athlete['id'] ?? '').toString();
                  final seedNum = seedIndexById[id] ?? (idx + 1);
                  final elo = resolveAthleteElo(athlete);
                  final eloText = formatAthleteEloLabel(elo);
                  final clubName = resolveAthleteClub(athlete);
                  final prKg = resolveAthletePrKg(athlete);
                  final weighStatus =
                      (athlete['weighInStatus'] ?? 'PENDING').toString();
                  final isVerified = weighStatus == 'VERIFIED';
                  final isUnmatched = weighStatus == 'UNMATCHED' ||
                      weighStatus == 'UNMATCH';
                  final qrCode = resolveAthleteQr(athlete);
                  final canonicalLabels = chips
                      .where((c) => c['key'] != 'ALL')
                      .map((c) => c['key'] ?? '')
                      .where((k) => k.isNotEmpty)
                      .toList();
                  final fullCat =
                      _canonicalLabelForAthlete(athlete, canonicalLabels);
                  final divTag = compactDivisionTag(fullCat);
                  final athleteName =
                      (athlete['athleteName'] ?? 'Athlete').toString();

                  final Color statusColor = isVerified
                      ? tokens.semanticEmerald
                      : isUnmatched
                          ? tokens.combatCrimson
                          : tokens.semanticAmber;
                  final String statusLabel = isVerified
                      ? 'Verified'
                      : isUnmatched
                          ? 'Unmatched'
                          : 'Awaiting Scale';

                  return HoldToInspectText(
                    title: athleteName,
                    fullText:
                        'Seed #$seedNum • $athleteName\nDivision: $fullCat${clubName != null ? '\nClub: $clubName' : ''}\n$eloText${prKg != null ? ' • PR: ${prKg.toStringAsFixed(0)} kg' : ''}\nWeigh-In Status: $statusLabel',
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 13,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.cardSurface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isVerified
                              ? tokens.jadeBadgeBorder
                              : isUnmatched
                                  ? tokens.combatCrimson.withValues(alpha: 0.6)
                                  : tokens.cardBorder,
                          width: 1.0,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Top row: Seed #, Full Athlete Name (maxLines: 2, full breathing room), Right-aligned Weigh-in Status
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 32,
                                height: 32,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: seedNum <= 3
                                      ? tokens.primaryAccent.withValues(alpha: 0.14)
                                      : tokens.recessedSurface,
                                  borderRadius: BorderRadius.circular(9),
                                  border: Border.all(
                                    color: seedNum <= 3
                                        ? tokens.primaryAccent.withValues(alpha: 0.6)
                                        : tokens.cardBorder,
                                  ),
                                ),
                                child: Text(
                                  '#$seedNum',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 11.5,
                                    color: seedNum <= 3
                                        ? tokens.primaryAccent
                                        : tokens.textSecondary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 11),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    athleteName,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14.5,
                                      height: 1.25,
                                      color: tokens.textPrimary,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () => widget.onOpenWeighInForAthlete(
                                  id.isNotEmpty ? id : qrCode,
                                ),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isVerified
                                        ? tokens.jadeBadgeSurface
                                        : statusColor.withValues(alpha: 0.13),
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: isVerified
                                          ? tokens.jadeBadgeBorder
                                          : statusColor.withValues(alpha: 0.55),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (isVerified) ...[
                                        Icon(
                                          Icons.check_rounded,
                                          size: 12,
                                          color: statusColor,
                                        ),
                                        const SizedBox(width: 3),
                                      ],
                                      Text(
                                        statusLabel,
                                        style: TextStyle(
                                          fontFamily: AppTheme.fontDisplay,
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                          color: statusColor,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 9),
                          // Bottom metadata row: Real registered division pill, real ELO, optional real club, optional real PR
                          Padding(
                            padding: const EdgeInsets.only(left: 43),
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: tokens.primaryAccent.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: tokens.primaryAccent.withValues(alpha: 0.45),
                                    ),
                                  ),
                                  child: Text(
                                    divTag,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: tokens.primaryAccent,
                                    ),
                                  ),
                                ),
                                Text(
                                  eloText,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: tokens.textPrimary,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                                if (clubName != null)
                                  Text(
                                    '• $clubName',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: tokens.textSecondary,
                                    ),
                                  ),
                                if (prKg != null)
                                  Text(
                                    '• PR ${prKg.toStringAsFixed(0)}kg',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: tokens.combatSteelBlue,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
        ],
      ),
    );
  }
}

// =============================================================================
// 2. CARD 4 — WEIGH-IN VERIFICATION SCREEN (SCROLLABLE, CLEAN SCALE CONSOLE)
// =============================================================================
class Card4WeighInVerificationView extends StatefulWidget {
  final Map<String, dynamic> tournament;
  final List<Map<String, String>> separatedDivisions;
  final List<Map<String, dynamic>> appliedAthletes;
  final String autoSaveBannerText;
  final String? initialScannedQrCode;
  final String? initialSelectedAthleteId;
  final ValueChanged<List<Map<String, dynamic>>>? onUpdateAthletes;
  final Future<void> Function({
    required List<Map<String, dynamic>> updatedAthletes,
    required String actionType,
    required Map<String, dynamic> syncPayload,
    required String bannerMessage,
  })? onCommitWeighInAction;
  final void Function({
    required Map<String, dynamic> athlete,
    required String newWeightLabel,
    required String newArm,
    required String newCategoryLabel,
    required bool autoPairInNewCategory,
  })? onSwitchCategoryAndPairInMatchups;
  final VoidCallback onBackToHub;

  const Card4WeighInVerificationView({
    super.key,
    required this.tournament,
    required this.separatedDivisions,
    required this.appliedAthletes,
    required this.autoSaveBannerText,
    this.initialScannedQrCode,
    this.initialSelectedAthleteId,
    this.onUpdateAthletes,
    this.onCommitWeighInAction,
    this.onSwitchCategoryAndPairInMatchups,
    required this.onBackToHub,
  });

  @override
  State<Card4WeighInVerificationView> createState() =>
      _Card4WeighInVerificationViewState();
}

class _Card4WeighInVerificationViewState
    extends State<Card4WeighInVerificationView> {
  late final TextEditingController _searchController;
  late List<Map<String, dynamic>> _athletesList;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _athletesList = widget.appliedAthletes
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    _searchController = TextEditingController();

    // Never auto-select any athlete or pre-fill a scale weight on initial entry.
    // Only auto-open the weigh-in sheet when explicitly launched with a scanned
    // QR code or selected athlete ID shortcut from Athlete Registry.
    final initialQr = (widget.initialScannedQrCode ?? '').trim();
    final initialId = (widget.initialSelectedAthleteId ?? '').trim();
    if (initialQr.isNotEmpty || initialId.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Map<String, dynamic>? target;
        if (initialQr.isNotEmpty) {
          target = _findAthleteByQrOrId(initialQr);
        } else if (initialId.isNotEmpty) {
          target = _findAthleteByQrOrId(initialId);
        }
        if (target != null) {
          _openWeighInBottomSheet(target);
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant Card4WeighInVerificationView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _athletesList = widget.appliedAthletes
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _athleteDisplayName(Map<String, dynamic> athlete) {
    final name = (athlete['athleteName'] ??
            athlete['fullName'] ??
            athlete['displayName'] ??
            athlete['name'] ??
            'Athlete')
        .toString()
        .trim();
    return name.isEmpty ? 'Athlete' : name;
  }

  String _athleteDivisionLabel(Map<String, dynamic> athlete) {
    final cat = (athlete['categoryLabel'] ?? athlete['divisionLabel'] ?? '')
        .toString()
        .trim();
    if (cat.isNotEmpty && cat.toLowerCase() != 'null') return cat;
    final weight = resolveAthleteWeightLimitLabel(athlete);
    final arm = _athleteArmLabel(athlete);
    return '$weight • $arm';
  }

  String _athleteArmUpper(Map<String, dynamic> athlete) {
    final raw = (athlete['armCode'] ??
            athlete['arm'] ??
            athlete['registeredArm'] ??
            athlete['categoryLabel'] ??
            'RIGHT')
        .toString()
        .toUpperCase();
    return raw.contains('LEFT') ? 'LEFT' : 'RIGHT';
  }

  String _athleteArmLabel(Map<String, dynamic> athlete) {
    return _athleteArmUpper(athlete) == 'LEFT' ? 'Left Arm' : 'Right Arm';
  }

  String _athleteKey(Map<String, dynamic> athlete) {
    return (athlete['id'] ??
            athlete['registrationId'] ??
            athlete['athleteId'] ??
            athlete['athleteName'] ??
            athlete['fullName'] ??
            '')
        .toString()
        .trim();
  }

  bool _isRealTournamentDivision(Map<String, dynamic> athlete) {
    if (widget.separatedDivisions.isEmpty) return true;
    final currentLabel = _athleteDivisionLabel(athlete);
    final currentWeight = resolveAthleteWeightLimitLabel(athlete);
    final currentArm = _athleteArmUpper(athlete);
    return widget.separatedDivisions.any((d) {
      final dLabel = (d['label'] ?? '').trim();
      final dWeight = (d['weightLabel'] ?? '').trim();
      final dArm = (d['arm'] ?? '').toUpperCase().contains('LEFT')
          ? 'LEFT'
          : 'RIGHT';
      if (dLabel.isNotEmpty &&
          TournamentOfflineStore.divisionsMatch(
            labelA: currentLabel,
            labelB: dLabel,
          )) {
        return true;
      }
      if (dArm != currentArm) return false;
      final aCeil = parseWeightClassCeilingKg(currentWeight);
      final dCeil = parseWeightClassCeilingKg(dWeight);
      return (aCeil - dCeil).abs() < 0.05;
    });
  }

  Map<String, String>? _findBestEligibleDivisionForWeight({
    required double weightKg,
    required String armUpper,
    String? excludeLabel,
  }) {
    final sameArm = widget.separatedDivisions.where((d) {
      final dArm = (d['arm'] ?? d['label'] ?? '').toUpperCase().contains('LEFT')
          ? 'LEFT'
          : 'RIGHT';
      return dArm == armUpper;
    }).toList();

    final candidates = sameArm.where((d) {
      final label = (d['label'] ?? '').trim();
      if (excludeLabel != null &&
          excludeLabel.isNotEmpty &&
          TournamentOfflineStore.divisionsMatch(
            labelA: label,
            labelB: excludeLabel,
          )) {
        return false;
      }
      final weightText = (d['weightLabel'] ?? label).trim();
      final ceiling = parseWeightClassCeilingKg(weightText);
      return ceiling >= 999.0 || weightKg <= ceiling;
    }).toList();

    if (candidates.isEmpty) return null;

    candidates.sort((a, b) {
      final aCeil = parseWeightClassCeilingKg(a['weightLabel'] ?? a['label']);
      final bCeil = parseWeightClassCeilingKg(b['weightLabel'] ?? b['label']);
      return aCeil.compareTo(bCeil);
    });
    return candidates.first;
  }

  Map<String, dynamic>? _findAthleteByQrOrId(String rawQuery) {
    final trimmed = rawQuery.trim();
    if (trimmed.isEmpty) return null;

    final resolved = TournamentOfflineStore.resolveAthleteFromQrOrQuery(
      tournament: <String, dynamic>{
        ...widget.tournament,
        'appliedAthletes': _athletesList,
      },
      rawInput: trimmed,
    );
    if (resolved != null) return resolved;

    final lower = trimmed.toLowerCase();
    for (final athlete in _athletesList) {
      final id = (athlete['id'] ?? '').toString().trim().toLowerCase();
      final regId = (athlete['registrationId'] ?? '').toString().trim().toLowerCase();
      final athId = (athlete['athleteId'] ?? '').toString().trim().toLowerCase();
      final userId = (athlete['userId'] ?? '').toString().trim().toLowerCase();
      final qr = resolveAthleteQr(athlete).toLowerCase();
      final name = _athleteDisplayName(athlete).toLowerCase();
      if (id == lower ||
          regId == lower ||
          athId == lower ||
          userId == lower ||
          (qr.isNotEmpty && (qr == lower || qr.contains(lower) || lower.contains(qr))) ||
          name == lower) {
        return athlete;
      }
    }
    return null;
  }

  void _emitAthletesUpdate(
    List<Map<String, dynamic>> nextList, {
    String actionType = 'VERIFY_WEIGH_IN',
    Map<String, dynamic>? syncPayload,
    String? bannerMessage,
  }) {
    setState(() {
      _athletesList = nextList;
    });
    widget.onUpdateAthletes?.call(nextList);
    if (widget.onCommitWeighInAction != null && syncPayload != null) {
      widget.onCommitWeighInAction!(
        updatedAthletes: nextList,
        actionType: actionType,
        syncPayload: syncPayload,
        bannerMessage: bannerMessage ?? 'Saved / Done • Weigh-In Updated',
      );
    }
  }

  void _verifyAthleteWeight({
    required Map<String, dynamic> athlete,
    required double weightKg,
  }) {
    final targetKey = _athleteKey(athlete);
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final nextList = _athletesList.map((a) {
      if (_athleteKey(a) != targetKey) return a;
      return <String, dynamic>{
        ...a,
        'measuredWeightKg': weightKg,
        'weighInStatus': 'VERIFIED',
        'weighedInAt': nowIso,
      };
    }).toList();

    final name = _athleteDisplayName(athlete);
    final weightStr = weightKg.toStringAsFixed(1);
    _emitAthletesUpdate(
      nextList,
      actionType: 'VERIFY_WEIGH_IN',
      syncPayload: {
        'eventId': widget.tournament['id'],
        'registrationId': athlete['registrationId'] ?? athlete['id'],
        'athleteId': athlete['athleteId'] ?? athlete['id'],
        'measuredWeightKg': weightKg,
        'weighInStatus': 'VERIFIED',
      },
      bannerMessage: 'Saved / Done • $name ($weightStr kg)',
    );

    CrystalToast.show(
      context,
      title: 'Weight Verified',
      message: 'Verified • $name ($weightStr kg)',
      type: CrystalToastType.success,
    );
  }

  void _recordAthleteOverweight({
    required Map<String, dynamic> athlete,
    required double weightKg,
  }) {
    final targetKey = _athleteKey(athlete);
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final nextList = _athletesList.map((a) {
      if (_athleteKey(a) != targetKey) return a;
      return <String, dynamic>{
        ...a,
        'measuredWeightKg': weightKg,
        'weighInStatus': 'OVERWEIGHT',
        'weighedInAt': nowIso,
      };
    }).toList();

    final name = _athleteDisplayName(athlete);
    final weightStr = weightKg.toStringAsFixed(1);
    _emitAthletesUpdate(
      nextList,
      actionType: 'RECORD_OVERWEIGHT',
      syncPayload: {
        'eventId': widget.tournament['id'],
        'registrationId': athlete['registrationId'] ?? athlete['id'],
        'athleteId': athlete['athleteId'] ?? athlete['id'],
        'measuredWeightKg': weightKg,
        'weighInStatus': 'OVERWEIGHT',
      },
      bannerMessage: 'Recorded Overweight • $name ($weightStr kg)',
    );

    CrystalToast.show(
      context,
      title: 'Overweight Recorded',
      message: '$name ($weightStr kg) marked not eligible for current class.',
      type: CrystalToastType.warning,
    );
  }

  void _moveDivisionAndVerify({
    required Map<String, dynamic> athlete,
    required double weightKg,
    required Map<String, String> targetDivision,
  }) {
    final newWeightLabel = (targetDivision['weightLabel'] ?? 'Open').trim();
    final newArmLabel = (targetDivision['arm'] ?? _athleteArmLabel(athlete)).trim();
    final newArmUpper = newArmLabel.toUpperCase().contains('LEFT') ? 'LEFT' : 'RIGHT';
    final newCategoryLabel =
        (targetDivision['label'] ?? '$newWeightLabel • $newArmLabel').trim();
    final targetKey = _athleteKey(athlete);
    final nowIso = DateTime.now().toUtc().toIso8601String();

    final updatedAthlete = <String, dynamic>{
      ...athlete,
      'weightClass': newWeightLabel,
      'registeredWeightLabel': newWeightLabel,
      'arm': newArmUpper,
      'armCode': newArmUpper,
      'registeredArm': newArmLabel,
      'categoryLabel': newCategoryLabel,
      'measuredWeightKg': weightKg,
      'weighInStatus': 'VERIFIED',
      'weighedInAt': nowIso,
      'reassignedFromUnmatch': true,
    };

    final nextList = _athletesList
        .map((a) => _athleteKey(a) == targetKey ? updatedAthlete : a)
        .toList();

    setState(() {
      _athletesList = nextList;
    });

    if (widget.onSwitchCategoryAndPairInMatchups != null) {
      widget.onSwitchCategoryAndPairInMatchups!(
        athlete: updatedAthlete,
        newWeightLabel: newWeightLabel,
        newArm: newArmLabel,
        newCategoryLabel: newCategoryLabel,
        autoPairInNewCategory: false,
      );
    } else {
      widget.onUpdateAthletes?.call(nextList);
    }

    final name = _athleteDisplayName(athlete);
    final weightStr = weightKg.toStringAsFixed(1);
    final compactNew = compactDivisionTag(newCategoryLabel);
    CrystalToast.show(
      context,
      title: 'Moved & Verified',
      message: 'Verified • $name ($weightStr kg) in $compactNew',
      type: CrystalToastType.success,
    );
  }

  Future<void> _openProfileQrScannerSheet() async {
    HapticFeedback.selectionClick();
    FocusManager.instance.primaryFocus?.unfocus();

    final Map<String, dynamic>? matchedAthlete =
        await showArmSphereQrScanner<Map<String, dynamic>>(
      context: context,
      title: 'Profile QR Scanner',
      subtitle: "Align the athlete's permanent Profile QR inside the frame",
      manualHint: 'ARMSPHERE-ATHLETE-QR:... or Athlete ID',
      manualButtonLabel: 'Locate Athlete for Weigh-In',
      onValidate: (raw) async {
        final cleaned = raw.trim();
        if (cleaned.isEmpty) {
          return const QrScanValidationResult<Map<String, dynamic>>.invalid(
            'Scan or enter an athlete Profile QR code.',
          );
        }
        final found = _findAthleteByQrOrId(cleaned);
        if (found == null) {
          return const QrScanValidationResult<Map<String, dynamic>>.invalid(
            'No registered athlete matched that Profile QR code.',
          );
        }
        return QrScanValidationResult<Map<String, dynamic>>.valid(found);
      },
    );

    if (matchedAthlete != null && mounted) {
      await _openWeighInBottomSheet(matchedAthlete);
    }
  }

  Future<void> _openWeighInBottomSheet(Map<String, dynamic> athlete) async {
    HapticFeedback.selectionClick();
    FocusManager.instance.primaryFocus?.unfocus();

    final currentStatus =
        (athlete['weighInStatus'] ?? 'PENDING').toString().toUpperCase();
    final existingKg = (athlete['measuredWeightKg'] as num?)?.toDouble();
    final bool isEditingExisting =
        (currentStatus == 'VERIFIED' || currentStatus == 'OVERWEIGHT') &&
            existingKg != null &&
            existingKg > 0;

    // Empty by default for pending athletes; pre-fill ONLY when editing an already-recorded athlete.
    final weightController = TextEditingController(
      text: isEditingExisting ? existingKg.toStringAsFixed(1) : '',
    );

    final name = _athleteDisplayName(athlete);
    final divisionLabel = _athleteDivisionLabel(athlete);
    final compactDiv = compactDivisionTag(divisionLabel);
    final weightLimitLabel = resolveAthleteWeightLimitLabel(athlete);
    final ceilingKg = parseWeightClassCeilingKg(weightLimitLabel);
    final bool isOpenClass = ceilingKg >= 999.0;
    final armUpper = _athleteArmUpper(athlete);
    final bool isRealDivision = _isRealTournamentDivision(athlete);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.72),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            final tokens = ArmSphereThemeTokens.of(sheetCtx);
            final rawInput = weightController.text.trim().replaceAll(',', '.');
            final parsedWeight = double.tryParse(rawInput);
            final bool hasValidWeight =
                parsedWeight != null && parsedWeight > 20 && parsedWeight < 350;
            final bool makesWeight = hasValidWeight &&
                isRealDivision &&
                (isOpenClass || parsedWeight <= ceilingKg);
            final double overByKg =
                (hasValidWeight && !isOpenClass && parsedWeight > ceilingKg)
                    ? (parsedWeight - ceilingKg)
                    : 0.0;
            final bool isOverLimit =
                hasValidWeight && (!isRealDivision || overByKg > 0.0);

            final Map<String, String>? suggestedNextDivision = isOverLimit
                ? _findBestEligibleDivisionForWeight(
                    weightKg: parsedWeight,
                    armUpper: armUpper,
                    excludeLabel: isRealDivision ? divisionLabel : null,
                  )
                : null;
            final String suggestedTag = suggestedNextDivision != null
                ? compactDivisionTag(suggestedNextDivision['label'] ?? '')
                : '';

            final bottomInset = MediaQuery.viewInsetsOf(sheetCtx).bottom;
            return Padding(
              padding: EdgeInsets.only(bottom: bottomInset),
              child: Container(
                decoration: BoxDecoration(
                  color: tokens.modalSurface,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(24)),
                  border: Border(
                    top: BorderSide(
                      color: tokens.primaryAccent.withValues(alpha: 0.45),
                      width: 1.4,
                    ),
                  ),
                ),
                child: SafeArea(
                  top: false,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(
                              color: tokens.textMuted.withValues(alpha: 0.35),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    name,
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 19,
                                      fontWeight: FontWeight.w900,
                                      color: tokens.textPrimary,
                                      height: 1.2,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: tokens.primaryAccent
                                              .withValues(alpha: 0.14),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          border: Border.all(
                                            color: tokens.primaryAccent
                                                .withValues(alpha: 0.45),
                                          ),
                                        ),
                                        child: Text(
                                          divisionLabel,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                            color: tokens.primaryAccent,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        isOpenClass
                                            ? 'Open Class — No Weight Cap'
                                            : 'Max Limit: ' +
                                                ceilingKg.toStringAsFixed(1) +
                                                ' kg',
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                          color: tokens.textSecondary,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures()
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              onPressed: () => Navigator.of(sheetCtx).pop(),
                              icon: Icon(
                                Icons.close_rounded,
                                color: tokens.textSecondary,
                              ),
                            ),
                          ],
                        ),
                        if (!isRealDivision) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  tokens.primaryAccent.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: tokens.primaryAccent
                                    .withValues(alpha: 0.45),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.info_outline_rounded,
                                  size: 16,
                                  color: tokens.primaryAccent,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Registered division is not active in this tournament. Enter scale weight to move athlete to an eligible division.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.textPrimary,
                                      height: 1.35,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 18),
                        Text(
                          'Measured Scale Weight (kg)',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.3,
                            color: tokens.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: weightController,
                          autofocus: true,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                          ],
                          onChanged: (_) => setSheetState(() {}),
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 26,
                            fontWeight: FontWeight.w900,
                            color: tokens.textPrimary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                          decoration: InputDecoration(
                            hintText: '0.0',
                            hintStyle: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              color: tokens.textMuted.withValues(alpha: 0.4),
                            ),
                            prefixIcon: Icon(
                              Icons.monitor_weight_outlined,
                              color: tokens.primaryAccent,
                              size: 24,
                            ),
                            suffixText: 'kg',
                            suffixStyle: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: tokens.textSecondary,
                            ),
                            filled: true,
                            fillColor: tokens.recessedSurface,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 16,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(
                                color: tokens.cardBorder,
                              ),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(
                                color: tokens.cardBorder,
                              ),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(
                                color: tokens.primaryAccent,
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        if (!hasValidWeight) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.recessedSurface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: tokens.cardBorder,
                              ),
                            ),
                            child: Text(
                              'Enter the official scale weight in kilograms to validate division eligibility.',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: tokens.textSecondary,
                              ),
                            ),
                          ),
                        ] else if (makesWeight) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.jadeBadgeSurface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: tokens.jadeBadgeBorder,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.check_circle_rounded,
                                  color: tokens.semanticEmerald,
                                  size: 18,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    '✓ MAKES WEIGHT — ELIGIBLE FOR ' +
                                        compactDiv.toUpperCase(),
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 0.3,
                                      color: tokens.semanticEmerald,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          SizedBox(
                            height: 50,
                            child: ElevatedButton.icon(
                              onPressed: () {
                                HapticFeedback.mediumImpact();
                                Navigator.of(sheetCtx).pop();
                                _verifyAthleteWeight(
                                  athlete: athlete,
                                  weightKg: parsedWeight,
                                );
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: tokens.semanticEmerald,
                                foregroundColor: tokens.isLight
                                    ? Colors.white
                                    : const Color(0xFF06140D),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              icon: const Icon(Icons.verified_rounded, size: 20),
                              label: const Text(
                                'Verify Weight',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ),
                        ] else ...[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  tokens.combatCrimson.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color:
                                    tokens.combatCrimson.withValues(alpha: 0.55),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.warning_amber_rounded,
                                  color: tokens.combatCrimson,
                                  size: 18,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    overByKg > 0
                                        ? '⚠ OVER LIMIT BY +' +
                                            overByKg.toStringAsFixed(1) +
                                            ' KG'
                                        : '⚠ REQUIRES ELIGIBLE TOURNAMENT DIVISION',
                                    style: TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: 0.3,
                                      color: tokens.combatCrimson,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          if (suggestedNextDivision != null) ...[
                            SizedBox(
                              height: 50,
                              child: ElevatedButton.icon(
                                onPressed: () {
                                  HapticFeedback.mediumImpact();
                                  Navigator.of(sheetCtx).pop();
                                  _moveDivisionAndVerify(
                                    athlete: athlete,
                                    weightKg: parsedWeight,
                                    targetDivision: suggestedNextDivision,
                                  );
                                },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: tokens.primaryAccent,
                                  foregroundColor: tokens.isLight
                                      ? Colors.white
                                      : const Color(0xFF0A0D14),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                icon: const Icon(Icons.swap_horiz_rounded, size: 20),
                                label: Text(
                                  'Move to $suggestedTag & Verify',
                                  style: const TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                          ],
                          SizedBox(
                            height: 46,
                            child: OutlinedButton(
                              onPressed: () {
                                HapticFeedback.mediumImpact();
                                Navigator.of(sheetCtx).pop();
                                _recordAthleteOverweight(
                                  athlete: athlete,
                                  weightKg: parsedWeight,
                                );
                              },
                              style: OutlinedButton.styleFrom(
                                foregroundColor: tokens.combatCrimson,
                                side: BorderSide(
                                  color: tokens.combatCrimson
                                      .withValues(alpha: 0.65),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                              child: const Text(
                                'Record Overweight (Not Eligible)',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    weightController.dispose();
  }

  List<Map<String, dynamic>> get _verifiedAthletes {
    final verified = _athletesList
        .where((a) =>
            (a['weighInStatus'] ?? '').toString().toUpperCase() == 'VERIFIED')
        .toList();
    verified.sort((a, b) {
      final aAt = (a['weighedInAt'] ?? '').toString();
      final bAt = (b['weighedInAt'] ?? '').toString();
      return bAt.compareTo(aAt);
    });
    return verified;
  }

  List<Map<String, dynamic>> get _searchMatches {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return const [];
    return _athletesList.where((a) {
      final name = _athleteDisplayName(a).toLowerCase();
      final div = _athleteDivisionLabel(a).toLowerCase();
      final qr = resolveAthleteQr(a).toLowerCase();
      return name.contains(q) || div.contains(q) || qr.contains(q);
    }).toList();
  }

  Widget _buildSearchResultRow(Map<String, dynamic> athlete) {
    final tokens = ArmSphereThemeTokens.of(context);
    final name = _athleteDisplayName(athlete);
    final compactDiv = compactDivisionTag(_athleteDivisionLabel(athlete));
    final status =
        (athlete['weighInStatus'] ?? 'PENDING').toString().toUpperCase();
    final measured = (athlete['measuredWeightKg'] as num?)?.toDouble();

    final Color badgeColor;
    final String badgeText;
    if (status == 'VERIFIED') {
      badgeColor = tokens.semanticEmerald;
      badgeText = measured != null
          ? '✓ ' + measured.toStringAsFixed(1) + ' kg'
          : '✓ Verified';
    } else if (status == 'OVERWEIGHT') {
      badgeColor = tokens.combatCrimson;
      badgeText = measured != null
          ? 'Overweight • ' + measured.toStringAsFixed(1) + ' kg'
          : 'Overweight';
    } else {
      badgeColor = tokens.primaryAccent;
      badgeText = 'Tap to Weigh In';
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _openWeighInBottomSheet(athlete),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: tokens.cardBorder,
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: tokens.textPrimary,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  tokens.primaryAccent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color:
                                    tokens.primaryAccent.withValues(alpha: 0.4),
                              ),
                            ),
                            child: Text(
                              compactDiv,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: tokens.primaryAccent,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: status == 'VERIFIED'
                                  ? tokens.jadeBadgeSurface
                                  : badgeColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: status == 'VERIFIED'
                                    ? tokens.jadeBadgeBorder
                                    : badgeColor.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Text(
                              badgeText,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: badgeColor,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right_rounded,
                  color: tokens.textSecondary,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildVerifiedAthleteRow(Map<String, dynamic> athlete) {
    final tokens = ArmSphereThemeTokens.of(context);
    final name = _athleteDisplayName(athlete);
    final compactDiv = compactDivisionTag(_athleteDivisionLabel(athlete));
    final measured = (athlete['measuredWeightKg'] as num?)?.toDouble();

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: tokens.cardSurface,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _openWeighInBottomSheet(athlete),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: tokens.jadeBadgeBorder,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: tokens.textPrimary,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  tokens.primaryAccent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color:
                                    tokens.primaryAccent.withValues(alpha: 0.4),
                              ),
                            ),
                            child: Text(
                              compactDiv,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: tokens.primaryAccent,
                              ),
                            ),
                          ),
                          if (measured != null && measured > 0)
                            Text(
                              measured.toStringAsFixed(1) + ' kg',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w900,
                                color: tokens.textPrimary,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ],
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.jadeBadgeSurface,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: tokens.jadeBadgeBorder,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.check_rounded,
                        size: 14,
                        color: tokens.semanticEmerald,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Verified',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: tokens.semanticEmerald,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final verified = _verifiedAthletes;
    final totalCount = _athletesList.length;
    final searchMatches = _searchMatches;
    final trimmedQuery = _searchQuery.trim();

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: ListView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(
          AppTheme.space16,
          12,
          AppTheme.space16,
          36,
        ),
        children: [
          // -----------------------------------------------------------------
          // TOOL 1: PROFILE QR SCAN CARD (CLEAN, SINGLE ACTION)
          // -----------------------------------------------------------------
          Container(
            key: const ValueKey('card4_profile_qr_scan_card'),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: tokens.cardSurface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: tokens.primaryAccent.withValues(alpha: 0.45),
                width: 1.2,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 50,
                  child: OutlinedButton.icon(
                    onPressed: _openProfileQrScannerSheet,
                    style: OutlinedButton.styleFrom(
                      backgroundColor: tokens.primaryAccent.withValues(
                        alpha: tokens.isLight ? 0.14 : 0.16,
                      ),
                      foregroundColor: tokens.textPure,
                      side: BorderSide(
                        color: tokens.primaryAccent,
                        width: 1.3,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: Icon(
                      Icons.qr_code_scanner_rounded,
                      size: 22,
                      color: tokens.primaryAccent,
                    ),
                    label: Text(
                      'Scan Profile QR Code',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.2,
                        color: tokens.textPure,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  "Scan athlete's Profile QR to weigh in",
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // -----------------------------------------------------------------
          // TOOL 2: SINGLE NAME SEARCH BAR
          // -----------------------------------------------------------------
          TextField(
            controller: _searchController,
            onChanged: (value) {
              setState(() {
                _searchQuery = value;
              });
            },
            style: TextStyle(
              color: tokens.textPrimary,
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
            ),
            decoration: InputDecoration(
              hintText: 'Search athlete by name...',
              hintStyle: TextStyle(
                color: tokens.textMuted,
                fontSize: 14,
              ),
              prefixIcon: Icon(
                Icons.search_rounded,
                color: tokens.primaryAccent,
                size: 20,
              ),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: tokens.textSecondary,
                      ),
                      onPressed: () {
                        _searchController.clear();
                        setState(() => _searchQuery = '');
                      },
                    )
                  : null,
              filled: true,
              fillColor: tokens.cardSurface,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 14,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(
                  color: tokens.cardBorder,
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(
                  color: tokens.cardBorder,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(
                  color: tokens.primaryAccent,
                  width: 1.4,
                ),
              ),
            ),
          ),

          // Live search matches (shown ONLY while operator is typing)
          if (trimmedQuery.isNotEmpty) ...[
            const SizedBox(height: 12),
            if (searchMatches.isEmpty)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 16,
                ),
                decoration: BoxDecoration(
                  color: tokens.cardSurface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: tokens.cardBorder,
                  ),
                ),
                child: Text(
                  'No registered athletes matching "$trimmedQuery".',
                  style: TextStyle(
                    fontSize: 13,
                    color: tokens.textSecondary,
                  ),
                ),
              )
            else
              ...searchMatches.map(_buildSearchResultRow),
          ],

          const SizedBox(height: 22),

          // -----------------------------------------------------------------
          // BOTTOM LIST: VERIFIED ATHLETES ONLY
          // -----------------------------------------------------------------
          Row(
            children: [
              Expanded(
                child: Text(
                  'Verified Athletes (' + verified.length.toString() + ')',
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.2,
                    color: tokens.textPrimary,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: tokens.jadeBadgeSurface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: tokens.jadeBadgeBorder,
                  ),
                ),
                child: Text(
                  verified.length.toString() +
                      ' / ' +
                      totalCount.toString() +
                      ' Verified',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: tokens.semanticEmerald,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          if (verified.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
              decoration: BoxDecoration(
                color: tokens.cardSurface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: tokens.cardBorder,
                ),
              ),
              child: Column(
                children: [
                  Icon(
                    Icons.verified_user_outlined,
                    size: 32,
                    color: tokens.textMuted.withValues(alpha: 0.7),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'No verified athletes yet. Scan a Profile QR or search by name above.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.4,
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              ),
            )
          else
            ...verified.map(_buildVerifiedAthleteRow),
        ],
      ),
    );
  }
}

// =============================================================================
// 3. SPECTATOR & VENUE ENTRANCE QR GATE CONSOLE (SCROLLABLE, CLEAN LAYOUT)
// =============================================================================
class SpectatorEntranceQrGateView extends StatefulWidget {
  final Map<String, dynamic> tournament;
  final List<Map<String, dynamic>> appliedAthletes;
  final List<Map<String, dynamic>>? spectatorPasses;
  final String autoSaveBannerText;
  final void Function({
    required bool spectatorEnabled,
    required String spectatorMode,
    required int spectatorTicketPricePkr,
    required int athleteGuestPassAllowance,
  })? onUpdateSpectatorConfig;
  final ValueChanged<List<Map<String, dynamic>>>? onUpdateSpectatorPasses;
  final ValueChanged<List<Map<String, dynamic>>>? onUpdateAthletes;
  final Future<void> Function({
    required Map<String, dynamic> updatedSpectatorConfig,
    required List<Map<String, dynamic>> updatedAthletes,
    required String actionType,
    required Map<String, dynamic> syncPayload,
    required String bannerMessage,
  })? onCommitGateAction;
  final VoidCallback onBackToHub;

  const SpectatorEntranceQrGateView({
    super.key,
    required this.tournament,
    required this.appliedAthletes,
    this.spectatorPasses,
    required this.autoSaveBannerText,
    this.onUpdateSpectatorConfig,
    this.onUpdateSpectatorPasses,
    this.onUpdateAthletes,
    this.onCommitGateAction,
    required this.onBackToHub,
  });

  @override
  State<SpectatorEntranceQrGateView> createState() =>
      _SpectatorEntranceQrGateViewState();
}

class _SpectatorEntranceQrGateViewState
    extends State<SpectatorEntranceQrGateView> {
  late bool _spectatorEnabled;
  late String _spectatorMode; // 'FREE' or 'PAID'
  late final TextEditingController _ticketPricePkrController;
  late int _athleteGuestAllowance;
  late final TextEditingController _gateScanQrController;
  late List<Map<String, dynamic>> _passes;
  late List<Map<String, dynamic>> _athletes;

  Map<String, dynamic>? _lastVerifiedGateEntry;
  String? _gateScanStatus; // 'ALLOWED' or 'NOT_FOUND'

  @override
  void initState() {
    super.initState();
    final cfg = widget.tournament['spectatorGateConfig'] is Map
        ? Map<String, dynamic>.from(
            widget.tournament['spectatorGateConfig'] as Map)
        : <String, dynamic>{};
    _spectatorEnabled = widget.tournament['spectatorEnabled'] != false;
    _spectatorMode = (cfg['spectatorAccessMode'] ??
            widget.tournament['spectatorMode'] ??
            'FREE')
        .toString()
        .toUpperCase();
    final price = (cfg['spectatorFeePkr'] as num?)?.toInt() ??
        (widget.tournament['spectatorTicketPricePkr'] as num?)?.toInt() ??
        1000;
    _ticketPricePkrController = TextEditingController(text: price.toString());
    _athleteGuestAllowance =
        (cfg['allowedGuestsPerAthlete'] as num?)?.toInt() ??
            (widget.tournament['athleteGuestPassAllowance'] as num?)?.toInt() ??
            1;
    _gateScanQrController = TextEditingController();
    _athletes = widget.appliedAthletes
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final rawPasses = widget.spectatorPasses ??
        ((cfg['spectatorPasses'] is List)
            ? (cfg['spectatorPasses'] as List)
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
            : <Map<String, dynamic>>[]);
    _passes = List<Map<String, dynamic>>.from(rawPasses);
  }

  @override
  void dispose() {
    _ticketPricePkrController.dispose();
    _gateScanQrController.dispose();
    super.dispose();
  }

  void _pushConfigUpdate({
    String actionType = 'UPDATE_SPECTATOR_GATE_CONFIG',
    String bannerMessage = 'Spectator Gate Policy Updated',
  }) {
    final price =
        int.tryParse(_ticketPricePkrController.text.trim()) ?? 1000;
    final fee = _spectatorMode == 'FREE' ? 0 : price;
    if (widget.onUpdateSpectatorConfig != null) {
      widget.onUpdateSpectatorConfig!(
        spectatorEnabled: _spectatorEnabled,
        spectatorMode: _spectatorMode,
        spectatorTicketPricePkr: fee,
        athleteGuestPassAllowance: _athleteGuestAllowance,
      );
    }
    if (widget.onCommitGateAction != null) {
      widget.onCommitGateAction!(
        updatedSpectatorConfig: {
          'spectatorEnabled': _spectatorEnabled,
          'spectatorAccessMode': _spectatorMode,
          'spectatorFeePkr': fee,
          'allowedGuestsPerAthlete': _athleteGuestAllowance,
          'spectatorPasses': _passes,
        },
        updatedAthletes: _athletes,
        actionType: actionType,
        syncPayload: {
          'eventId': widget.tournament['id'],
          'spectatorAccessMode': _spectatorMode,
          'spectatorFeePkr': fee,
          'allowedGuestsPerAthlete': _athleteGuestAllowance,
        },
        bannerMessage: bannerMessage,
      );
    }
  }

  void _verifyEntranceQr(String rawQr, {bool showToast = true}) {
    FocusManager.instance.primaryFocus?.unfocus();
    final q = rawQr.trim().toLowerCase();
    if (q.isEmpty) return;

    for (final pass in _passes) {
      final qr = (pass['qrCode'] ?? '').toString().toLowerCase();
      final name = (pass['holderName'] ?? '').toString().toLowerCase();
      if (qr == q || qr.contains(q) || name.contains(q)) {
        HapticFeedback.heavyImpact();
        final updatedPasses = _passes.map((p) {
          if (p['id'] != pass['id']) return p;
          return <String, dynamic>{
            ...p,
            'checkedInAtGate': true,
            'checkedInAt': DateTime.now().toIso8601String(),
          };
        }).toList();
        setState(() {
          _passes = updatedPasses;
          _gateScanStatus = 'ALLOWED';
          _lastVerifiedGateEntry = {
            'holderName': pass['holderName'],
            'roleBadge': pass['passType'] ?? 'SPECTATOR PASS',
            'qrCode': pass['qrCode'],
            'guestsIncluded': pass['guestsIncluded'] ?? 0,
            'feeStatus': _spectatorMode == 'FREE'
                ? 'FREE PASS'
                : 'PAID PKR ${pass['pricePaidPkr'] ?? _ticketPricePkrController.text}',
          };
        });
        if (widget.onUpdateSpectatorPasses != null) {
          widget.onUpdateSpectatorPasses!(updatedPasses);
        }
        _pushConfigUpdate(
          actionType: 'CHECK_IN_SPECTATOR_QR',
          bannerMessage: 'Spectator Pass Admitted at Gate',
        );
        if (showToast && mounted) {
          CrystalToast.show(
            context,
            title: 'VERIFIED — ALLOWED TO ENTER ✓',
            message: '${pass['holderName']} verified at Venue Gate.',
            type: CrystalToastType.success,
          );
        }
        return;
      }
    }

    final matchedAthlete =
        TournamentOfflineStore.resolveAthleteFromQrOrQuery(
      tournament: <String, dynamic>{'appliedAthletes': _athletes},
      rawInput: rawQr,
    );
    if (matchedAthlete != null) {
      HapticFeedback.heavyImpact();
      final updatedAthletes = _athletes.map((a) {
        if (a['id'] != matchedAthlete['id']) return a;
        return <String, dynamic>{
          ...a,
          'checkedInAtGate': true,
          'entranceCheckedIn': true,
          'gateCheckedInAt': DateTime.now().toIso8601String(),
        };
      }).toList();
      setState(() {
        _athletes = updatedAthletes;
        _gateScanStatus = 'ALLOWED';
        _lastVerifiedGateEntry = {
          'holderName': matchedAthlete['athleteName'],
          'roleBadge': 'COMPETING ATHLETE (${matchedAthlete['categoryLabel']})',
          'qrCode': resolveAthleteQr(matchedAthlete),
          'guestsIncluded': _athleteGuestAllowance,
          'feeStatus':
              'PROFILE QR VERIFIED • + $_athleteGuestAllowance GUEST(S)',
        };
      });
      if (widget.onUpdateAthletes != null) {
        widget.onUpdateAthletes!(updatedAthletes);
      }
      _pushConfigUpdate(
        actionType: 'CHECK_IN_ATHLETE_GATE_QR',
        bannerMessage: 'Athlete Admitted at Gate',
      );
      if (showToast && mounted) {
        CrystalToast.show(
          context,
          title: 'VERIFIED — ALLOWED TO ENTER ✓',
          message:
              'Athlete ${matchedAthlete['athleteName']} (+$_athleteGuestAllowance guest allowance) checked in.',
          type: CrystalToastType.success,
        );
      }
      return;
    }

    for (final ath in _athletes) {
      final qr = resolveAthleteQr(ath).toLowerCase();
      final name = (ath['athleteName'] ?? '').toString().toLowerCase();
      if (qr == q || qr.contains(q) || name.contains(q)) {
        HapticFeedback.heavyImpact();
        final updatedAthletes = _athletes.map((a) {
          if (a['id'] != ath['id']) return a;
          return <String, dynamic>{
            ...a,
            'checkedInAtGate': true,
            'entranceCheckedIn': true,
            'gateCheckedInAt': DateTime.now().toIso8601String(),
          };
        }).toList();
        setState(() {
          _athletes = updatedAthletes;
          _gateScanStatus = 'ALLOWED';
          _lastVerifiedGateEntry = {
            'holderName': ath['athleteName'],
            'roleBadge': 'COMPETING ATHLETE (${ath['categoryLabel']})',
            'qrCode': resolveAthleteQr(ath),
            'guestsIncluded': _athleteGuestAllowance,
            'feeStatus':
                'PROFILE QR VERIFIED • + $_athleteGuestAllowance GUEST(S)',
          };
        });
        if (widget.onUpdateAthletes != null) {
          widget.onUpdateAthletes!(updatedAthletes);
        }
        _pushConfigUpdate(
          actionType: 'CHECK_IN_ATHLETE_GATE_QR',
          bannerMessage: 'Athlete Admitted at Gate',
        );
        if (showToast && mounted) {
          CrystalToast.show(
            context,
            title: 'VERIFIED — ALLOWED TO ENTER ✓',
            message:
                'Athlete ${ath['athleteName']} (+$_athleteGuestAllowance guest allowance) checked in.',
            type: CrystalToastType.success,
          );
        }
        return;
      }
    }

    setState(() {
      _gateScanStatus = 'NOT_FOUND';
      _lastVerifiedGateEntry = null;
    });
    if (showToast && mounted) {
      CrystalToast.show(
        context,
        title: 'Profile QR Not Registered',
        message: 'No registered athlete matched "$rawQr" in this tournament.',
        type: CrystalToastType.warning,
      );
    }
  }

  Future<void> _openGateCameraScanner() async {
    FocusManager.instance.primaryFocus?.unfocus();
    HapticFeedback.selectionClick();
    final scanned = await showArmSphereRawQrScanner(
      context: context,
      title: 'Arena Gate QR Scanner',
      subtitle: 'Align athlete Profile QR or spectator pass QR inside the frame',
      manualHint: 'ARMSPHERE-ATHLETE-QR:... or Pass Code',
      manualButtonLabel: 'Verify at Gate',
    );
    if (scanned != null && scanned.trim().isNotEmpty && mounted) {
      _gateScanQrController.text = scanned.trim();
      _verifyEntranceQr(scanned.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final checkedInAthletes = _athletes
        .where((a) =>
            a['checkedInAtGate'] == true || a['entranceCheckedIn'] == true)
        .length;
    final checkedInSpectators =
        _passes.where((p) => p['checkedInAtGate'] == true).length;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: ListView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(
          AppTheme.space16,
          8,
          AppTheme.space16,
          120,
        ),
        children: [
          // 1. Top Ringside QR Scanner Console (Venue Gate)
          Container(
            key: const ValueKey('venue_entrance_qr_scanner_card'),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: tokens.cardSurface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: tokens.jadeBadgeBorder,
                width: 1.3,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: tokens.jadeBadgeSurface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: tokens.semanticEmerald,
                          width: 1.2,
                        ),
                      ),
                      child: Icon(
                        Icons.qr_code_scanner_rounded,
                        color: tokens.semanticEmerald,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'ARENA GATE QR VERIFICATION',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontWeight: FontWeight.w900,
                              fontSize: 12.5,
                              color: tokens.semanticEmerald,
                              letterSpacing: 0.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$checkedInAthletes Athletes Checked In • $checkedInSpectators Spectators Entered',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: tokens.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 46,
                  child: OutlinedButton.icon(
                    key: const ValueKey('venue_entrance_open_camera_button'),
                    onPressed: _openGateCameraScanner,
                    style: OutlinedButton.styleFrom(
                      backgroundColor: tokens.primaryAccent.withValues(
                        alpha: tokens.isLight ? 0.14 : 0.16,
                      ),
                      foregroundColor: tokens.textPure,
                      side: BorderSide(
                        color: tokens.primaryAccent,
                        width: 1.2,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: Icon(
                      Icons.qr_code_scanner_rounded,
                      size: 19,
                      color: tokens.primaryAccent,
                    ),
                    label: Text(
                      'OPEN CAMERA QR SCANNER',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontWeight: FontWeight.w900,
                        fontSize: 12.5,
                        color: tokens.textPure,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('venue_entrance_qr_input'),
                  controller: _gateScanQrController,
                  onTapOutside: (_) =>
                      FocusManager.instance.primaryFocus?.unfocus(),
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: tokens.recessedSurface,
                    labelText: 'Athlete Profile QR Code or Name',
                    hintText: 'Or paste Profile QR Code / Athlete Name...',
                    prefixIcon: Icon(
                      Icons.qr_code_2_rounded,
                      size: 18,
                      color: tokens.semanticEmerald,
                    ),
                    suffixIcon: _gateScanQrController.text.isNotEmpty
                        ? IconButton(
                            onPressed: () {
                              setState(() => _gateScanQrController.clear());
                              FocusManager.instance.primaryFocus?.unfocus();
                            },
                            icon: const Icon(Icons.clear_rounded, size: 16),
                          )
                        : null,
                  ),
                  onSubmitted: (v) => _verifyEntranceQr(v),
                ),
                const SizedBox(height: 10),
                GestureDetector(
                  key: const ValueKey('venue_entrance_scan_submit_button'),
                  onTap: () {
                    final typed = _gateScanQrController.text.trim();
                    if (typed.isEmpty) {
                      _openGateCameraScanner();
                    } else {
                      _verifyEntranceQr(typed);
                    }
                  },
                  child: Container(
                    height: 44,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          tokens.jadeBadgeSurface,
                          tokens.denseCardSurface,
                        ],
                      ),
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: tokens.semanticEmerald,
                        width: 1.3,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.verified_user_rounded,
                          size: 16,
                          color: tokens.semanticEmerald,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'VERIFY PROFILE QR AT GATE',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.w900,
                            fontSize: 12,
                            color: tokens.semanticEmerald,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_gateScanStatus == 'ALLOWED' &&
                    _lastVerifiedGateEntry != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    key: const ValueKey(
                        'venue_entrance_verified_allowed_banner'),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: tokens.jadeBadgeSurface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: tokens.semanticEmerald,
                        width: 1.3,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.verified_rounded,
                          color: tokens.semanticEmerald,
                          size: 26,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'VERIFIED — ALLOWED TO ENTER ✓',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 13,
                                  color: tokens.semanticEmerald,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${_lastVerifiedGateEntry!['holderName']} • ${_lastVerifiedGateEntry!['roleBadge']}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                  color: tokens.textPrimary,
                                ),
                              ),
                              Text(
                                '${_lastVerifiedGateEntry!['feeStatus']} • QR: ${_lastVerifiedGateEntry!['qrCode']}',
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
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 2. Compact Spectator Policy & Guest Allowance Controls
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: tokens.cardSurface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: tokens.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'SPECTATOR & ATHLETE GUEST PASS POLICY',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w900,
                          fontSize: 11.5,
                          color: tokens.primaryAccent,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                    Switch.adaptive(
                      value: _spectatorEnabled,
                      activeColor: tokens.semanticEmerald,
                      onChanged: (v) {
                        FocusManager.instance.primaryFocus?.unfocus();
                        setState(() => _spectatorEnabled = v);
                        _pushConfigUpdate();
                      },
                    ),
                  ],
                ),
                if (_spectatorEnabled) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          key: const ValueKey('spectator_mode_free_chip'),
                          selected: _spectatorMode == 'FREE',
                          selectedColor:
                              tokens.semanticEmerald.withValues(alpha: 0.22),
                          label: const Text(
                            'Free Spectating',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          onSelected: (_) {
                            FocusManager.instance.primaryFocus?.unfocus();
                            setState(() => _spectatorMode = 'FREE');
                            _pushConfigUpdate();
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          key: const ValueKey('spectator_mode_paid_chip'),
                          selected: _spectatorMode == 'PAID',
                          selectedColor:
                              tokens.primaryAccent.withValues(alpha: 0.22),
                          label: const Text(
                            'Paid Ticket (PKR)',
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          onSelected: (_) {
                            FocusManager.instance.primaryFocus?.unfocus();
                            setState(() => _spectatorMode = 'PAID');
                            _pushConfigUpdate();
                          },
                        ),
                      ),
                    ],
                  ),
                  if (_spectatorMode == 'PAID') ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: _ticketPricePkrController,
                      keyboardType: TextInputType.number,
                      onTapOutside: (_) =>
                          FocusManager.instance.primaryFocus?.unfocus(),
                      onChanged: (_) => _pushConfigUpdate(),
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                      decoration: const InputDecoration(
                        isDense: true,
                        labelText: 'Spectator Pass Price (PKR)',
                        prefixText: 'PKR ',
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Guests per Competing Athlete',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: tokens.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final count in [0, 1, 2, 3])
                            ChoiceChip(
                              key: ValueKey('athlete_guest_allowance_$count'),
                              selected: _athleteGuestAllowance == count,
                              selectedColor:
                                  tokens.primaryAccent.withValues(alpha: 0.25),
                              label: Text(
                                '$count',
                                style: const TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 11.5,
                                ),
                              ),
                              onSelected: (_) {
                                FocusManager.instance.primaryFocus?.unfocus();
                                setState(() => _athleteGuestAllowance = count);
                                _pushConfigUpdate();
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),

          // 3. Quick-Tap Gate Pass Roster
          for (final pass in _passes)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: tokens.cardSurface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: pass['checkedInAtGate'] == true
                      ? tokens.jadeBadgeBorder
                      : tokens.cardBorder,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (pass['holderName'] ?? 'Spectator').toString(),
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                            color: tokens.textPrimary,
                          ),
                        ),
                        Text(
                          '${pass['passType']} • ${pass['qrCode']}',
                          style: TextStyle(
                            fontSize: 11,
                            color: tokens.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () =>
                        _verifyEntranceQr((pass['qrCode'] ?? '').toString()),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: pass['checkedInAtGate'] == true
                            ? tokens.jadeBadgeSurface
                            : tokens.recessedSurface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: tokens.semanticEmerald),
                      ),
                      child: Text(
                        pass['checkedInAtGate'] == true
                            ? 'ENTERED ✓'
                            : 'SCAN IN',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w900,
                          fontSize: 10.5,
                          color: tokens.semanticEmerald,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
