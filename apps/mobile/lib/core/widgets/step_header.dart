import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Progress indicator + heading used by guided setup flows (athlete onboarding)
/// with smooth champagne-gold animated segments and high-contrast typography.
class StepHeader extends StatelessWidget {
  final int step;
  final int totalSteps;
  final String title;
  final String subtitle;

  const StepHeader({
    super.key,
    required this.step,
    required this.totalSteps,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    final safeTotal = totalSteps < 1 ? 1 : totalSteps;
    final clampedStep = step.clamp(1, safeTotal);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Row(
                children: List.generate(safeTotal, (index) {
                  final active = index < clampedStep;
                  final isCurrent = index == clampedStep - 1;
                  return Expanded(
                    child: AnimatedContainer(
                      duration: disableAnim
                          ? Duration.zero
                          : const Duration(milliseconds: 260),
                      curve: Curves.easeOutCubic,
                      height: isCurrent ? 5.0 : 4.0,
                      margin: EdgeInsets.only(
                        right: index == safeTotal - 1 ? 0 : 8,
                      ),
                      decoration: BoxDecoration(
                        gradient: active
                            ? const LinearGradient(
                                colors: [Color(0xFFE8C46A), Color(0xFFC99D42)],
                              )
                            : null,
                        color: active
                            ? null
                            : tokens.cardBorder.withValues(alpha: 0.7),
                        borderRadius:
                            BorderRadius.circular(AppTheme.radiusCircular),
                        boxShadow: isCurrent
                            ? [
                                BoxShadow(
                                  color: const Color(0xFFD4AF5A)
                                      .withValues(alpha: 0.35),
                                  blurRadius: 8,
                                ),
                              ]
                            : null,
                      ),
                    ),
                  );
                }),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              'Step $clampedStep of $safeTotal',
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.4,
                color: tokens.primaryAccentLight,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          title,
          style: TextStyle(
            fontFamily: AppTheme.fontDisplay,
            fontSize: 21,
            fontWeight: FontWeight.w900,
            letterSpacing: -0.3,
            color: tokens.textPure,
            shadows: tokens.adaptiveTextShadows,
          ),
        ),
        if (subtitle.trim().isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: TextStyle(
              fontFamily: AppTheme.fontBody,
              fontSize: 13,
              height: 1.35,
              color: tokens.textSecondary,
              shadows: tokens.adaptiveTextShadows,
            ),
          ),
        ],
      ],
    );
  }
}
