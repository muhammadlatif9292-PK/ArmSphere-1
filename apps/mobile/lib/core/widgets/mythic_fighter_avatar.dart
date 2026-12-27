import 'package:flutter/material.dart';
import '../constants/armsphere_asset_resolver.dart';
import '../constants/asset_paths.dart';
import '../theme/app_theme.dart';
import 'armsphere_image.dart';
import 'full_screen_media_viewer.dart';

/// Canonical 4-state circular avatar ring tier representing athlete
/// verification and referee credential standing.
enum ArmSphereAvatarRingState {
  /// Default unverified athlete -> subtle muted Smoke-Slate hairline.
  unverifiedAthlete,

  /// Tier 1 + Tier 2 verified athlete -> crisp Champagne Gold ring.
  verifiedAthlete,

  /// Verified athlete AND active certified referee -> Double-Rim ring
  /// (inner Champagne Gold + crisp gap + outer Championship Jade).
  verifiedAthleteAndReferee,

  /// Referee-only official -> crisp Steel-Silver / Cool Slate-Blue ring.
  refereeOnlyOfficial,
}

/// Resolved dual-theme colors and labels for a given [ArmSphereAvatarRingState].
class ArmSphereAvatarRingSpec {
  final ArmSphereAvatarRingState state;
  final Color innerColor;
  final Color? outerColor;
  final String shortLabel;
  final String legendDescription;
  final String semanticStatus;

  const ArmSphereAvatarRingSpec({
    required this.state,
    required this.innerColor,
    required this.shortLabel,
    required this.legendDescription,
    required this.semanticStatus,
    this.outerColor,
  });

  bool get isDoubleRim => outerColor != null;
}

/// Resolves the 4-state [ArmSphereAvatarRingState] from an athlete/official
/// payload map or explicit credential flags.
ArmSphereAvatarRingState resolveAvatarRingState({
  Map<String, dynamic>? profileMap,
  bool? isVerifiedAthlete,
  bool? isCertifiedReferee,
  bool? isRefereeOnlyOfficial,
}) {
  bool verified = isVerifiedAthlete ?? false;
  bool referee = isCertifiedReferee ?? false;
  bool refereeOnly = isRefereeOnlyOfficial ?? false;

  if (profileMap != null) {
    if (isVerifiedAthlete == null) {
      final phoneStatus =
          (profileMap['phoneVerificationStatus'] ?? '').toString().toUpperCase();
      final idStatus = (profileMap['identityVerificationStatus'] ??
              profileMap['verificationStatus'] ??
              '')
          .toString()
          .toUpperCase();
      verified = profileMap['isVerifiedAthlete'] == true ||
          profileMap['isVerified'] == true ||
          profileMap['officialEventEligible'] == true ||
          (phoneStatus == 'VERIFIED' && idStatus == 'VERIFIED');
    }

    if (isCertifiedReferee == null) {
      final certs = profileMap['refereeCertifications'];
      bool hasActiveCert = false;
      if (certs is List) {
        final now = DateTime.now();
        for (final raw in certs) {
          if (raw is! Map) continue;
          final status = (raw['status'] ?? 'ACTIVE').toString().toUpperCase();
          if (status != 'ACTIVE') continue;
          final exp = raw['expiresAt']?.toString();
          if (exp != null && exp.isNotEmpty && exp != 'null') {
            final parsed = DateTime.tryParse(exp);
            if (parsed != null && !parsed.isAfter(now)) continue;
          }
          hasActiveCert = true;
          break;
        }
      }
      final roles = profileMap['verifiedRoles'];
      final hasRefereeRole = roles is List &&
          roles.any((r) => r.toString().toUpperCase() == 'REFEREE');
      final primaryRole =
          (profileMap['userRole'] ?? profileMap['role'] ?? '')
              .toString()
              .toUpperCase();
      referee = profileMap['isCertifiedReferee'] == true ||
          hasActiveCert ||
          hasRefereeRole ||
          primaryRole == 'REFEREE';
    }

    if (isRefereeOnlyOfficial == null) {
      final roles = profileMap['verifiedRoles'];
      final hasAthleteRole = roles is List &&
          roles.any((r) => r.toString().toUpperCase() == 'ATHLETE');
      final primaryRole =
          (profileMap['userRole'] ?? profileMap['role'] ?? '')
              .toString()
              .toUpperCase();
      refereeOnly = profileMap['isRefereeOnlyOfficial'] == true ||
          (referee && !verified && primaryRole == 'REFEREE' && !hasAthleteRole);
    }
  }

  if (refereeOnly && !verified) {
    return ArmSphereAvatarRingState.refereeOnlyOfficial;
  }
  if (verified && referee) {
    return ArmSphereAvatarRingState.verifiedAthleteAndReferee;
  }
  if (verified) {
    return ArmSphereAvatarRingState.verifiedAthlete;
  }
  if (referee) {
    return ArmSphereAvatarRingState.refereeOnlyOfficial;
  }
  return ArmSphereAvatarRingState.unverifiedAthlete;
}

