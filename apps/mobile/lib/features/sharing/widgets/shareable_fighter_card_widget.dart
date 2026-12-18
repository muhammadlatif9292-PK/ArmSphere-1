import 'package:flutter/material.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/mythic_typography.dart';
import '../models/share_card_models.dart';
import 'public_share_qr_view.dart';

/// Monochrome luminance matrix used strictly for Noir Aura portrait & landmark
/// treatment (avoiding noisy filters while keeping a single gold ELO/rank focus).
const List<double> _kNoirMonochromeMatrix = <double>[
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0,      0,      0,      1, 0,
];

/// Responsive 9:16 Shareable Athlete Fighter Card (MYTH-07).
///
/// Supports three selectable export styles regardless of active App Settings theme:
/// - [ShareCardVisualStyle.forgedGold]: obsidian + restrained amber glow + mapped
///   regional landmark silhouette + gold hairlines.
/// - [ShareCardVisualStyle.noirAura]: monochrome portrait & landmark silhouette
///   with a single gold rank/ELO focus.
/// - [ShareCardVisualStyle.classicTitanium]: classic arena obsidian-slate + cool
///   titanium hairlines.
///
/// Strictly isolates public sharing from [OfficialQrPassSheet]:
/// - Path A: renders [PublicShareQrMatrixView] containing `<baseUrl>/athlete/<id>`
///   (verified NEVER to contain `ARMSPHERE-ATHLETE-QR:`).
/// - Path B: omits QR cleanly and displays the athlete's `@handle` + tagline footer.
class ShareableFighterCardWidget extends StatelessWidget {
  final ShareableFighterCardData data;
  final ShareCardVisualStyle style;
  final PublicShareLinkConfig? linkConfig;

  const ShareableFighterCardWidget({
    super.key,
    required this.data,
    this.style = ShareCardVisualStyle.forgedGold,
    this.linkConfig,
  });

  /// Debug/test guard asserting that a public share-card payload or URL never
  /// leaks the official arena check-in QR pattern
  /// (`ARMSPHERE-ATHLETE-QR:<userId>`), which is reserved exclusively for
  /// [OfficialQrPassSheet] gate verification.
  @visibleForTesting
  static bool debugDescriptionContainsOfficialQrPattern(String description) {
    return description.contains('ARMSPHERE-ATHLETE-QR:');
  }

