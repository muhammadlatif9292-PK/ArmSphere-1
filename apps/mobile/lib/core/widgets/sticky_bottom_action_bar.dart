import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';
import 'main_shell_screen.dart';
import 'tactile_press_wrapper.dart';

/// Sticky Bottom Action Bar with Grounded Surface, Responsive Constraints & Keyboard Avoidance.
///
/// Refined for Cinematic Clarity:
/// - Grounded high-opacity substrate (`tokens.actionBarSurface`) + crisp top
///   hairline + subtle upward elevation shadow so scrolling content NEVER
///   visually collides behind the action bar.
/// - Prestige metallic filled primary CTA button with WCAG-AAA contrast in
///   both dark (`Forged Mythic` / `Classic Arena`) and light themes.
/// - Safe area & MainShell dynamic dock clearance (zero BackdropFilter).
class StickyBottomActionBar extends StatelessWidget {
  final Widget? child;
  final String? primaryActionLabel;
  final VoidCallback? onPrimaryAction;
  final bool isLoading;
  final IconData? primaryActionIcon;
  final String? primarySemanticLabel;
  final Widget? secondaryAction;
  final String? disclaimerText;
  final EdgeInsetsGeometry padding;
  final Color? backgroundColor;
  final Color? borderColor;
  final double maxWidth;
  final bool? isKeyboardOpen;

  const StickyBottomActionBar({
    super.key,
    this.child,
    this.primaryActionLabel,
    this.onPrimaryAction,
    this.isLoading = false,
    this.primaryActionIcon,
    this.primarySemanticLabel,
    this.secondaryAction,
    this.disclaimerText,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppTheme.space16,
      vertical: AppTheme.space12,
    ),
    this.backgroundColor,
    this.borderColor,
    this.maxWidth = 640.0,
    this.isKeyboardOpen,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final effectiveBgColor = backgroundColor ?? tokens.actionBarSurface;
    final effectiveBorderColor = borderColor ?? tokens.cardBorder;

    final Widget content = child ?? _buildDefaultContent(context, tokens);

    final isInsideShell = MainShellScope.isInsideShell(context);
    final keyboardOpen = isKeyboardOpen ??
        (MediaQuery.viewInsetsOf(context).bottom > 0 ||
            ((View.maybeOf(context)?.viewInsets.bottom ?? 0) > 0));
    final shellClearance =
        (isInsideShell && !keyboardOpen) ? kFloatingDockTotalHeight : 0.0;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: effectiveBgColor,
        border: Border(
          top: BorderSide(color: effectiveBorderColor, width: 1.0),
        ),
        boxShadow: [
          BoxShadow(
            color: (tokens.isLight ? const Color(0xFF3A2D1D) : Colors.black)
                .withValues(alpha: tokens.isLight ? 0.10 : 0.45),
            blurRadius: 16,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(bottom: shellClearance),
          child: Align(
            alignment: Alignment.center,
            heightFactor: 1.0,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: Padding(
                padding: padding,
                child: content,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDefaultContent(
    BuildContext context,
    ArmSphereThemeTokens tokens,
  ) {
    final bool isEnabled = !isLoading && onPrimaryAction != null;
    final bool isInteractive = onPrimaryAction != null;

    // Grounded prestige fill for active CTA; calm recessed well when disabled.
    final Color ctaFill = isInteractive
        ? tokens.primaryAccent
        : tokens.recessedSurface;
    final Color ctaForeground = isInteractive
        ? (ctaFill.computeLuminance() > 0.34
            ? const Color(0xFF140E08)
            : const Color(0xFFFFFFFF))
        : tokens.textMuted;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (disclaimerText != null && disclaimerText!.trim().isNotEmpty) ...[
          Text(
            disclaimerText!,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: AppTheme.fontBody,
              fontSize: 12.0,
              fontWeight: FontWeight.w500,
              color: tokens.textSecondary,
              shadows: tokens.adaptiveTextShadows,
            ),
          ),
          const SizedBox(height: 8),
        ],
        Row(
          children: [
            if (secondaryAction != null) ...[
              Expanded(flex: 5, child: secondaryAction!),
              const SizedBox(width: 10),
            ],
            Expanded(
              flex: secondaryAction != null ? 6 : 1,
              child: TactilePressWrapper(
                onTap: !isEnabled
                    ? null
                    : () {
                        HapticFeedback.lightImpact();
                        onPrimaryAction!();
                      },
                semanticLabel: primarySemanticLabel ?? primaryActionLabel,
                child: Container(
                  height: 50,
                  decoration: BoxDecoration(
                    color: isInteractive ? null : ctaFill,
                    gradient: isInteractive
                        ? LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              tokens.primaryAccentLight,
                              tokens.primaryAccent,
                            ],
                          )
                        : null,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isInteractive
                          ? tokens.primaryAccentLight.withValues(alpha: 0.72)
                          : tokens.cardBorder,
                      width: isInteractive ? 1.2 : 1.0,
                    ),
                    boxShadow: isInteractive
                        ? [
                            BoxShadow(
                              color: tokens.primaryAccent
                                  .withValues(alpha: tokens.isLight ? 0.24 : 0.22),
                              blurRadius: 12,
                              offset: const Offset(0, 3),
                            ),
                          ]
                        : const [],
                  ),
                  alignment: Alignment.center,
                  child: isLoading
                      ? SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: ctaForeground,
                          ),
                        )
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (primaryActionIcon != null) ...[
                              Icon(
                                primaryActionIcon,
                                color: ctaForeground,
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                            ],
                            Flexible(
                              child: Text(
                                primaryActionLabel ?? 'Submit',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: AppTheme.fontDisplay,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14.5,
                                  color: ctaForeground,
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
