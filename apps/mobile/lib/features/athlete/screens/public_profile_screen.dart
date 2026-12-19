import 'dart:ui' show FontFeature;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/widgets/armsphere_image.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/display_formatters.dart';
import '../../../core/utils/match_result_semantics.dart';
import '../../../core/widgets/elevated_action_card.dart';
import '../../../core/widgets/status_chip.dart';
import '../../../core/widgets/tactile_press_wrapper.dart';
import '../../../core/providers/athlete_provider.dart';
import '../../../core/providers/state_providers.dart'
    show athleteRepositoryProvider;
import '../../../core/providers/social_provider.dart';
import '../../../core/providers/messaging_provider.dart';
import '../../../core/providers/visual_preferences_provider.dart';
import '../../../core/widgets/crystal_glass_nav_controls.dart';
import '../../../core/widgets/crystal_slash_painter.dart';
import '../../../core/widgets/crystal_stage_scaffold.dart';
import '../../../core/widgets/mythic_backdrop_scaffold.dart';
import '../../../core/widgets/mythic_fighter_avatar.dart';
import '../../../core/widgets/mythic_typography.dart';
import '../../../core/widgets/skeleton_placeholder.dart';
import '../../auth/providers/auth_provider.dart';
import '../../../core/api/repositories.dart';
import '../../../core/widgets/crystal_toast.dart';
import '../../../core/widgets/championship_name_marquee.dart';
import '../models/physical_biometrics.dart';
import '../../verification/widgets/verification_status_widgets.dart';
import '../../sharing/models/share_card_models.dart';
import '../../sharing/widgets/share_card_preview_sheet.dart';
import '../../sharing/widgets/shareable_fighter_card_widget.dart';
import 'athlete_screens.dart' show ArmSwitchEloCard;

class PublicAthleteProfileScreen extends ConsumerWidget {
  final String athleteId;

