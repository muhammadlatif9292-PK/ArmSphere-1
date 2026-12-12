import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Shared Titanium Shimmer Surface (WO-06).
///
/// Renders a dark Titanium Slate (`#14171D`) placeholder swept by a subtle
/// diagonal metallic highlight (`#242934`). Automatically degrades to a calm
/// static slate surface when `MediaQuery.disableAnimationsOf(context)` is true.
class TitaniumShimmerBox extends StatefulWidget {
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
  State<TitaniumShimmerBox> createState() => _TitaniumShimmerBoxState();
}

class _TitaniumShimmerBoxState extends State<TitaniumShimmerBox>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      _controller?.dispose();
      _controller = null;
    } else if (_controller == null) {
      _controller = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1400),
      )..repeat();
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final BorderRadius? radius = widget.shape == BoxShape.circle
        ? null
        : BorderRadius.circular(widget.borderRadius);

    Widget buildShell(Gradient? gradient) {
      return Semantics(
        label: widget.semanticLabel ?? 'Loading content',
        child: Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            shape: widget.shape,
            borderRadius: radius,
            color: gradient == null ? const Color(0xFF14171D) : null,
            gradient: gradient,
            border: Border.all(
              color: const Color(0x1EFFFFFF),
              width: 1.0,
            ),
          ),
        ),
      );
    }

    final controller = _controller;
    if (controller == null) {
      return buildShell(null);
    }

    return AnimatedBuilder(
      animation: controller,
      builder: (_, __) {
        final double slide = -1.6 + (controller.value * 3.2);
        return buildShell(
          LinearGradient(
            begin: Alignment(slide - 0.65, -0.35),
            end: Alignment(slide + 0.65, 0.35),
            colors: const [
              Color(0xFF14171D),
              Color(0xFF232834),
              Color(0xFF14171D),
            ],
            stops: const [0.0, 0.5, 1.0],
          ),
        );
      },
    );
  }
}

/// Drop-in Titanium Skeleton Placeholder used across Arena, Passport,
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
    return TitaniumShimmerBox(
      width: width,
      height: height ?? 36.0,
      borderRadius: borderRadius,
      shape: shape,
      semanticLabel: semanticLabel,
    );
  }
}

/// Structured Titanium Skeleton Loading List View (WO-06).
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
    return Semantics(
      label: semanticLabel ?? message ?? 'Loading content',
      child: ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        shrinkWrap: true,
        padding: padding ?? const EdgeInsets.all(AppTheme.space16),
        itemCount: itemCount.clamp(1, 6),
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (_, __) => TitaniumShimmerBox(
          width: double.infinity,
          height: cardHeight,
          borderRadius: AppTheme.radiusLarge,
        ),
      ),
    );
  }
}