  @override
  Widget build(BuildContext context) {
    final effectiveConfig = linkConfig ?? PublicShareLinkConfig.active;
    final publicProfileUrl = effectiveConfig.buildAthleteProfileUrl(
      data.publicAthleteId,
    );

    final bool isNoir = style == ShareCardVisualStyle.noirAura;
    final bool isTitanium = style == ShareCardVisualStyle.classicTitanium;
    final classicTokens = ArmSphereThemeTokens.classicArena();
    final mythicTokens = ArmSphereThemeTokens.forgedMythic();

    final Color baseCanvas = isNoir
        ? const Color(0xFF07080A)
        : (isTitanium ? classicTokens.canvas : mythicTokens.canvas);
    final Color surfaceFill = isNoir
        ? const Color(0xFF111317)
        : (isTitanium ? classicTokens.cardSurface : mythicTokens.cardSurface);
    final Color goldAccent =
        isTitanium ? classicTokens.primaryAccent : mythicTokens.primaryAccent;
    final Color borderAccent = isNoir
        ? Colors.white.withValues(alpha: 0.16)
        : (isTitanium
            ? classicTokens.combatSteelBlue.withValues(alpha: 0.45)
            : goldAccent.withValues(alpha: 0.42));
    final Color dividerColor = isNoir
        ? Colors.white.withValues(alpha: 0.14)
        : (isTitanium
            ? classicTokens.cardBorder
            : goldAccent.withValues(alpha: 0.34));
    final Color textPrimary =
        isTitanium ? classicTokens.textPure : mythicTokens.textPure;
    final Color textSecondary = isNoir
        ? const Color(0xFFB5B9C2)
        : (isTitanium
            ? classicTokens.textSecondary
            : mythicTokens.textSecondary);

    return AspectRatio(
      aspectRatio: 9 / 16,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth.clamp(180.0, 1200.0);
          final double scale = (w / 360.0).clamp(0.65, 3.0);

          return ClipRRect(
            key: ValueKey<String>('shareable_fighter_card_${style.name}'),
            borderRadius: BorderRadius.circular(20 * scale),
            child: Container(
              decoration: BoxDecoration(
                color: baseCanvas,
                border: Border.all(color: borderAccent, width: 1.4 * scale),
                borderRadius: BorderRadius.circular(20 * scale),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // 1. Mapped Regional Landmark Silhouette with safe obsidian gradient fallback
                  Positioned.fill(
                    child: _RegionalLandmarkBackdrop(
                      resolution: data.landmark,
                      style: style,
                      baseCanvas: baseCanvas,
                      warmGlowColor: mythicTokens.warmEmberAccent,
                      steelAccent: classicTokens.combatSteelBlue,
                    ),
                  ),

                  // 2. Calibrated dark scrim ensuring WCAG-AA text & metric readability
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: const [0.0, 0.34, 0.68, 1.0],
                          colors: [
                            baseCanvas.withValues(alpha: 0.62),
                            baseCanvas.withValues(alpha: 0.48),
                            baseCanvas.withValues(alpha: 0.86),
                            baseCanvas.withValues(alpha: 0.96),
                          ],
                        ),
                      ),
                    ),
                  ),

                  // 3. Restrained Forge Glow (Forged Gold only)
                  if (style == ShareCardVisualStyle.forgedGold)
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            center: const Alignment(0.0, -0.35),
                            radius: 0.95,
                            colors: [
                              goldAccent.withValues(alpha: 0.14),
                              Colors.transparent,
                            ],
                          ),
                        ),
                      ),
                    ),

                  // 4. Foreground Content Column
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      20 * scale,
                      18 * scale,
                      20 * scale,
                      16 * scale,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Top Header: Real ArmSphere Crest + Wordmark + Truthful Verification Tier
                        Row(
                          children: [
                            Image.asset(
                              ArmSphereAssets.iconGold,
                              width: 24 * scale,
                              height: 24 * scale,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) => Icon(
                                Icons.shield_rounded,
                                size: 22 * scale,
                                color: goldAccent,
                              ),
                            ),
                            SizedBox(width: 8 * scale),
                            Expanded(
                              child: Text(
                                'ARMSPHERE',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 13 * scale,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 2.0 * scale,
                                  color: textPrimary,
                                ),
                              ),
                            ),
                            if (data.verificationTierLabel != null)
                              Container(
                                key: const ValueKey<String>(
                                  'fighter_card_verification_badge',
                                ),
                                padding: EdgeInsets.symmetric(
                                  horizontal: 8 * scale,
                                  vertical: 4 * scale,
                                ),
                                decoration: BoxDecoration(
                                  color: surfaceFill.withValues(alpha: 0.88),
                                  borderRadius:
                                      BorderRadius.circular(8 * scale),
                                  border: Border.all(
                                    color: data.isTier2Verified
                                        ? (isNoir
                                            ? Colors.white
                                                .withValues(alpha: 0.35)
                                            : mythicTokens.semanticEmerald
                                                .withValues(alpha: 0.65))
                                        : borderAccent,
                                    width: 1.0,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      data.isTier2Verified
                                          ? Icons.verified_rounded
                                          : Icons.shield_outlined,
                                      size: 11 * scale,
                                      color: data.isTier2Verified
                                          ? (isNoir
                                              ? textPrimary
                                              : mythicTokens.semanticEmerald)
                                          : textSecondary,
                                    ),
                                    SizedBox(width: 4 * scale),
                                    Text(
                                      data.verificationTierLabel!,
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 8.5 * scale,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.6,
                                        color: textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),

                        SizedBox(height: 16 * scale),

                        // Center Portrait (Real athlete photo or ArmSphereAssetResolver defaultFighterAvatar fallback)
                        Center(
                          child: _FighterCardPortrait(
                            photoUrl: data.photoUrl,
                            displayName: data.displayName,
                            size: 118 * scale,
                            monochrome: isNoir,
                            ringColor: isNoir
                                ? Colors.white.withValues(alpha: 0.40)
                                : (isTitanium
                                    ? classicTokens.combatSteelBlue
                                    : goldAccent),
                            surfaceFill: surfaceFill,
                            textPrimary: textPrimary,
                          ),
                        ),

                        SizedBox(height: 14 * scale),

                        // Athlete Display Name (safe 2-line wrapping for 30+ char names)
                        StaticSafeNameText(
                          data.displayName,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 22 * scale,
                            fontWeight: FontWeight.w900,
                            height: 1.12,
                            letterSpacing: 0.3,
                            color: textPrimary,
                          ),
                        ),

                        if (data.formattedLocation != null) ...[
                          SizedBox(height: 5 * scale),
                          Text(
                            data.formattedLocation!.toUpperCase(),
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 10.5 * scale,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.1,
                              color: isNoir ? textSecondary : goldAccent,
                            ),
                          ),
                        ],

                        // Division & Active Team row (omitted cleanly if neither known)
                        if (data.division != null ||
                            data.activeTeamName != null) ...[
                          SizedBox(height: 8 * scale),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 6 * scale,
                            runSpacing: 4 * scale,
                            children: [
                              if (data.division != null)
                                _CardMetaChip(
                                  label: data.division!.toUpperCase(),
                                  scale: scale,
                                  fill: surfaceFill,
                                  border: dividerColor,
                                  textColor: textPrimary,
                                ),
                              if (data.activeTeamName != null)
                                _CardMetaChip(
                                  label: data.activeTeamName!,
                                  scale: scale,
                                  fill: surfaceFill,
                                  border: dividerColor,
                                  textColor: textSecondary,
                                  icon: Icons.groups_rounded,
                                ),
                            ],
                          ),
                        ],

                        SizedBox(height: 14 * scale),
                        Container(height: 1, color: dividerColor),
                        SizedBox(height: 14 * scale),

                        // Telemetry Section: Noir Aura single Gold ELO/Rank focus vs Forged Gold / Titanium bilateral ELO grid
                        if (isNoir)
                          _buildNoirFocusPanel(
                            scale: scale,
                            surfaceFill: surfaceFill,
                            goldAccent: goldAccent,
                            textPrimary: textPrimary,
                            textSecondary: textSecondary,
                          )
                        else
                          _buildStandardTelemetryPanel(
                            scale: scale,
                            surfaceFill: surfaceFill,
                            borderColor: dividerColor,
                            accentColor: goldAccent,
                            textPrimary: textPrimary,
                            textSecondary: textSecondary,
                          ),

                        const Spacer(),

                        // Footer: Path A Public QR vs Path B @handle + tagline
                        Container(
                          height: 1,
                          margin: EdgeInsets.only(bottom: 10 * scale),
                          color: dividerColor,
                        ),
                        _buildFooter(
                          publicProfileUrl: publicProfileUrl,
                          scale: scale,
                          goldAccent: goldAccent,
                          textPrimary: textPrimary,
                          textSecondary: textSecondary,
                          isNoir: isNoir,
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
    );
  }

  Widget _buildNoirFocusPanel({
    required double scale,
    required Color surfaceFill,
    required Color goldAccent,
    required Color textPrimary,
    required Color textSecondary,
  }) {
    final focusElo = data.focusElo;
    final secondaryParts = <String>[
      if (data.rightArmElo != null && data.leftArmElo != null)
        'R ${data.rightArmElo}  •  L ${data.leftArmElo}',
      if (data.winRatePercent != null)
        '${data.winRatePercent!.toStringAsFixed(0)}% WIN RATE',
      if (data.wins != null && data.losses != null && (data.wins! + data.losses!) > 0)
        '${data.wins}W – ${data.losses}L',
    ];

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: 14 * scale,
        vertical: 12 * scale,
      ),
      decoration: BoxDecoration(
        color: surfaceFill.withValues(alpha: 0.90),
        borderRadius: BorderRadius.circular(14 * scale),
        border: Border.all(
          color: goldAccent.withValues(alpha: 0.55),
          width: 1.2,
        ),
      ),
      child: Column(
        children: [
          Text(
            data.rankPosition != null
                ? 'RANK #${data.rankPosition}  •  ${data.focusEloArmLabel}'
                : data.focusEloArmLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 9.5 * scale,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
              color: goldAccent,
            ),
          ),
          SizedBox(height: 4 * scale),
          TabularMetricText(
            focusElo != null ? '$focusElo' : 'UNRATED',
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 30 * scale,
              fontWeight: FontWeight.w900,
              color: goldAccent,
            ),
          ),
          if (secondaryParts.isNotEmpty) ...[
            SizedBox(height: 4 * scale),
            Text(
              secondaryParts.join('  •  '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 9.5 * scale,
                fontWeight: FontWeight.w600,
                color: textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStandardTelemetryPanel({
    required double scale,
    required Color surfaceFill,
    required Color borderColor,
    required Color accentColor,
    required Color textPrimary,
    required Color textSecondary,
  }) {
    final metrics = <({String label, String value, bool highlight})>[
      if (data.rightArmElo != null)
        (label: 'RIGHT ELO', value: '${data.rightArmElo}', highlight: true),
      if (data.leftArmElo != null)
        (label: 'LEFT ELO', value: '${data.leftArmElo}', highlight: true),
      if (data.rankPosition != null)
        (label: 'RANK', value: '#${data.rankPosition}', highlight: false),
      if (data.winRatePercent != null)
        (
          label: 'WIN RATE',
          value: '${data.winRatePercent!.toStringAsFixed(0)}%',
          highlight: false,
        ),
    ];

    if (metrics.isEmpty) {
      return Container(
        padding: EdgeInsets.symmetric(
          horizontal: 14 * scale,
          vertical: 12 * scale,
        ),
        decoration: BoxDecoration(
          color: surfaceFill.withValues(alpha: 0.88),
          borderRadius: BorderRadius.circular(14 * scale),
          border: Border.all(color: borderColor, width: 1.0),
        ),
        child: Text(
          'OFFICIAL RATING PENDING SANCTIONED BOUTS',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 10 * scale,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
            color: textSecondary,
          ),
        ),
      );
    }

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: 10 * scale,
        vertical: 11 * scale,
      ),
      decoration: BoxDecoration(
        color: surfaceFill.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(14 * scale),
        border: Border.all(color: borderColor, width: 1.0),
      ),
      child: Row(
        children: [
          for (int i = 0; i < metrics.length; i++) ...[
            if (i > 0)
              Container(
                width: 1,
                height: 30 * scale,
                color: borderColor,
              ),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    metrics[i].label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 8.5 * scale,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.7,
                      color: textSecondary,
                    ),
                  ),
                  SizedBox(height: 3 * scale),
                  TabularMetricText(
                    metrics[i].value,
                    style: TextStyle(
                      fontFamily: AppTheme.fontDisplay,
                      fontSize: 17 * scale,
                      fontWeight: FontWeight.w900,
                      color: metrics[i].highlight ? accentColor : textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFooter({
    required String? publicProfileUrl,
    required double scale,
    required Color goldAccent,
    required Color textPrimary,
    required Color textSecondary,
    required bool isNoir,
  }) {
    if (publicProfileUrl != null) {
      // Path A: Verified public domain configured -> Public URL QR + handle
      return Row(
        key: const ValueKey<String>('fighter_card_footer_path_a'),
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  data.handle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 13 * scale,
                    fontWeight: FontWeight.w800,
                    color: textPrimary,
                  ),
                ),
                SizedBox(height: 3 * scale),
                Text(
                  'SCAN FOR PUBLIC ATHLETE DOSSIER',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: AppTheme.fontDisplay,
                    fontSize: 8.5 * scale,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: isNoir ? textSecondary : goldAccent,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: 10 * scale),
          PublicShareQrMatrixView(
            publicUrl: publicProfileUrl,
            size: 66 * scale,
            borderColor: isNoir ? Colors.white54 : goldAccent,
          ),
        ],
      );
    }

    // Path B: No public domain configured yet -> @handle + tagline footer (NO QR, NO fake domain)
    return Row(
      key: const ValueKey<String>('fighter_card_footer_path_b'),
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                data.handle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 13 * scale,
                  fontWeight: FontWeight.w800,
                  color: textPrimary,
                ),
              ),
              SizedBox(height: 2 * scale),
              Text(
                'ARMSPHERE • OFFICIAL ATHLETE DOSSIER',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 8.5 * scale,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.9,
                  color: textSecondary,
                ),
              ),
            ],
          ),
        ),
        SizedBox(width: 8 * scale),
        Image.asset(
          ArmSphereAssets.sealFed,
          width: 26 * scale,
          height: 26 * scale,
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => Icon(
            Icons.verified_user_outlined,
            size: 22 * scale,
            color: goldAccent,
          ),
        ),
      ],
    );
  }
}