  const PublicAthleteProfileScreen({super.key, required this.athleteId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final authState = ref.watch(authProvider);

    // Own profile id (athlete_profiles.id or userId) decides whether to hide Follow.
    final myProfile = ref.watch(athleteProfileProvider).value;
    final myProfileId = myProfile?['id']?.toString();
    final myUserId = myProfile?['userId']?.toString() ??
        authState.userProfile?['id']?.toString();
    final isInvalidOrSelf = athleteId.isEmpty ||
        athleteId == '_' ||
        athleteId == 'self' ||
        athleteId == 'me';
    final effectiveAthleteId = isInvalidOrSelf
        ? (myProfileId ?? myUserId ?? '')
        : athleteId;

    final isSelf = isInvalidOrSelf ||
        (myProfileId != null && myProfileId == athleteId) ||
        (myUserId != null && myUserId == athleteId);

    final profileAsync = isInvalidOrSelf && myProfile != null
        ? AsyncValue.data(myProfile)
        : ref.watch(publicAthleteProfileProvider(
            effectiveAthleteId.isNotEmpty ? effectiveAthleteId : (myProfileId ?? 'me')));
    final followAsync = isSelf
        ? const AsyncValue.data(false)
        : (effectiveAthleteId.isNotEmpty
            ? ref.watch(followStatusProvider(effectiveAthleteId))
            : const AsyncValue.data(false));
    final followersAsync = isSelf && myProfileId == null
        ? const AsyncValue.data(<Map<String, dynamic>>[])
        : (effectiveAthleteId.isNotEmpty
            ? ref.watch(followersProvider(effectiveAthleteId))
            : const AsyncValue.data(<Map<String, dynamic>>[]));
    final followingAsync = isSelf && myProfileId == null
        ? const AsyncValue.data(<Map<String, dynamic>>[])
        : (effectiveAthleteId.isNotEmpty
            ? ref.watch(followingProvider(effectiveAthleteId))
            : const AsyncValue.data(<Map<String, dynamic>>[]));
    final canViewTrainingLog = isSelf ||
        authState.hasAnyRole(const [
          'SYSTEM_ADMIN',
          'NATIONAL_DIRECTOR',
          'PROVINCIAL_DIRECTOR',
        ]);

    final tokens = ArmSphereThemeTokens.of(context);

    return MythicBackdropScaffold(
      visualSlot: ArmSphereVisualSlot.passportSanctum,
      enableEmberVignette: true,
      extendBodyBehindAppBar: true,
      appBar: MythicAppBar(
        leading: const CrystalBackButton(),
        title: 'Athlete Dossier',
        actions: [
          if (profileAsync.valueOrNull != null)
            CrystalIconPillButton(
              key: const ValueKey<String>('public_profile_share_card_btn'),
              icon: Icons.ios_share_rounded,
              iconColor: tokens.primaryAccent,
              tooltip: 'Share Fighter Card',
              onPressed: () {
                HapticFeedback.selectionClick();
                final p = profileAsync.valueOrNull!;
                final cardData = ShareableFighterCardData.fromProfile(p);
                final publicUrl = PublicShareLinkConfig.active
                    .buildAthleteProfileUrl(cardData.publicAthleteId);
                ShareCardPreviewSheet.show(
                  context: context,
                  sheetTitle: 'SHARE FIGHTER CARD',
                  fileBaseName: 'armsphere_fighter_${cardData.handle}',
                  shareCaption:
                      '${cardData.displayName} (${cardData.handle}) on ArmSphere',
                  copyableUrl: publicUrl,
                  fallbackCopyLabel: 'Copy Handle',
                  fallbackCopyText: cardData.handle,
                  cardBuilder: (style) => ShareableFighterCardWidget(
                    data: cardData,
                    style: style,
                  ),
                );
              },
            ),
          const CrystalHomeButton(),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: CrystalVaporDissolve(
          bottomMargin: 12.0,
              child: profileAsync.when(
                loading: () => const CrystalScreenLoadingView(
                  itemCount: 4,
                  cardHeight: 112,
                ),
                error: (err, _) => Center(
                  child: Padding(
                    padding: const EdgeInsets.all(AppTheme.space24),
                    child: ElevatedActionCard(
                      padding: const EdgeInsets.all(AppTheme.space24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.person_off_outlined, size: 44, color: AppTheme.error),
                          const SizedBox(height: AppTheme.space12),
                          Text('Profile unavailable', style: theme.textTheme.titleSmall),
                          const SizedBox(height: AppTheme.space6),
                          Text(
                            '$err',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                          ),
                          const SizedBox(height: AppTheme.space16),
                          ElevatedButton(
                            onPressed: () {
                              HapticFeedback.lightImpact();
                              ref.invalidate(athleteProfileProvider);
                              if (effectiveAthleteId.isNotEmpty) {
                                ref.invalidate(publicAthleteProfileProvider(effectiveAthleteId));
                              }
                            },
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                data: (p) {
                  final displayName = (p['displayName']?.toString().isNotEmpty ?? false)
                      ? p['displayName'].toString()
                      : 'Athlete';
                  final photo = p['profilePhoto']?.toString() ?? '';
                  final location = [
                    p['city']?.toString(),
                    p['province']?.toString(),
                  ].where((v) => v != null && v.isNotEmpty).join(', ');
                  final weightClass = p['weightClass']?.toString();
                  final dominantArm = p['dominantArm']?.toString();
                  final clubName = p['club'] is Map ? p['club']['name']?.toString() : null;
                  final bio = p['biography']?.toString();
                  final unitSystem = ref.watch(measurementUnitProvider);
                  final bioRecord = PhysicalBiometricsRecord.fromProfileMap(p);
                  final latestWeighIn = OfficialWeighInRecord.tryFromDynamic(
                    p['latestOfficialWeighIn'],
                  );
                  final rawWeightVal = (p['weight'] ?? p['weightKg']);
                  final rawHeightVal = (p['height'] ?? p['heightCm']);
                  final rawReachVal = (p['reach'] ?? p['reachCm']);
                  final double? weightKg = rawWeightVal is num
                      ? (rawWeightVal.toDouble() > 0 ? rawWeightVal.toDouble() : null)
                      : double.tryParse(rawWeightVal?.toString() ?? '');
                  final double? heightCm = rawHeightVal is num
                      ? (rawHeightVal.toDouble() > 0 ? rawHeightVal.toDouble() : null)
                      : double.tryParse(rawHeightVal?.toString() ?? '');
                  final double? reachCm = rawReachVal is num
                      ? (rawReachVal.toDouble() > 0 ? rawReachVal.toDouble() : null)
                      : double.tryParse(rawReachVal?.toString() ?? '');
                  final canOfficialVerifyTape = !isSelf &&
                      authState.hasAnyRole(const [
                        'REFEREE',
                        'TOURNAMENT_OPERATOR',
                        'PROVINCIAL_DIRECTOR',
                        'NATIONAL_DIRECTOR',
                        'SYSTEM_ADMIN',
                      ]);

                  final followersCount = followersAsync.value?.length ??
                      (p['followersCount'] as num?)?.toInt() ??
                      0;
                  final followingCount = followingAsync.value?.length ??
                      (p['followingCount'] as num?)?.toInt() ??
                      0;
                  final resolvedProfileId = p['id']?.toString() ?? athleteId;
                  final matchesAsync = ref.watch(athleteMatchesProvider(resolvedProfileId));

                  return SingleChildScrollView(
                    key: PageStorageKey<String>(
                        'public_profile_scroll_$resolvedProfileId'),
                    padding: const EdgeInsets.fromLTRB(
                      AppTheme.space16,
                      12,
                      AppTheme.space16,
                      36,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Header with 2px Role-Coded Avatar Ring crowned by the hanging 24k gold medals
                        Center(
                          child: Column(
                            children: [
                              const SizedBox(height: 36),
                              MythicFighterAvatar(
                                imageUrl: photo.isNotEmpty ? photo : null,
                                initial: displayName,
                                size: 104,
                                padding: const EdgeInsets.all(3),
                                borderColor: tokens.primaryAccent,
                                borderWidth: 1.5,
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.65),
                                    blurRadius: 20,
                                    spreadRadius: 2,
                                  ),
                                  BoxShadow(
                                    color: tokens.primaryAccent
                                        .withValues(alpha: 0.16),
                                    blurRadius: 16,
                                    spreadRadius: 1,
                                  ),
                                ],
                                semanticLabel:
                                    'Athlete profile photo for $displayName',
                              ),
                              const SizedBox(height: AppTheme.space16),
                              StaticSafeNameText(
                                displayName,
                                maxLines: 2,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 22,
                                  color: tokens.textPrimary,
                                ),
                              ),
                      const SizedBox(height: AppTheme.space6),
                      AthleteVerificationBadge.fromStatus(
                        profileMap: p,
                        isSelf: isSelf,
                        onTap: isSelf
                            ? () {
                                HapticFeedback.selectionClick();
                                context.push('/verification');
                              }
                            : null,
                      ),
                      if (weightClass != null && weightClass.isNotEmpty) ...[
                        const SizedBox(height: AppTheme.space6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            ArmSphereImage(
                              assetPath: _getDivisionBadge(null, weightClass),
                              width: 18,
                              height: 18,
                              semanticLabel: '$weightClass division badge',
                            ),
                            const SizedBox(width: AppTheme.space6),
                            Text(
                              weightClass.toUpperCase(),
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.goldPrimary,
                                letterSpacing: 1.0,
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (location.isNotEmpty) ...[
                        const SizedBox(height: AppTheme.space4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.location_on_outlined, size: 14, color: AppTheme.textMuted),
                            const SizedBox(width: AppTheme.space4),
                            Flexible(
                              child: Text(
                                location,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 13, color: AppTheme.textSecondary),
                              ),
                            ),
                          ],
                        ),
                      ],
                      if (clubName != null && clubName.isNotEmpty) ...[
                        const SizedBox(height: AppTheme.space6),
                        StatusChip(
                          label: clubName.toUpperCase(),
                          type: StatusType.info,
                        ),
                      ],
                      const SizedBox(height: AppTheme.space16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          TactilePressWrapper(
                            onTap: () {
                              HapticFeedback.lightImpact();
                              context.push('/athlete/$athleteId/followers');
                            },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppTheme.space16,
                                  vertical: AppTheme.space8,
                                ),
                                decoration: BoxDecoration(
                                  color:
                                      tokens.cardSurface.withValues(alpha: 0.55),
                                  borderRadius: BorderRadius.circular(
                                      AppTheme.radiusSmall),
                                  border: Border.all(
                                      color: tokens.cardBorder, width: 1.0),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    TabularMetricText(
                                      '$followersCount',
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 15,
                                        color: tokens.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      'FOLLOWERS',
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: tokens.textMuted,
                                        letterSpacing: 1.0,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: AppTheme.space12),
                            TactilePressWrapper(
                              onTap: () {
                                HapticFeedback.lightImpact();
                                context.push('/athlete/$athleteId/following');
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppTheme.space16,
                                  vertical: AppTheme.space8,
                                ),
                                decoration: BoxDecoration(
                                  color:
                                      tokens.cardSurface.withValues(alpha: 0.55),
                                  borderRadius: BorderRadius.circular(
                                      AppTheme.radiusSmall),
                                  border: Border.all(
                                      color: tokens.cardBorder, width: 1.0),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    TabularMetricText(
                                      '$followingCount',
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 15,
                                        color: tokens.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      'FOLLOWING',
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: tokens.textMuted,
                                        letterSpacing: 1.0,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppTheme.space20),

                // Social & Combat Action buttons
                if (!isSelf) ...[
                  Row(
                    children: [
                      Expanded(
                        child: followAsync.when(
                          loading: () => const SizedBox(
                            height: 48,
                            child: ElevatedButton(
                              onPressed: null,
                              child: SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                            ),
                          ),
                          error: (_, __) => SizedBox(
                            height: 48,
                            child: ElevatedButton(
                              onPressed: () {
                                HapticFeedback.lightImpact();
                                ref.invalidate(followStatusProvider(athleteId));
                              },
                              child: const Text('Follow'),
                            ),
                          ),
                          data: (isFollowing) => SizedBox(
                            height: 48,
                            child: ElevatedButton(
                              onPressed: () async {
                                HapticFeedback.lightImpact();
                                try {
                                  final notifier = ref.read(
                                      followStatusProvider(athleteId).notifier);
                                  if (isFollowing) {
                                    await notifier.unfollow();
                                  } else {
                                    await notifier.follow();
                                  }
                                } catch (_) {
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      CrystalSnackBar(
                                        content: Text('Could not update follow status'),
                                        backgroundColor: AppTheme.error,
                                        behavior: SnackBarBehavior.floating,
                                      ),
                                    );
                                  }
                                }
                              },
                              child: Text(isFollowing ? 'Unfollow' : 'Follow'),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: AppTheme.space12),
                      Expanded(
                        child: SizedBox(
                          height: 48,
                          child: OutlinedButton.icon(
                            icon: const Icon(Icons.chat_outlined, size: 18),
                            label: const Text('Message'),
                            onPressed: () {
                              HapticFeedback.lightImpact();
                              _startConversation(context, ref, p);
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppTheme.space12),
                  SizedBox(
                    height: 48,
                    child: OutlinedButton.icon(
                      icon: const Icon(
                        Icons.compare_arrows_rounded,
                        size: 18,
                        color: AppTheme.goldPrimary,
                      ),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(
                          color: AppTheme.goldPrimary.withValues(alpha: 0.45),
                        ),
                      ),
                      label: const Text(
                        'TALE OF THE TAPE (COMPARE)',
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                          letterSpacing: 1.0,
                          color: AppTheme.goldPrimary,
                        ),
                      ),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        final query = myProfileId != null && myProfileId.isNotEmpty
                            ? 'athleteId1=$myProfileId&athleteId2=$athleteId'
                            : 'athleteId2=$athleteId';
                        context.push('/matches/head-to-head?$query');
                      },
                    ),
                  ),
                  const SizedBox(height: AppTheme.space24),
                ],

                // Dual-Arm ELO Switch Card
                ArmSwitchEloCard(profileData: p),
                const SizedBox(height: AppTheme.space24),

                // Specs — Biometrics & Specifications Horizontal Telemetry Carousel
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'BIOMETRICS & SPECIFICATIONS',
                        style: theme.textTheme.labelMedium?.copyWith(
                          letterSpacing: 1.2,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.textSecondary,
                        ),
                      ),
                    ),
                    if (canOfficialVerifyTape)
                      TextButton.icon(
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          _showOfficialVerifyTapeSheet(
                            context,
                            ref,
                            resolvedProfileId,
                            displayName,
                            bioRecord,
                          );
                        },
                        icon: const Icon(
                          Icons.verified_user_outlined,
                          size: 14,
                          color: AppTheme.emerald,
                        ),
                        label: const Text(
                          'VERIFY TAPE',
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.7,
                            color: AppTheme.emerald,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: AppTheme.space10),
                BiometricsHorizontalCarousel(
                  profile: p,
                  unitSystem: unitSystem,
                ),
                const SizedBox(height: AppTheme.space12),
                ElevatedActionCard(
                  padding: const EdgeInsets.all(AppTheme.space16),
                  child: Column(
                    children: [
                      _SpecRow(
                        label: 'Measurement Trust Status',
                        value: bioRecord.isOfficiallyVerified
                            ? (bioRecord.verifiedByName != null &&
                                    bioRecord.verifiedByName!.isNotEmpty
                                ? 'Officially Verified (${bioRecord.verifiedByName})'
                                : 'Officially Verified')
                            : 'Self-Reported',
                        isHighlighted: bioRecord.isOfficiallyVerified,
                      ),
                      const Divider(height: 20, color: Color(0x22FFFFFF)),
                      _SpecRow(
                        label: 'Weight Category',
                        value: (weightClass == null || weightClass.isEmpty) ? '—' : weightClass,
                      ),
                      const Divider(height: 20, color: Color(0x22FFFFFF)),
                      _SpecRow(
                        label: 'Dominant Arm',
                        value: (dominantArm == null || dominantArm.isEmpty)
                            ? '—'
                            : (dominantArm == 'LEFT'
                                ? 'Left Arm'
                                : (dominantArm == 'AMBIDEXTROUS'
                                    ? 'Ambidextrous'
                                    : 'Right Arm')),
                      ),
                      const Divider(height: 20, color: Color(0x22FFFFFF)),
                      _SpecRow(
                        label: 'Competition Body Weight',
                        value: PhysicalUnitConverter.formatWeight(
                          weightKg,
                          unitSystem,
                          unavailableLabel: 'Not set',
                        ),
                        isTabular: true,
                      ),
                      const Divider(height: 20, color: Color(0x22FFFFFF)),
                      _SpecRow(
                        label: 'Standing Height / Reach',
                        value: (heightCm != null || reachCm != null)
                            ? '${PhysicalUnitConverter.formatLength(heightCm, unitSystem, unavailableLabel: 'Not set')} / ${PhysicalUnitConverter.formatLength(reachCm, unitSystem, unavailableLabel: 'Not set')}'
                            : 'Not set',
                        isTabular: true,
                      ),
                      const Divider(height: 20, color: Color(0x22FFFFFF)),
                      _SpecRow(
                        label: 'Forearm Circumference',
                        value: PhysicalUnitConverter.formatLength(
                          bioRecord.forearmCircumference,
                          unitSystem,
                          unavailableLabel: 'Not set',
                        ),
                        isHighlighted: bioRecord.forearmCircumference != null,
                        isTabular: true,
                      ),
                      const Divider(height: 20, color: Color(0x22FFFFFF)),
                      _SpecRow(
                        label: 'Bicep Circumference',
                        value: PhysicalUnitConverter.formatLength(
                          bioRecord.bicepCircumference,
                          unitSystem,
                          unavailableLabel: 'Not set',
                        ),
                        isHighlighted: bioRecord.bicepCircumference != null,
                        isTabular: true,
                      ),
                      const Divider(height: 20, color: Color(0x22FFFFFF)),
                      _SpecRow(
                        label: 'Hand Length',
                        value: PhysicalUnitConverter.formatLength(
                          bioRecord.handLength,
                          unitSystem,
                          unavailableLabel: 'Not set',
                        ),
                        isHighlighted: bioRecord.handLength != null,
                        isTabular: true,
                      ),
                      const Divider(height: 20, color: Color(0x22FFFFFF)),
                      _SpecRow(
                        label: 'Hand Width',
                        value: PhysicalUnitConverter.formatLength(
                          bioRecord.handWidth,
                          unitSystem,
                          unavailableLabel: 'Not set',
                        ),
                        isHighlighted: bioRecord.handWidth != null,
                        isTabular: true,
                      ),
                      const Divider(height: 20, color: Color(0x22FFFFFF)),
                      _SpecRow(
                        label: 'Palm Length',
                        value: PhysicalUnitConverter.formatLength(
                          bioRecord.palmLength,
                          unitSystem,
                          unavailableLabel: 'Not set',
                        ),
                        isHighlighted: bioRecord.palmLength != null,
                        isTabular: true,
                      ),
                      const Divider(height: 20, color: Color(0x22FFFFFF)),
                      _SpecRow(
                        label: 'Arm Span',
                        value: PhysicalUnitConverter.formatLength(
                          bioRecord.armSpan,
                          unitSystem,
                          unavailableLabel: 'Not set',
                        ),
                        isHighlighted: bioRecord.armSpan != null,
                        isTabular: true,
                      ),
                      if (latestWeighIn != null) ...[
                        const Divider(height: 20, color: Color(0x22FFFFFF)),
                        _SpecRow(
                          label: 'Latest Event Official Weigh-In',
                          value: '${PhysicalUnitConverter.formatWeight(latestWeighIn.weightKg, unitSystem)}'
                              '${latestWeighIn.eventTitle != null ? ' (${latestWeighIn.eventTitle})' : ''}',
                          isHighlighted: true,
                          isTabular: true,
                        ),
                      ],
                    ],
                  ),
                ),

                const SizedBox(height: AppTheme.space24),
                if (p['refereeCertifications'] is List &&
                    (p['refereeCertifications'] as List).isNotEmpty) ...[
                  Text(
                    'REFEREE CERTIFICATIONS',
                    style: theme.textTheme.labelMedium?.copyWith(
                      letterSpacing: 1.2,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppTheme.space10),
                  ...(p['refereeCertifications'] as List)
                      .whereType<Map>()
                      .map((raw) {
                    final cert = Map<String, dynamic>.from(raw);
                    final level = (cert['certificationLevel'] ?? 'Certified Referee')
                        .toString();
                    final issuer = ArmSphereFormatters.formatOrganizationName(
                      (cert['issuingOrganizationName'] ?? cert['issuingBody'])
                          ?.toString(),
                      fallback: 'ArmSphere Verified Organization',
                    );
                    final status =
                        (cert['status'] ?? 'ACTIVE').toString().toUpperCase();
                    final issuedRaw = cert['issuedAt']?.toString();
                    final issuedDate = (issuedRaw != null &&
                            issuedRaw.isNotEmpty &&
                            issuedRaw != 'null')
                        ? issuedRaw.split('T').first
                        : null;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: AppTheme.space10),
                      child: ElevatedActionCard(
                        padding: const EdgeInsets.all(AppTheme.space14),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.verified_rounded,
                              color: AppTheme.goldPrimary,
                              size: 22,
                            ),
                            const SizedBox(width: AppTheme.space12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    level,
                                    style: const TextStyle(
                                      fontFamily: AppTheme.fontDisplay,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14,
                                      color: AppTheme.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Issued by: $issuer',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.goldPrimary,
                                    ),
                                  ),
                                  if (issuedDate != null) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      'Issued $issuedDate',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: AppTheme.textMuted,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            StatusChip(
                              label: status,
                              type: status == 'ACTIVE'
                                  ? StatusType.success
                                  : StatusType.error,
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                  const SizedBox(height: AppTheme.space14),
                ],
                Text(
                  'ATHLETE DOSSIER & RECORDS',
                  style: theme.textTheme.labelMedium?.copyWith(
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: AppTheme.space10),
                if (canViewTrainingLog) ...[
                  ElevatedActionCard(
                    onTap: () {
                      HapticFeedback.lightImpact();
                      context.push('/athlete/$athleteId/training-log');
                    },
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppTheme.space16,
                      vertical: AppTheme.space14,
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.fitness_center, color: AppTheme.goldPrimary),
                        SizedBox(width: AppTheme.space12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Training Log & Personal Records',
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                  color: AppTheme.textPrimary,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'Verified gym lifts, table sessions & peak PRs',
                                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                              ),
                            ],
                          ),
                        ),
                        Icon(Icons.chevron_right, color: AppTheme.textMuted),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppTheme.space10),
                ],
                ElevatedActionCard(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    context.push(
                      '/athlete/achievements?athleteId=$athleteId',
                      extra: athleteId,
                    );
                  },
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppTheme.space16,
                    vertical: AppTheme.space14,
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.workspace_premium, color: AppTheme.goldPrimary),
                      SizedBox(width: AppTheme.space12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Athletic Honors & Medals',
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                                color: AppTheme.textPrimary,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Official championship medals and career milestones',
                              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right, color: AppTheme.textMuted),
                    ],
                  ),
                ),

                const SizedBox(height: AppTheme.space24),
                Text(
                  'OFFICIAL MATCH HISTORY',
                  style: theme.textTheme.labelMedium?.copyWith(
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: AppTheme.space10),
                matchesAsync.when(
                  loading: () => const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppTheme.goldPrimary,
                        ),
                      ),
                    ),
                  ),
                  error: (err, _) => ElevatedActionCard(
                    padding: const EdgeInsets.all(AppTheme.space16),
                    child: Text(
                      'Match history unavailable: $err',
                      style: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
                    ),
                  ),
                  data: (matches) {
                    if (matches.isEmpty) {
                      return ElevatedActionCard(
                        padding: const EdgeInsets.all(AppTheme.space16),
                        child: Row(
                          children: const [
                            Icon(Icons.sports_kabaddi_outlined, color: AppTheme.textMuted, size: 20),
                            SizedBox(width: AppTheme.space12),
                            Expanded(
                              child: Text(
                                'No verified sanctioned bouts recorded yet.',
                                style: TextStyle(fontSize: 13, color: AppTheme.textSecondary),
                              ),
                            ),
                          ],
                        ),
                      );
                    }
                    return Column(
                      children: [
                        for (int idx = 0; idx < matches.length; idx++) ...[
                          if (idx > 0) const SizedBox(height: AppTheme.space8),
                          Builder(
                            builder: (ctx) {
                              final m = matches[idx];
                              final challengerId = m['challengerId']?.toString() ?? m['athleteAId']?.toString() ?? '';
                              final isChallenger = challengerId == resolvedProfileId || challengerId == athleteId;
                              final winnerId = m['winnerId']?.toString() ?? '';
                              final isWin = winnerId.isNotEmpty &&
                                  (winnerId == resolvedProfileId || winnerId == athleteId);
                              final opponentName = isChallenger
                                  ? (m['opponentName'] ?? m['athleteBName'] ?? 'Opponent').toString()
                                  : (m['challengerName'] ?? m['athleteAName'] ?? 'Challenger').toString();
                              final armLabel = (m['arm'] ?? 'RIGHT').toString().toUpperCase();
                              final formattedScore = MatchResultSemanticsHelper
                                  .formatAthletePerspectiveScore(
                                m,
                                isChallenger: isChallenger,
                              );
                              final rawDelta = m['eloDelta'];
                              final int? eloDeltaVal = rawDelta is num
                                  ? rawDelta.toInt()
                                  : int.tryParse(rawDelta?.toString() ?? '');
                              final String? eloDeltaLabel = eloDeltaVal != null
                                  ? '${eloDeltaVal >= 0 ? '+' : ''}$eloDeltaVal ELO'
                                  : null;

                              return ElevatedActionCard(
                                slashVariant: CrystalSlashVariant.sequentialRow(idx),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppTheme.space14,
                                  vertical: AppTheme.space12,
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 34,
                                      height: 34,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: (isWin ? AppTheme.success : AppTheme.error).withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: isWin ? AppTheme.success : AppTheme.error,
                                          width: 1.0,
                                        ),
                                      ),
                                      child: Text(
                                        isWin ? 'WIN' : 'LOSS',
                                        style: TextStyle(
                                          fontFamily: AppTheme.fontDisplay,
                                          fontWeight: FontWeight.w800,
                                          fontSize: 9.5,
                                          color: isWin ? AppTheme.success : AppTheme.error,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: AppTheme.space12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          StaticSafeNameText(
                                            'vs. $opponentName',
                                            maxLines: 2,
                                            style: TextStyle(
                                              fontFamily: AppTheme.fontDisplay,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 14,
                                              color: ArmSphereThemeTokens.of(context).textPrimary,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            [
                                              ArmSphereFormatters.formatArmLabel(armLabel, uppercase: true),
                                              (m['isPeerUnverified'] == true ||
                                                      m['verificationTier']
                                                              ?.toString()
                                                              .toUpperCase() ==
                                                          'PEER_UNVERIFIED' ||
                                                      m['status']
                                                              ?.toString()
                                                              .toUpperCase() ==
                                                          'CONFIRMED_PEER')
                                                  ? 'PEER-CONFIRMED'
                                                  : 'VERIFIED BOUT',
                                              if (eloDeltaLabel != null) eloDeltaLabel,
                                            ].join(' • '),
                                            style: TextStyle(
                                              fontFamily: AppTheme.fontDisplay,
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                              color: (m['isPeerUnverified'] == true ||
                                                      m['verificationTier']
                                                              ?.toString()
                                                              .toUpperCase() ==
                                                          'PEER_UNVERIFIED' ||
                                                      m['status']
                                                              ?.toString()
                                                              .toUpperCase() ==
                                                          'CONFIRMED_PEER')
                                                  ? ArmSphereThemeTokens.of(context).combatSteelBlue
                                                  : AppTheme.goldPrimary,
                                              letterSpacing: 0.5,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: Colors.transparent,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: isWin ? const Color(0x80D4AF5A) : const Color(0x80E23B3B),
                                          width: 1.0,
                                        ),
                                      ),
                                      child: Text(
                                        formattedScore,
                                        style: const TextStyle(
                                          fontFamily: AppTheme.fontDisplay,
                                          fontWeight: FontWeight.w800,
                                          fontSize: 13,
                                          color: AppTheme.textPure,
                                          fontFeatures: [FontFeature.tabularFigures()],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ],
                      ],
                    );
                  },
                ),

                if (bio != null && bio.isNotEmpty) ...[
                  const SizedBox(height: AppTheme.space24),
                  Text(
                    'ABOUT',
                    style: theme.textTheme.labelMedium?.copyWith(
                      letterSpacing: 1.2,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppTheme.space10),
                  ElevatedActionCard(
                    padding: const EdgeInsets.all(AppTheme.space16),
                    child: Text(
                      bio,
                      style: const TextStyle(fontSize: 13, height: 1.5, color: AppTheme.textSecondary),
                    ),
                  ),
                ],
                const SizedBox(height: AppTheme.space24),
              ],
            ),
          );
                },
              ),
            ),
          ),
    );
  }

  /// Opens (or creates) a DIRECT conversation with this athlete and
  /// navigates to the chat thread.
  Future<void> _startConversation(
      BuildContext context, WidgetRef ref, Map<String, dynamic> profile) async {
    final targetUserId = profile['userId']?.toString();
    if (targetUserId == null || targetUserId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        CrystalSnackBar(
          content: Text('This athlete cannot be messaged yet'),
          backgroundColor: AppTheme.warning,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    try {
      final conversation = await ref
          .read(conversationsProvider.notifier)
          .getOrCreateConversation(targetUserId);
      if (!context.mounted) return;
      if (conversation == null || conversation['id'] == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text('Could not start conversation'),
            backgroundColor: AppTheme.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }
      final recipientName = (profile['displayName'] ??
              profile['fullName'] ??
              profile['name'])
          ?.toString()
          .trim();
      context.push(
        '/messages/${conversation['id']}',
        extra: recipientName != null && recipientName.isNotEmpty
            ? {'recipientName': recipientName}
            : null,
      );
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          CrystalSnackBar(
            content: Text('Could not start conversation'),
            backgroundColor: AppTheme.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _showOfficialVerifyTapeSheet(
    BuildContext context,
    WidgetRef ref,
    String targetAthleteId,
    String athleteName,
    PhysicalBiometricsRecord currentBio,
  ) async {
    final unit = ref.read(measurementUnitProvider);
    final Map<String, TextEditingController> ctrls = {
      for (final spec in kPhysicalBiometricSpecs)
        spec.apiKey: TextEditingController(
          text: PhysicalUnitConverter.formatForInput(
            currentBio.valueForKey(spec.apiKey),
            unit,
          ),
        ),
    };
    final Map<String, String?> errors = {};
    bool saving = false;

    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: const Color(0xAA030509),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final lenSuffix = PhysicalUnitConverter.lengthUnitLabel(unit);

            Future<void> submitOfficialVerification() async {
              CrystalModalSheet.unfocusActiveInput(ctx);
              final payload = <String, dynamic>{};
              final nextErrors = <String, String?>{};

              for (final spec in kPhysicalBiometricSpecs) {
                final v = PhysicalUnitConverter.parseAndValidateBiometricInput(
                  rawText: ctrls[spec.apiKey]!.text,
                  spec: spec,
                  unit: unit,
                );
                if (!v.isValid) {
                  nextErrors[spec.apiKey] = v.errorMessage;
                } else {
                  payload[spec.apiKey] = v.canonicalCm;
                }
              }

              if (nextErrors.isNotEmpty) {
                setSheetState(() {
                  errors
                    ..clear()
                    ..addAll(nextErrors);
                });
                return;
              }

              setSheetState(() {
                errors.clear();
                saving = true;
              });

              try {
                await ref
                    .read(athleteRepositoryProvider)
                    .verifyBiometricsByOfficial(
                      targetAthleteId,
                      payload,
                    );
                ref.invalidate(publicAthleteProfileProvider(targetAthleteId));
                ref.invalidate(biometricsHistoryProvider(targetAthleteId));
                if (ctx.mounted) {
                  Navigator.of(ctx).pop();
                  ScaffoldMessenger.of(context).showSnackBar(
                    CrystalSnackBar(
                      content: Text(
                        'Official tape measurements certified for $athleteName.',
                      ),
                      backgroundColor: AppTheme.emerald,
                    ),
                  );
                }
              } catch (e) {
                if (ctx.mounted) {
                  setSheetState(() => saving = false);
                  ScaffoldMessenger.of(context).showSnackBar(
                    CrystalSnackBar(
                      content: Text('Could not certify measurements: $e'),
                      backgroundColor: AppTheme.error,
                    ),
                  );
                }
              }
            }

            return CrystalModalSheet(
              title: 'OFFICIAL TAPE CERTIFICATION',
              subtitle:
                  'Certify anthropometric measurements for $athleteName ($lenSuffix)',
              headerIcon: Icons.verified_user_rounded,
              secondaryActionLabel: 'Cancel',
              primaryActionLabel: 'Certify Official Tape',
              primaryActionIcon: Icons.verified_rounded,
              isPrimaryLoading: saving,
              onPrimaryAction: submitOfficialVerification,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final spec in kPhysicalBiometricSpecs) ...[
                    TextField(
                      controller: ctrls[spec.apiKey],
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: CrystalModalSheet.inputDecoration(
                        labelText: '${spec.label} ($lenSuffix)',
                        suffixText: lenSuffix,
                      ).copyWith(errorText: errors[spec.apiKey]),
                    ),
                    const SizedBox(height: 10),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }
}

String _getDivisionBadge(num? weight, String? weightClass) {
  final wc = (weightClass ?? '').toLowerCase();
  final w = weight ?? 0;
  if (wc.contains('junior') || wc.contains('youth')) return ArmSphereAssets.badgeJunior;
  if (wc.contains('master') || wc.contains('senior')) return ArmSphereAssets.badgeMasters;
  if (wc.contains('heavy') || w >= 95) return ArmSphereAssets.badgeHeavy;
  if (wc.contains('light') || (w > 0 && w < 75)) return ArmSphereAssets.badgeLight;
  return ArmSphereAssets.badgeMiddle;
}

class _SpecRow extends StatelessWidget {
  final String label;
  final String value;
  final bool isHighlighted;
  final bool isTabular;

  const _SpecRow({
    required this.label,
    required this.value,
    this.isHighlighted = false,
    this.isTabular = false,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontWeight: FontWeight.w500,
              color: tokens.textSecondary,
              fontSize: 13,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Text(
          value,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: isHighlighted ? tokens.primaryAccent : tokens.textPrimary,
            fontSize: 14,
            fontFamily: isTabular ? AppTheme.fontDisplay : AppTheme.fontBody,
            fontFeatures: isTabular ? const [FontFeature.tabularFigures()] : null,
          ),
        ),
      ],
    );
  }
}
