import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'mythic_shimmer_placeholder.dart';

/// Shared Titanium / Forged Mythic Shimmer Surface (WO-06 / MYTH-01).
///
/// Delegates to [MythicShimmerPlaceholder], sharing a single coordinated
/// [AnimationController] whenever mounted inside a [MythicShimmerScope] and
/// degrading to a calm matte obsidian surface under reduced motion.
class TitaniumShimmerBox extends StatelessWidget {
  final double? width;
  final double height;
  final double borderRadius;
  final BoxShape shape;
  final String? semanticLabel;

  const TitaniumShimmerBox({
    super.key,
    this.width,
    this.height = 88.0,
    this.borderRadius = AppTheme.radiusMedium,
    this.shape = BoxShape.rectangle,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    return MythicShimmerPlaceholder(
      width: width,
      height: height,
      borderRadius: borderRadius,
      shape: shape,
      semanticLabel: semanticLabel,
    );
  }
}

/// Drop-in Skeleton Placeholder used across Arena, Passport,
/// Leaderboard, Discover, and Dossier surfaces.
class SkeletonPlaceholder extends StatelessWidget {
  final double? width;
  final double? height;
  final double borderRadius;
  final String? semanticLabel;
  final BoxShape shape;

  const SkeletonPlaceholder({
    super.key,
    this.width,
    this.height,
    this.borderRadius = AppTheme.radiusMedium,
    this.semanticLabel,
    this.shape = BoxShape.rectangle,
  });

  const SkeletonPlaceholder.avatar({
    super.key,
    double size = 48.0,
    this.semanticLabel = 'Loading profile avatar',
  })  : width = size,
        height = size,
        borderRadius = 0,
        shape = BoxShape.circle;

  const SkeletonPlaceholder.textLine({
    super.key,
    this.width = 120.0,
    this.height = 14.0,
    this.borderRadius = 6.0,
    this.semanticLabel = 'Loading text',
  }) : shape = BoxShape.rectangle;

  const SkeletonPlaceholder.card({
    super.key,
    this.width = double.infinity,
    this.height = 100.0,
    this.borderRadius = AppTheme.radiusMedium,
    this.semanticLabel = 'Loading card content',
  }) : shape = BoxShape.rectangle;

  @override
  Widget build(BuildContext context) {
    return MythicShimmerPlaceholder(
      width: width,
      height: height ?? 36.0,
      borderRadius: borderRadius,
      shape: shape,
      semanticLabel: semanticLabel,
    );
  }
}

/// Structured Forged Mythic Skeleton Loading List View (WO-06 / MYTH-01).
///
/// Wraps all placeholder cards inside a single [MythicShimmerScope] so the
/// entire surface animates with ONE coordinated controller instead of one
/// controller per card.
class CrystalScreenLoadingView extends StatelessWidget {
  final String? message;
  final int itemCount;
  final double cardHeight;
  final String? semanticLabel;
  final EdgeInsetsGeometry? padding;

  const CrystalScreenLoadingView({
    super.key,
    this.message,
    this.itemCount = 4,
    this.cardHeight = 96.0,
    this.semanticLabel,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    return MythicShimmerScope(
      child: Semantics(
        label: semanticLabel ?? message ?? 'Loading content',
        child: ListView.separated(
          physics: const NeverScrollableScrollPhysics(),
          shrinkWrap: true,
          padding: padding ?? const EdgeInsets.all(AppTheme.space16),
          itemCount: itemCount.clamp(1, 6),
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (_, __) => MythicShimmerPlaceholder(
            width: double.infinity,
            height: cardHeight,
            borderRadius: AppTheme.radiusLarge,
          ),
        ),
      ),
    );
  }
}