class _RegionalLandmarkBackdrop extends StatelessWidget {
  final RegionalLandmarkResolution resolution;
  final ShareCardVisualStyle style;
  final Color baseCanvas;
  final Color warmGlowColor;
  final Color steelAccent;

  const _RegionalLandmarkBackdrop({
    required this.resolution,
    required this.style,
    required this.baseCanvas,
    required this.warmGlowColor,
    required this.steelAccent,
  });

  Widget _obsidianGradient() {
    final List<Color> colors = switch (style) {
      ShareCardVisualStyle.forgedGold => <Color>[
          baseCanvas,
          warmGlowColor.withValues(alpha: 0.42),
          baseCanvas,
        ],
      ShareCardVisualStyle.noirAura => const <Color>[
          Color(0xFF060709),
          Color(0xFF181B22),
          Color(0xFF060709),
        ],
      ShareCardVisualStyle.classicTitanium => <Color>[
          baseCanvas,
          steelAccent.withValues(alpha: 0.25),
          baseCanvas,
        ],
    };

    return DecoratedBox(
      key: const ValueKey<String>('fighter_card_landmark_obsidian_fallback'),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
      ),
    );
  }

  Widget _wrapNoirIfNeeded(Widget child) {
    if (style != ShareCardVisualStyle.noirAura) return child;
    return ColorFiltered(
      colorFilter: const ColorFilter.matrix(_kNoirMonochromeMatrix),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = resolution.assetPath;
    if (primary == null || primary.isEmpty) {
      return _obsidianGradient();
    }

    final secondary = resolution.secondaryAssetPath;
    return _wrapNoirIfNeeded(
      Opacity(
        opacity: style == ShareCardVisualStyle.noirAura ? 0.42 : 0.52,
        child: Image.asset(
          primary,
          key: ValueKey<String>('fighter_card_landmark_${resolution.kind.name}'),
          fit: BoxFit.cover,
          alignment: Alignment.topCenter,
          excludeFromSemantics: true,
          errorBuilder: (_, __, ___) {
            if (secondary != null && secondary.isNotEmpty) {
              return Image.asset(
                secondary,
                fit: BoxFit.cover,
                alignment: Alignment.topCenter,
                excludeFromSemantics: true,
                errorBuilder: (_, __, ___) => _obsidianGradient(),
              );
            }
            return _obsidianGradient();
          },
        ),
      ),
    );
  }
}

