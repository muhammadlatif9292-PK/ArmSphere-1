import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

enum StatusType {
  success,
  warning,
  error,
  info,
  neutral,
  live,
}

/// Standardized StatusChip
///
/// Grounded in `docs/design/09_COMPONENT_SYSTEM.md` Section 2.3 and refined
/// with theme-aware tinted substrates so semantic status labels remain crisp
/// over dramatic championship artwork in both dark and light themes.
class StatusChip extends StatelessWidget {
  final String label;
  final StatusType type;
  final Color? color;
  final IconData? icon;
  final VoidCallback? onTap;

  const StatusChip({
    super.key,
    required this.label,
    this.type = StatusType.neutral,
    this.color,
    this.icon,
    this.onTap,
  });

  /// Const constructors for common federation statuses
  const StatusChip.success({super.key, required this.label, this.color, this.icon, this.onTap})
      : type = StatusType.success;

  const StatusChip.warning({super.key, required this.label, this.color, this.icon, this.onTap})
      : type = StatusType.warning;

  const StatusChip.error({super.key, required this.label, this.color, this.icon, this.onTap})
      : type = StatusType.error;

  const StatusChip.info({super.key, required this.label, this.color, this.icon, this.onTap})
      : type = StatusType.info;

  const StatusChip.neutral({super.key, required this.label, this.color, this.icon, this.onTap})
      : type = StatusType.neutral;

  const StatusChip.live({super.key, required this.label, this.color, this.icon, this.onTap})
      : type = StatusType.live;

  Color _getForegroundColor(ArmSphereThemeTokens tokens) {
    if (color != null) return color!;
    switch (type) {
      case StatusType.success:
        return tokens.semanticEmerald;
      case StatusType.warning:
        return tokens.primaryAccent;
      case StatusType.error:
      case StatusType.live:
        return tokens.combatCrimson;
      case StatusType.info:
        return tokens.combatSteelBlue;
      case StatusType.neutral:
        return tokens.textSecondary;
    }
  }

  Color _getBackgroundColor(ArmSphereThemeTokens tokens, Color fgColor) {
    if (type == StatusType.success && color == null) {
      return tokens.jadeBadgeSurface;
    }
    final double tintAlpha = tokens.isLight ? 0.12 : 0.16;
    if (type == StatusType.neutral && color == null) {
      return tokens.recessedSurface;
    }
    return Color.alphaBlend(
      fgColor.withValues(alpha: tintAlpha),
      tokens.recessedSurface,
    );
  }

  Color _getBorderColor(ArmSphereThemeTokens tokens, Color fgColor) {
    if (type == StatusType.success && color == null) {
      return tokens.jadeBadgeBorder;
    }
    if (type == StatusType.neutral && color == null) {
      return tokens.cardBorder;
    }
    return fgColor.withValues(alpha: tokens.isLight ? 0.36 : 0.50);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final fgColor = _getForegroundColor(tokens);
    final bgColor = _getBackgroundColor(tokens, fgColor);
    final borderColor = _getBorderColor(tokens, fgColor);
    final isLive = type == StatusType.live;

    Widget chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10.0, vertical: 4.5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
        border: Border.all(color: borderColor, width: 1.0),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (isLive) ...[
            Container(
              width: 6.0,
              height: 6.0,
              margin: const EdgeInsets.only(right: 5.0),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: tokens.combatCrimson,
              ),
            ),
          ] else if (icon != null) ...[
            Icon(icon, size: 12.0, color: fgColor),
            const SizedBox(width: 4.0),
          ],
          Flexible(
            child: Text(
              label.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontWeight: FontWeight.w800,
                fontSize: 10.0,
                color: fgColor,
                letterSpacing: 0.6,
                shadows: tokens.adaptiveTextShadows,
              ),
            ),
          ),
        ],
      ),
    );

    if (onTap != null) {
      chip = GestureDetector(
        onTap: onTap,
        child: chip,
      );
    }

    return chip;
  }
}

/// Arm Indicator Pill distinguishing Right Arm vs. Left Arm competitions
class ArmIndicatorPill extends StatelessWidget {
  final bool isRightArm;

  const ArmIndicatorPill({
    super.key,
    required this.isRightArm,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final color = isRightArm ? tokens.combatSteelBlue : tokens.primaryAccent;
    final bgColor = Color.alphaBlend(
      color.withValues(alpha: tokens.isLight ? 0.12 : 0.16),
      tokens.recessedSurface,
    );
    final borderColor = color.withValues(alpha: tokens.isLight ? 0.36 : 0.50);
    final label = isRightArm ? 'RIGHT ARM' : 'LEFT ARM';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8.0, vertical: 3.5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
        border: Border.all(color: borderColor, width: 1.0),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: AppTheme.fontDisplay,
          fontWeight: FontWeight.w800,
          fontSize: 9.5,
          color: color,
          letterSpacing: 0.6,
          shadows: tokens.adaptiveTextShadows,
        ),
      ),
    );
  }
}
