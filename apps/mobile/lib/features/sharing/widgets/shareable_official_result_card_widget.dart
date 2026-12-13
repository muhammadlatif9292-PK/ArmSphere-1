import 'package:flutter/material.dart';
import '../../../core/constants/armsphere_asset_resolver.dart';
import '../../../core/constants/asset_paths.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/mythic_typography.dart';
import '../models/share_card_models.dart';
import 'public_share_qr_view.dart';

const List<double> _kResultNoirMatrix = <double>[
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0,      0,      0,      1, 0,
];

/// Responsive 9:16 Shareable Official Bout Result Card (MYTH-07).
///
/// Competitive Truth & Anti-Fabrication Guarantees:
/// - Displays winner crown, verified score, method, ELO deltas, and pin
///   telemetry ONLY when [ShareableOfficialResultCardData.canShareVerifiedResult]
///   is true and the underlying [BoutDossierPresentation] proves them.
/// - If any mismatch, dispute, archive, or unverified state exists, renders
///   neutral safe copy and omits unsupported winner/pin visuals completely.
/// - Public QR strictly follows Path A/Path B and NEVER touches Official QR.
class ShareableOfficialResultCardWidget extends StatelessWidget {
  final ShareableOfficialResultCardData data;
  final ShareCardVisualStyle style;
  final PublicShareLinkConfig? linkConfig;

  const ShareableOfficialResultCardWidget({
    super.key,
    required this.data,
    this.style = ShareCardVisualStyle.forgedGold,
    this.linkConfig,
  });

  String _formatEloDelta(num delta) {
    final rounded = delta.round();
    return rounded >= 0 ? '+$rounded ELO' : '$rounded ELO';
  }

