import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import 'hybrid_cradle_dock_painter.dart';

enum PremiumNavAction { none, center }

class PremiumFloatingNavBar extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onTapTab;
  final VoidCallback? onCenterActionTap;

  const PremiumFloatingNavBar({
    super.key,
    required this.currentIndex,
    required this.onTapTab,
    this.onCenterActionTap,
  });

  static const List<IconData> _icons = [
    Icons.explore_outlined,
    Icons.emoji_events_outlined,
    Icons.add_circle_outline,
    Icons.sports_outlined,
    Icons.person_outline,
  ];

  static const List<IconData> _activeIcons = [
    Icons.explore_rounded,
    Icons.emoji_events_rounded,
    Icons.add_circle_rounded,
    Icons.sports_rounded,
    Icons.person_rounded,
  ];

  static const List<String> _labels = [
    'Discover',
    'Events',
    'Log',
    'Matches',
    'Profile',
  ];

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final disableAnim = MediaQuery.disableAnimationsOf(context);
    final targetIndex = currentIndex.clamp(0, _icons.length - 1).toDouble();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: SizedBox(
        height: 64,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: targetIndex),
          duration: disableAnim
              ? Duration.zero
              : const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          builder: (_, animatedIndex, child) => CustomPaint(
            painter: HybridCradleDockPainter(
              normalizedIndex: animatedIndex,
              tabCount: _icons.length,
              capsuleFill: tokens.navCapsuleFill,
              capsuleBorder: tokens.navCapsuleBorder,
              topHairline: tokens.navTopHairline,
              dotColor: tokens.navActiveIcon,
              shadowColor: (tokens.isLight
                      ? const Color(0xFF3A2D1D)
                      : Colors.black)
                  .withValues(alpha: tokens.isLight ? 0.22 : 0.62),
              isLight: tokens.isLight,
            ),
            child: child,
          ),
          child: Padding(
            padding: const EdgeInsets.only(top: 7.0),
            child: Row(
              children: List.generate(_icons.length, (index) {
                final isCenter = index == 2;
                final isSelected = index == currentIndex;

                if (isCenter) {
                  return Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        onCenterActionTap?.call();
                      },
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          AnimatedContainer(
                            duration: disableAnim
                                ? Duration.zero
                                : const Duration(milliseconds: 200),
                            transform: Matrix4.translationValues(
                              0.0,
                              isSelected ? -2.5 : 0.0,
                              0.0,
                            ),
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: tokens.primaryAccent
                                  .withValues(alpha: 0.16),
                              border: Border.all(
                                color: tokens.primaryAccent
                                    .withValues(alpha: 0.65),
                                width: 1.15,
                              ),
                            ),
                            child: Icon(
                              isSelected ? _activeIcons[index] : _icons[index],
                              size: 18,
                              color: tokens.primaryAccent,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _labels[index],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: tokens.primaryAccent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onTapTab(index);
                    },
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AnimatedContainer(
                          duration: disableAnim
                              ? Duration.zero
                              : const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          transform: Matrix4.translationValues(
                            0.0,
                            isSelected ? -2.5 : 0.0,
                            0.0,
                          ),
                          child: Icon(
                            isSelected ? _activeIcons[index] : _icons[index],
                            size: isSelected ? 22 : 20.5,
                            color: isSelected
                                ? tokens.navActiveIcon
                                : tokens.navInactiveIcon,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _labels[index],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: AppTheme.fontDisplay,
                            fontSize: 9.5,
                            fontWeight:
                                isSelected ? FontWeight.w700 : FontWeight.w600,
                            color: isSelected
                                ? (tokens.isLight
                                    ? tokens.navActiveIcon
                                    : tokens.textPure)
                                : tokens.navInactiveIcon,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}
