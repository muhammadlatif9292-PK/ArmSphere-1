import 'package:flutter/material.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/mythic_typography.dart';
import '../models/share_card_models.dart';
import 'public_share_qr_view.dart';

const List<double> _kMatchupNoirMatrix = <double>[
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0,      0,      0,      1, 0,
];

/// Responsive 9:16 Shareable Matchup Card built from Tale of the Tape (MYTH-07).
///
/// Displays only truthful paired athlete data, active arm & division, real ELOs,
/// and populated comparative metrics. Follows Path A / Path B public domain rules
/// with complete isolation from Official check-in QR credentials.
class ShareableMatchupCardWidget extends StatelessWidget {
  final ShareableMatchupCardData data;
  final ShareCardVisualStyle style;
  final PublicShareLinkConfig? linkConfig;

  const ShareableMatchupCardWidget({
    super.key,
    required this.data,
    this.style = ShareCardVisualStyle.forgedGold,
    this.linkConfig,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveConfig = linkConfig ?? PublicShareLinkConfig.active;
    final publicMatchupUrl = effectiveConfig.buildMatchupUrl(
      matchId: data.matchId,
      athleteId1: data.redAthleteId,
      athleteId2: data.blueAthleteId,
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
    final Color redAccent = isNoir
        ? Colors.white70
        : (isTitanium ? classicTokens.combatCrimson : mythicTokens.combatCrimson);
    final Color blueAccent = isNoir
        ? Colors.white54
        : (isTitanium
            ? classicTokens.combatSteelBlue
            : mythicTokens.combatSteelBlue);
    final Color borderAccent = isNoir
        ? Colors.white.withValues(alpha: 0.16)
        : (isTitanium
            ? classicTokens.cardBorder
            : goldAccent.withValues(alpha: 0.42));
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
          final visibleMetrics = data.metrics.take(4).toList();

          return ClipRRect(
            key: ValueKey<String>('shareable_matchup_card_${style.name}'),
            borderRadius: BorderRadius.circular(20 * scale),
            child: Container(
              decoration: BoxDecoration(
                color: baseCanvas,
                borderRadius: BorderRadius.circular(20 * scale),
                border: Border.all(color: borderAccent, width: 1.4 * scale),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Fight-night symmetrical split arena backdrop
                  Positioned.fill(
                    child: Opacity(
                      opacity: isNoir ? 0.36 : (isTitanium ? 0.55 : 0.72),
                      child: isNoir
                          ? ColorFiltered(
                              colorFilter:
                                  const ColorFilter.matrix(_kMatchupNoirMatrix),
                              child: Image.asset(
                                ArmSphereAssets.bgTaleOfTapeArenaSplit,
                                fit: BoxFit.cover,
                                alignment: Alignment.center,
                                excludeFromSemantics: true,
                                errorBuilder: (_, __, ___) =>
                                    const SizedBox.shrink(),
                              ),
                            )
                          : Image.asset(
                              ArmSphereAssets.bgTaleOfTapeArenaSplit,
                              fit: BoxFit.cover,
                              alignment: Alignment.center,
                              excludeFromSemantics: true,
                              errorBuilder: (_, __, ___) =>
                                  const SizedBox.shrink(),
                            ),
                    ),
                  ),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            baseCanvas.withValues(alpha: 0.45),
                            baseCanvas.withValues(alpha: 0.32),
                            baseCanvas.withValues(alpha: 0.88),
                          ],
                          stops: const [0.0, 0.42, 1.0],
                        ),
                      ),
                    ),
                  ),

                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      18 * scale,
                      18 * scale,
                      18 * scale,
                      16 * scale,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Header: ArmSphere Crest + Tale of the Tape
                        Row(
                          children: [
                            Image.asset(
                              ArmSphereAssets.sealFed,
                              width: 22 * scale,
                              height: 22 * scale,
                              fit: BoxFit.contain,
                              errorBuilder: (_, __, ___) => Icon(
                                Icons.shield_rounded,
                                size: 20 * scale,
                                color: goldAccent,
                              ),
                            ),
                            SizedBox(width: 8 * scale),
                            Expanded(
                              child: Text(
                                'ARMSPHERE • TALE OF THE TAPE',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 10.5 * scale,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.3 * scale,
                                  color: goldAccent,
                                ),
                              ),
                            ),
                          ],
                        ),

                        SizedBox(height: 10 * scale),