  @override
  Widget build(BuildContext context) {
    final effectiveConfig = linkConfig ?? PublicShareLinkConfig.active;
    final publicResultUrl = effectiveConfig.buildOfficialResultUrl(data.matchId);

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
    final Color emeraldAccent = isNoir
        ? Colors.white70
        : (isTitanium
            ? classicTokens.semanticEmerald
            : mythicTokens.semanticEmerald);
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

    final bool redWon = data.canShareVerifiedResult &&
        data.winnerCornerLabel == 'RED CORNER WINNER';
    final bool blueWon = data.canShareVerifiedResult &&
        data.winnerCornerLabel == 'BLUE CORNER WINNER';

    return AspectRatio(
      aspectRatio: 9 / 16,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth.clamp(180.0, 1200.0);
          final double scale = (w / 360.0).clamp(0.65, 3.0);

          return ClipRRect(
            key: ValueKey<String>('shareable_result_card_${style.name}'),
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
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            (data.canShareVerifiedResult
                                    ? goldAccent
                                    : textSecondary)
                                .withValues(alpha: isNoir ? 0.08 : 0.14),
                            baseCanvas,
                            baseCanvas,
                          ],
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
                        // Header: ArmSphere Crest + Status Pill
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
                                data.statusLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: 10 * scale,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.1 * scale,
                                  color: data.canShareVerifiedResult
                                      ? emeraldAccent
                                      : textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),

                        SizedBox(height: 10 * scale),

                        // Event / Sanction Header + Division & Arm
                        Text(
                          data.eventName,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 13 * scale,
                            fontWeight: FontWeight.w800,
                            color: textPrimary,
                          ),
                        ),
                        SizedBox(height: 4 * scale),
                        Text(
                          data.divisionAndArmLabel.toUpperCase(),
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 9.5 * scale,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.9,
                            color: goldAccent,
                          ),
                        ),

                        SizedBox(height: 16 * scale),

                        // Neutral safe banner when unverified or score conflict exists
                        if (data.hasConflictOrUnverified) ...[
                          Container(
                            key: const ValueKey<String>(
                              'official_result_card_neutral_safe_banner',
                            ),
                            padding: EdgeInsets.symmetric(
                              horizontal: 12 * scale,
                              vertical: 10 * scale,
                            ),
                            decoration: BoxDecoration(
                              color: surfaceFill.withValues(alpha: 0.92),
                              borderRadius: BorderRadius.circular(12 * scale),
                              border: Border.all(
                                color: borderAccent,
                                width: 1.0,
                              ),
                            ),
                            child: Text(
                              'OFFICIAL OUTCOME NOT YET FINALIZED',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: AppTheme.fontDisplay,
                                fontSize: 10 * scale,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                                color: textSecondary,
                              ),
                            ),
                          ),
                          SizedBox(height: 14 * scale),
                        ],

                        // True Corners + Score Perspective
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: _ResultCornerColumn(
                                cornerLabel: 'RED CORNER',
                                name: data.redCornerName,
                                photoUrl: data.redPhotoUrl,
                                isVerifiedWinner: redWon,
                                eloDeltaText: data.redEloDelta != null
                                    ? _formatEloDelta(data.redEloDelta!)
                                    : null,
                                accentColor: redWon ? goldAccent : redAccent,
                                goldAccent: goldAccent,
                                surfaceFill: surfaceFill,
                                textPrimary: textPrimary,
                                textSecondary: textSecondary,
                                monochrome: isNoir,
                                scale: scale,
                              ),
                            ),
                            SizedBox(width: 8 * scale),
                            Expanded(
                              child: _ResultCornerColumn(
                                cornerLabel: 'BLUE CORNER',
                                name: data.blueCornerName,
                                photoUrl: data.bluePhotoUrl,
                                isVerifiedWinner: blueWon,
                                eloDeltaText: data.blueEloDelta != null
                                    ? _formatEloDelta(data.blueEloDelta!)
                                    : null,
                                accentColor: blueWon ? goldAccent : blueAccent,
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

                        // Central Score & Method Panel
                        Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: 14 * scale,
                            vertical: 12 * scale,
                          ),
                          decoration: BoxDecoration(
                            color: surfaceFill.withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(14 * scale),
                            border: Border.all(
                              color: data.canShareVerifiedResult
                                  ? goldAccent.withValues(alpha: 0.55)
                                  : borderAccent,
                              width: 1.2,
                            ),
                          ),
                          child: Column(
                            children: [
                              if (data.canShareVerifiedResult &&
                                  data.winnerDisplayName != null) ...[
                                Text(
                                  'OFFICIAL WINNER • ${data.winnerDisplayName!.toUpperCase()}',
                                  key: const ValueKey<String>(
                                    'official_result_card_winner_banner',
                                  ),
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 9.5 * scale,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.8,
                                    color: goldAccent,
                                  ),
                                ),
                                SizedBox(height: 5 * scale),
                              ],
                              TabularMetricText(
                                data.scoreDisplay,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontSize: data.canShareVerifiedResult
                                      ? 26 * scale
                                      : 13 * scale,
                                  fontWeight: FontWeight.w900,
                                  color: data.canShareVerifiedResult
                                      ? textPrimary
                                      : textSecondary,
                                ),
                              ),
                              if (data.resultMethodLabel != null) ...[
                                SizedBox(height: 4 * scale),
                                Text(
                                  'METHOD: ${data.resultMethodLabel!}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 9 * scale,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.7,
                                    color: textSecondary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),

                        // Pin Telemetry strictly ONLY when verified AND pinDominanceAvailable == true
                        if (data.showPinTelemetry &&
                            data.pinCountRed != null &&
                            data.pinCountBlue != null) ...[
                          SizedBox(height: 10 * scale),
                          Container(
                            key: const ValueKey<String>(
                              'official_result_card_pin_telemetry',
                            ),
                            padding: EdgeInsets.symmetric(
                              horizontal: 12 * scale,
                              vertical: 8 * scale,
                            ),
                            decoration: BoxDecoration(
                              color: surfaceFill.withValues(alpha: 0.88),
                              borderRadius: BorderRadius.circular(12 * scale),
                              border: Border.all(
                                color: borderAccent,
                                width: 1.0,
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                TabularMetricText(
                                  '${data.pinCountRed} PINS',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 11 * scale,
                                    fontWeight: FontWeight.w800,
                                    color: textPrimary,
                                  ),
                                ),
                                Text(
                                  'PIN TELEMETRY',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 8.5 * scale,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.8,
                                    color: goldAccent,
                                  ),
                                ),
                                TabularMetricText(
                                  '${data.pinCountBlue} PINS',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontDisplay,
                                    fontSize: 11 * scale,
                                    fontWeight: FontWeight.w800,
                                    color: textPrimary,
                                  ),
                                ),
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
                        if (publicResultUrl != null)
                          Row(
                            key: const ValueKey<String>(
                              'result_card_footer_path_a',
                            ),
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      data.dateDisplay ??
                                          'OFFICIAL BOUT DOSSIER',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: AppTheme.fontDisplay,
                                        fontSize: 10.5 * scale,
                                        fontWeight: FontWeight.w800,
                                        color: textPrimary,
                                      ),
                                    ),
                                    SizedBox(height: 2 * scale),
                                    Text(
                                      'SCAN TO VERIFY BOUT RECORD',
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
                                publicUrl: publicResultUrl,
                                size: 62 * scale,
                                borderColor:
                                    isNoir ? Colors.white54 : goldAccent,
                              ),
                            ],
                          )
                        else
                          Row(
                            key: const ValueKey<String>(
                              'result_card_footer_path_b',
                            ),
                            children: [
                              Expanded(
                                child: Text(
                                  data.dateDisplay != null
                                      ? 'ARMSPHERE • ${data.dateDisplay}'
                                      : 'ARMSPHERE • OFFICIAL BOUT DOSSIER',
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

class _ResultCornerColumn extends StatelessWidget {
  final String cornerLabel;
  final String name;
  final String? photoUrl;
  final bool isVerifiedWinner;
  final String? eloDeltaText;
  final Color accentColor;
  final Color goldAccent;
  final Color surfaceFill;
  final Color textPrimary;
  final Color textSecondary;
  final bool monochrome;
  final double scale;

  const _ResultCornerColumn({
    required this.cornerLabel,
    required this.name,
    required this.photoUrl,
    required this.isVerifiedWinner,
    required this.eloDeltaText,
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
              fontSize: 20 * scale,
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
        colorFilter: const ColorFilter.matrix(_kResultNoirMatrix),
        child: avatar,
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (isVerifiedWinner) ...[
              Icon(
                Icons.workspace_premium_rounded,
                size: 12 * scale,
                color: goldAccent,
              ),
              SizedBox(width: 3 * scale),
            ],
            Flexible(
              child: Text(
                isVerifiedWinner ? 'WINNER' : cornerLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 8.5 * scale,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8,
                  color: isVerifiedWinner ? goldAccent : accentColor,
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: 6 * scale),
        Container(
          width: 68 * scale,
          height: 68 * scale,
          padding: const EdgeInsets.all(2.5),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: surfaceFill,
            border: Border.all(
              color: isVerifiedWinner ? goldAccent : accentColor,
              width: isVerifiedWinner ? 2.2 : 1.5,
            ),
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
            fontSize: 12.5 * scale,
            fontWeight: FontWeight.w800,
            height: 1.15,
            color: textPrimary,
          ),
        ),
        if (eloDeltaText != null) ...[
          SizedBox(height: 4 * scale),
          TabularMetricText(
            eloDeltaText!,
            style: TextStyle(
              fontFamily: AppTheme.fontDisplay,
              fontSize: 11 * scale,
              fontWeight: FontWeight.w800,
              color: isVerifiedWinner ? goldAccent : textSecondary,
            ),
          ),
        ],
      ],
    );
  }
}