class _FighterCardPortrait extends StatelessWidget {
  final String? photoUrl;
  final String displayName;
  final double size;
  final bool monochrome;
  final Color ringColor;
  final Color surfaceFill;
  final Color textPrimary;

  const _FighterCardPortrait({
    required this.photoUrl,
    required this.displayName,
    required this.size,
    required this.monochrome,
    required this.ringColor,
    required this.surfaceFill,
    required this.textPrimary,
  });

  Widget _buildInitialFallback() {
    final initial =
        displayName.trim().isNotEmpty ? displayName.trim()[0].toUpperCase() : 'A';
    return Container(
      key: const ValueKey<String>('fighter_card_avatar_monogram_fallback'),
      color: surfaceFill,
      alignment: Alignment.center,
      child: Text(
        initial,
        style: TextStyle(
          fontFamily: AppTheme.fontDisplay,
          fontSize: size * 0.36,
          fontWeight: FontWeight.w900,
          color: textPrimary,
        ),
      ),
    );
  }

  Widget _buildDefaultAvatarChain() {
    // Always resolve default fighter portrait via ArmSphereAssetResolver
    final mythicDefault = ArmSphereAssetResolver.resolve(
      ArmSphereVisualSlot.defaultFighterAvatar,
      ArmSphereVisualTheme.forgedMythic,
    )!;
    final classicDefault = ArmSphereAssetResolver.resolve(
      ArmSphereVisualSlot.defaultFighterAvatar,
      ArmSphereVisualTheme.classicArena,
    )!;

    return Image.asset(
      mythicDefault,
      key: const ValueKey<String>('fighter_card_default_avatar'),
      fit: BoxFit.cover,
      excludeFromSemantics: true,
      errorBuilder: (_, __, ___) => Image.asset(
        classicDefault,
        fit: BoxFit.cover,
        excludeFromSemantics: true,
        errorBuilder: (_, __, ___) => _buildInitialFallback(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final trimmedUrl = photoUrl?.trim() ?? '';
    Widget portrait;

    if (trimmedUrl.isNotEmpty &&
        (trimmedUrl.startsWith('http://') || trimmedUrl.startsWith('https://'))) {
      portrait = Image.network(
        trimmedUrl,
        fit: BoxFit.cover,
        excludeFromSemantics: true,
        errorBuilder: (_, __, ___) => _buildDefaultAvatarChain(),
      );
    } else {
      portrait = _buildDefaultAvatarChain();
    }

    if (monochrome) {
      portrait = ColorFiltered(
        colorFilter: const ColorFilter.matrix(_kNoirMonochromeMatrix),
        child: portrait,
      );
    }

    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: ringColor, width: 2.0),
        color: surfaceFill,
      ),
      child: ClipOval(child: portrait),
    );
  }
}

class _CardMetaChip extends StatelessWidget {
  final String label;
  final double scale;
  final Color fill;
  final Color border;
  final Color textColor;
  final IconData? icon;

  const _CardMetaChip({
    required this.label,
    required this.scale,
    required this.fill,
    required this.border,
    required this.textColor,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: 8 * scale,
        vertical: 3.5 * scale,
      ),
      decoration: BoxDecoration(
        color: fill.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(8 * scale),
        border: Border.all(color: border, width: 1.0),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 11 * scale, color: textColor),
            SizedBox(width: 4 * scale),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 9 * scale,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
                color: textColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