/// Resolves theme-harmonized ring colors and accessible copy for [state].
ArmSphereAvatarRingSpec resolveAvatarRingSpec(
  ArmSphereAvatarRingState state,
  ArmSphereThemeTokens tokens,
) {
  final isLight = tokens.isLight;
  switch (state) {
    case ArmSphereAvatarRingState.unverifiedAthlete:
      return ArmSphereAvatarRingSpec(
        state: state,
        innerColor: const Color(0xFF64748B).withValues(alpha: isLight ? 0.65 : 0.55),
        shortLabel: 'Unverified Athlete',
        legendDescription: 'Smoke-slate hairline — complete ID & phone verification',
        semanticStatus: 'Unverified Athlete',
      );
    case ArmSphereAvatarRingState.verifiedAthlete:
      return ArmSphereAvatarRingSpec(
        state: state,
        innerColor: isLight ? const Color(0xFFA67C2E) : const Color(0xFFD4AF5A),
        shortLabel: 'Verified Athlete',
        legendDescription: 'Champagne gold ring — Tier 1 & Tier 2 verified',
        semanticStatus: 'Verified Athlete',
      );
    case ArmSphereAvatarRingState.verifiedAthleteAndReferee:
      return ArmSphereAvatarRingSpec(
        state: state,
        innerColor: isLight ? const Color(0xFFA67C2E) : const Color(0xFFD4AF5A),
        outerColor: isLight ? const Color(0xFF2F7D5C) : const Color(0xFF5CB892),
        shortLabel: 'Verified Athlete + Certified Referee',
        legendDescription: 'Double-rim gold & jade — active dual standing',
        semanticStatus: 'Verified Athlete and Certified Referee',
      );
    case ArmSphereAvatarRingState.refereeOnlyOfficial:
      return ArmSphereAvatarRingSpec(
        state: state,
        innerColor: isLight ? const Color(0xFF4A739C) : const Color(0xFF7CA8D4),
        shortLabel: 'Referee-Only Official',
        legendDescription: 'Steel-blue ring — certified table official',
        semanticStatus: 'Certified Referee Official',
      );
  }
}

/// Unified Dual-Theme Circular Fighter Avatar (MYTH-05 & ORG-CERT-04).
///
/// Renders:
/// 1. Competitor portrait (`imageUrl` or explicit `assetPath`) when available.
/// 2. Dual-theme silhouette default via [ArmSphereAssetResolver]
///    (`avatar_forged_silhouette_default.webp` in Forged Mythic,
///    `avatar_neutral_dark.webp` in Classic Arena).
/// 3. Level 2 / Level 3 safe fallback inside [ArmSphereImage.avatar] with
///    obsidian gradient + champagne gold initial monogram if any asset fails.
/// 4. Optional 4-state static circular [ringState] (Smoke-Slate hairline,
///    Champagne Gold, Double-Rim Gold + Jade, or Steel-Blue) without animations
///    or GPU blur.
class MythicFighterAvatar extends StatelessWidget {
  final String? imageUrl;
  final String? assetPath;
  final String? initial;
  final double size;
  final int? cacheWidth;
  final int? cacheHeight;
  final Color? borderColor;
  final double borderWidth;
  final EdgeInsetsGeometry padding;
  final List<BoxShadow>? boxShadow;
  final bool showEdgeVignette;
  final String? semanticLabel;
  final bool excludeFromSemantics;
  final bool showLoadingIndicator;
  final bool useDefaultSilhouetteWhenEmpty;
  final ArmSphereAvatarRingState? ringState;
  final bool enableFullScreenViewer;
  final String? fullScreenTitle;
  final String? fullScreenActionLabel;
  final VoidCallback? onFullScreenAction;