                        // Division & Arm pill
                        Center(
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 12 * scale,
                              vertical: 5 * scale,
                            ),
                            decoration: BoxDecoration(
                              color: surfaceFill.withValues(alpha: 0.90),
                              borderRadius: BorderRadius.circular(10 * scale),
                              border: Border.all(
                                color: borderAccent,
                                width: 1.0,
                              ),
                            ),
                            child: Text(
                              '${data.divisionLabel.toUpperCase()}  •  ${data.armLabel.toUpperCase()}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 10 * scale,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.9,
                                color: textPrimary,
                              ),
                            ),
                          ),
                        ),

                        SizedBox(height: 18 * scale),

                        // Paired Contenders Row
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: _MatchupCornerColumn(
                                cornerLabel: 'RED CORNER',
                                name: data.redName,
                                subtitle: data.redClubOrRegion,
                                photoUrl: data.redPhotoUrl,
                                elo: data.redElo,
                                accentColor: redAccent,
                                goldAccent: goldAccent,
                                surfaceFill: surfaceFill,
                                textPrimary: textPrimary,
                                textSecondary: textSecondary,
                                monochrome: isNoir,
                                scale: scale,
                              ),
                            ),
                            Padding(
                              padding: EdgeInsets.only(
                                top: 34 * scale,
                                left: 6 * scale,
                                right: 6 * scale,
                              ),
                              child: Container(
                                width: 34 * scale,
                                height: 34 * scale,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: surfaceFill,
                                  border: Border.all(
                                    color: goldAccent,
                                    width: 1.4,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  'VS',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 11 * scale,
                                    fontWeight: FontWeight.w900,
                                    color: goldAccent,
                                  ),
                                ),
                              ),
                            ),
                            Expanded(
                              child: _MatchupCornerColumn(
                                cornerLabel: 'BLUE CORNER',
                                name: data.blueName,
                                subtitle: data.blueClubOrRegion,
                                photoUrl: data.bluePhotoUrl,
                                elo: data.blueElo,
                                accentColor: blueAccent,
                                goldAccent: goldAccent,
                                surfaceFill: surfaceFill,
                                textPrimary: textPrimary,
                                textSecondary: textSecondary,
                                monochrome: isNoir,
                                scale: scale,
                              ),
                            ),
                          ],
                        ),

                        SizedBox(height: 14 * scale),

                        // Favorability Headline
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 12 * scale,
                            vertical: 8 * scale,
                          ),
                          decoration: BoxDecoration(
                            color: surfaceFill.withValues(alpha: 0.90),
                            borderRadius: BorderRadius.circular(12 * scale),
                            border: Border.all(
                              color: goldAccent.withValues(alpha: 0.45),
                              width: 1.0,
                            ),
                          ),
                          child: Text(
                            data.favorabilityHeadline.toUpperCase(),
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 10 * scale,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                              color: goldAccent,
                            ),
                          ),
                        ),

                        // Known comparative metrics only
                        if (visibleMetrics.isNotEmpty) ...[
                          SizedBox(height: 14 * scale),
                          Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: 12 * scale,
                              vertical: 10 * scale,
                            ),
                            decoration: BoxDecoration(
                              color: surfaceFill.withValues(alpha: 0.88),
                              borderRadius: BorderRadius.circular(14 * scale),
                              border: Border.all(
                                color: borderAccent,
                                width: 1.0,
                              ),
                            ),
                            child: Column(
                              children: [
                                for (int i = 0; i < visibleMetrics.length; i++) ...[
                                  if (i > 0)
                                    Divider(
                                      height: 12 * scale,
                                      thickness: 1,
                                      color: borderAccent.withValues(alpha: 0.5),
                                    ),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: TabularMetricText(
                                          visibleMetrics[i].redValue,
                                          style: TextStyle(
                                            fontFamily: AppTheme.fontDisplay,
                                            fontSize: 11.5 * scale,
                                            fontWeight: FontWeight.w800,
                                            color: textPrimary,
                                          ),
                                        ),
                                      ),
                                      Expanded(
                                        child: Text(
                                          visibleMetrics[i].label.toUpperCase(),
                                          textAlign: TextAlign.center,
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
                                      ),
                                      Expanded(
                                        child: TabularMetricText(
                                          visibleMetrics[i].blueValue,
                                          textAlign: TextAlign.right,
                                          style: TextStyle(
                                            fontFamily: AppTheme.fontDisplay,
                                            fontSize: 11.5 * scale,
                                            fontWeight: FontWeight.w800,
                                            color: textPrimary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],

                        const Spacer(),

                        Container(
                          height: 1,
                          margin: EdgeInsets.only(bottom: 10 * scale),
                          color: borderAccent,
                        ),

                        // Path A vs Path B Footer
                        if (publicMatchupUrl != null)
                          Row(
                            key: const ValueKey<String>(
                              'matchup_card_footer_path_a',
                            ),
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'OFFICIAL MATCHUP COMPARISON',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 10 * scale,
                                        fontWeight: FontWeight.w800,
                                        color: textPrimary,
                                      ),
                                    ),
                                    SizedBox(height: 2 * scale),
                                    Text(
                                      'SCAN TO OPEN TALE OF THE TAPE',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 8.5 * scale,
                                        fontWeight: FontWeight.w700,
                                        color: goldAccent,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              SizedBox(width: 10 * scale),
                              PublicShareQrMatrixView(
                                publicUrl: publicMatchupUrl,
                                size: 62 * scale,
                                borderColor:
                                    isNoir ? Colors.white54 : goldAccent,
                              ),
                            ],
                          )
                        else
                          Row(
                            key: const ValueKey<String>(
                              'matchup_card_footer_path_b',
                            ),
                            children: [
                              Expanded(
                                child: Text(
                                  'ARMSPHERE • OFFICIAL TALE OF THE TAPE',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 9.5 * scale,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.9,
                                    color: textSecondary,
                                  ),
                                ),
                              ),
                              Image.asset(
                                ArmSphereAssets.iconGold,
                                width: 22 * scale,
                                height: 22 * scale,
                                errorBuilder: (_, __, ___) => Icon(
                                  Icons.shield_rounded,
                                  size: 18 * scale,
                                  color: goldAccent,
                                ),
                              ),
                            ],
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
}

class _MatchupCornerColumn extends StatelessWidget {
  final String cornerLabel;
  final String name;
  final String? subtitle;
  final String? photoUrl;
  final int? elo;
  final Color accentColor;
  final Color goldAccent;
  final Color surfaceFill;
  final Color textPrimary;
  final Color textSecondary;
  final bool monochrome;
  final double scale;

  const _MatchupCornerColumn({
    required this.cornerLabel,
    required this.name,
    required this.subtitle,
    required this.photoUrl,
    required this.elo,
    required this.accentColor,
    required this.goldAccent,
    required this.surfaceFill,
    required this.textPrimary,
    required this.textSecondary,
    required this.monochrome,
    required this.scale,
  });

  Widget _defaultPortrait() {
    final mythicDefault = ArmSphereAssetResolver.resolve(
      ArmSphereVisualSlot.defaultFighterAvatar,
      ArmSphereVisualTheme.forgedMythic,
    )!;
    final classicDefault = ArmSphereAssetResolver.resolve(
      ArmSphereVisualSlot.defaultFighterAvatar,
      ArmSphereVisualTheme.classicArena,
    )!;
    final initial = name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : 'A';
    return Image.asset(
      mythicDefault,
      fit: BoxFit.cover,
      excludeFromSemantics: true,
      errorBuilder: (_, __, ___) => Image.asset(
        classicDefault,
        fit: BoxFit.cover,
        excludeFromSemantics: true,
        errorBuilder: (_, __, ___) => Container(
          color: surfaceFill,
          alignment: Alignment.center,
          child: Text(
            initial,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 22 * scale,
              fontWeight: FontWeight.w900,
              color: textPrimary,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final trimmedUrl = photoUrl?.trim() ?? '';
    Widget avatar = (trimmedUrl.isNotEmpty &&
            (trimmedUrl.startsWith('http://') ||
                trimmedUrl.startsWith('https://')))
        ? Image.network(
            trimmedUrl,
            fit: BoxFit.cover,
            excludeFromSemantics: true,
            errorBuilder: (_, __, ___) => _defaultPortrait(),
          )
        : _defaultPortrait();

    if (monochrome) {
      avatar = ColorFiltered(
        colorFilter: const ColorFilter.matrix(_kMatchupNoirMatrix),
        child: avatar,
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          cornerLabel,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 8.5 * scale,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.9,
            color: accentColor,
          ),
        ),
        SizedBox(height: 6 * scale),
        Container(
          width: 72 * scale,
          height: 72 * scale,
          padding: const EdgeInsets.all(2.5),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: surfaceFill,
            border: Border.all(color: accentColor, width: 1.8),
          ),
          child: ClipOval(child: avatar),
        ),
        SizedBox(height: 8 * scale),
        StaticSafeNameText(
          name,
          textAlign: TextAlign.center,
          maxLines: 2,
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 13 * scale,
            fontWeight: FontWeight.w800,
            height: 1.15,
            color: textPrimary,
          ),
        ),
        if (subtitle != null && subtitle!.trim().isNotEmpty) ...[
          SizedBox(height: 3 * scale),
          Text(
            subtitle!,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 9.5 * scale,
              color: textSecondary,
            ),
          ),
        ],
        if (elo != null) ...[
          SizedBox(height: 6 * scale),
          TabularMetricText(
            '$elo ELO',
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 13 * scale,
              fontWeight: FontWeight.w900,
              color: goldAccent,
            ),
          ),
        ],
      ],
    );
  }
}