  const MythicFighterAvatar({
    super.key,
    this.imageUrl,
    this.assetPath,
    this.initial,
    this.size = 48.0,
    this.cacheWidth,
    this.cacheHeight,
    this.borderColor,
    this.borderWidth = 1.5,
    this.padding = EdgeInsets.zero,
    this.boxShadow,
    this.showEdgeVignette = true,
    this.semanticLabel,
    this.excludeFromSemantics = false,
    this.showLoadingIndicator = true,
    this.useDefaultSilhouetteWhenEmpty = true,
    this.ringState,
    this.enableFullScreenViewer = false,
    this.fullScreenTitle,
    this.fullScreenActionLabel,
    this.onFullScreenAction,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final trimmedUrl = imageUrl?.trim();
    final hasImageUrl = trimmedUrl != null && trimmedUrl.isNotEmpty;
    final trimmedAsset = assetPath?.trim();
    final hasExplicitAsset = trimmedAsset != null && trimmedAsset.isNotEmpty;

    final String? effectiveAssetPath = hasImageUrl
        ? null
        : (hasExplicitAsset
            ? trimmedAsset
            : (useDefaultSilhouetteWhenEmpty
                ? ArmSphereAssetResolver.resolve(
                    ArmSphereVisualSlot.defaultFighterAvatar,
                    tokens.visualTheme,
                  )
                : null));

    final ringSpec = ringState != null
        ? resolveAvatarRingSpec(ringState!, tokens)
        : null;
    final String? combinedSemanticLabel = semanticLabel != null && ringSpec != null
        ? '$semanticLabel • ${ringSpec.semanticStatus}'
        : (semanticLabel ?? ringSpec?.semanticStatus);

    Widget avatarCore = ArmSphereImage.avatar(
      imageUrl: hasImageUrl ? trimmedUrl : null,
      assetPath: effectiveAssetPath,
      initial: initial,
      size: size,
      cacheWidth: cacheWidth,
      cacheHeight: cacheHeight,
      fallbackAsset: ArmSphereAssets.avatarNeutralDark,
      // Preserve the established image label; the outer semantics below
      // carries the ring status without duplicate accessibility nodes.
      semanticLabel:
          ringSpec == null ? combinedSemanticLabel : semanticLabel,
      excludeFromSemantics: excludeFromSemantics || ringSpec != null,
      showLoadingIndicator: showLoadingIndicator,
    );

    if (showEdgeVignette) {
      avatarCore = SizedBox(
        width: size,
        height: size,
        child: ClipOval(
          child: Stack(
            fit: StackFit.expand,
            children: [
              avatarCore,
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      center: Alignment.center,
                      radius: 0.92,
                      stops: const [0.58, 1.0],
                      colors: [
                        Colors.transparent,
                        tokens.canvas.withValues(alpha: 0.56),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    Widget wrapViewer(Widget child) {
      if (!enableFullScreenViewer) return child;
      final resolvedTitle = (fullScreenTitle?.trim().isNotEmpty == true)
          ? fullScreenTitle!.trim()
          : ((semanticLabel?.trim().isNotEmpty == true)
              ? semanticLabel!.trim()
              : (initial?.trim().isNotEmpty == true
                  ? initial!.trim()
                  : 'Athlete Photo'));
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          FullScreenMediaViewer.show(
            context,
            imageUrl: hasImageUrl ? trimmedUrl : null,
            assetPath: hasImageUrl ? null : effectiveAssetPath,
            title: resolvedTitle,
            fallbackMonogram: initial,
            actionLabel: fullScreenActionLabel,
            onActionPressed: onFullScreenAction,
          );
        },
        child: child,
      );
    }

    if (ringSpec == null) {
      final effectiveBorderColor = borderColor ?? tokens.primaryAccent;
      return wrapViewer(
        Container(
          padding: padding,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: tokens.cardSurface,
            border: Border.all(
              color: effectiveBorderColor,
              width: borderWidth,
            ),
            boxShadow: boxShadow,
          ),
          child: avatarCore,
        ),
      );
    }

    final bool isLarge = size >= 76;
    final bool isTiny = size <= 38;
    final double innerStroke = ringSpec.state == ArmSphereAvatarRingState.unverifiedAthlete
        ? (isLarge ? 1.4 : 1.15)
        : (isLarge ? 2.2 : (isTiny ? 1.4 : 1.8));
    final double innerGap = isLarge ? 2.5 : (isTiny ? 1.2 : 1.8);

    Widget ringed = Container(
      key: ValueKey<String>('avatar_ring_inner_${ringSpec.state.name}'),
      padding: EdgeInsets.all(innerGap),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: tokens.canvas,
        border: Border.all(
          color: ringSpec.innerColor,
          width: innerStroke,
        ),
        boxShadow: ringSpec.isDoubleRim ? null : boxShadow,
      ),
      child: avatarCore,
    );

    if (ringSpec.outerColor != null) {
      final double outerStroke = isLarge ? 2.0 : (isTiny ? 1.3 : 1.6);
      final double outerGap = isLarge ? 2.5 : (isTiny ? 1.2 : 1.8);
      ringed = Container(
        key: ValueKey<String>('avatar_ring_outer_${ringSpec.state.name}'),
        padding: EdgeInsets.all(outerGap),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: tokens.canvas,
          border: Border.all(
            color: ringSpec.outerColor!,
            width: outerStroke,
          ),
          boxShadow: boxShadow,
        ),
        child: ringed,
      );
    }

    if (excludeFromSemantics) {
      return wrapViewer(ringed);
    }

    return Semantics(
      label: combinedSemanticLabel,
      child: wrapViewer(ringed),
    );
  }
}
