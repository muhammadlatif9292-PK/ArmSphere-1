import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../utils/reduced_motion.dart';

/// Inherited coordinator sharing ONE [AnimationController] across all descendant
/// [MythicShimmerPlaceholder] widgets on a screen or surface.
///
/// Eliminates per-card ticker proliferation while automatically stopping and
/// disposing the controller when [ReducedMotion.isReduced] is enabled.
class MythicShimmerScope extends StatefulWidget {
  final Widget child;
  final Duration period;

  const MythicShimmerScope({
    super.key,
    required this.child,
    this.period = const Duration(milliseconds: 1450),
  });

  /// Returns the shared shimmer progress [Animation], or `null` when no scope
  /// is mounted or reduced motion is active.
  static Animation<double>? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_MythicShimmerInherited>()
        ?.animation;
  }

  /// Returns `true` when wrapped inside an active [MythicShimmerScope].
  static bool hasScope(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<_MythicShimmerInherited>() !=
        null;
  }

  @override
  State<MythicShimmerScope> createState() => _MythicShimmerScopeState();
}

class _MythicShimmerScopeState extends State<MythicShimmerScope>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = ReducedMotion.isReduced(context);
    if (reduced) {
      _controller?.dispose();
      _controller = null;
    } else if (_controller == null) {
      _controller = AnimationController(
        vsync: this,
        duration: widget.period,
      )..repeat();
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    _controller = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _MythicShimmerInherited(
      animation: _controller,
      child: widget.child,
    );
  }
}

class _MythicShimmerInherited extends InheritedWidget {
  final Animation<double>? animation;

  const _MythicShimmerInherited({
    required this.animation,
    required super.child,
  });

  @override
  bool updateShouldNotify(_MythicShimmerInherited oldWidget) =>
      animation != oldWidget.animation;
}

/// Shared, lightweight Forged Mythic Slate shimmer placeholder.
///
/// When placed inside a [MythicShimmerScope], this widget creates ZERO
/// [AnimationController] instances of its own and synchronizes smoothly with
/// every sibling skeleton card. When reduced motion is active, renders a calm
/// matte obsidian surface (`#13161D`).
class MythicShimmerPlaceholder extends StatefulWidget {
  final double? width;
  final double height;
  final double borderRadius;
  final BoxShape shape;
  final String? semanticLabel;

  const MythicShimmerPlaceholder({
    super.key,
    this.width,
    this.height = 88.0,
    this.borderRadius = AppTheme.radiusMedium,
    this.shape = BoxShape.rectangle,
    this.semanticLabel,
  });

  const MythicShimmerPlaceholder.avatar({
    super.key,
    double size = 48.0,
    this.semanticLabel = 'Loading avatar',
  })  : width = size,
        height = size,
        borderRadius = 0,
        shape = BoxShape.circle;

  const MythicShimmerPlaceholder.line({
    super.key,
    this.width = 140.0,
    this.height = 14.0,
    this.borderRadius = 6.0,
    this.semanticLabel = 'Loading text',
  }) : shape = BoxShape.rectangle;

  const MythicShimmerPlaceholder.card({
    super.key,
    this.width = double.infinity,
    this.height = 104.0,
    this.borderRadius = AppTheme.radiusLarge,
    this.semanticLabel = 'Loading card',
  }) : shape = BoxShape.rectangle;

  @override
  State<MythicShimmerPlaceholder> createState() =>
      _MythicShimmerPlaceholderState();
}

class _MythicShimmerPlaceholderState extends State<MythicShimmerPlaceholder>
    with SingleTickerProviderStateMixin {
  AnimationController? _fallbackController;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = ReducedMotion.isReduced(context);
    final hasSharedScope = MythicShimmerScope.hasScope(context);

    if (reduced || hasSharedScope) {
      _fallbackController?.dispose();
      _fallbackController = null;
    } else if (_fallbackController == null) {
      _fallbackController = AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 1450),
      )..repeat();
    }
  }

  @override
  void dispose() {
    _fallbackController?.dispose();
    _fallbackController = null;
    super.dispose();
  }

  Widget _buildShell(ArmSphereThemeTokens tokens, Gradient? gradient) {
    final radius = widget.shape == BoxShape.circle
        ? null
        : BorderRadius.circular(widget.borderRadius);

    return Semantics(
      label: widget.semanticLabel ?? 'Loading content',
      child: Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          shape: widget.shape,
          borderRadius: radius,
          color: gradient == null ? tokens.shimmerBase : null,
          gradient: gradient,
          border: Border.all(
            color: tokens.cardBorder,
            width: 1.0,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);

    if (ReducedMotion.isReduced(context)) {
      return _buildShell(tokens, null);
    }

    final sharedAnimation = MythicShimmerScope.maybeOf(context);
    final activeAnimation = sharedAnimation ?? _fallbackController;
    if (activeAnimation == null) {
      return _buildShell(tokens, null);
    }

    return AnimatedBuilder(
      animation: activeAnimation,
      builder: (_, __) {
        final double slide = -1.6 + (activeAnimation.value * 3.2);
        return _buildShell(
          tokens,
          LinearGradient(
            begin: Alignment(slide - 0.65, -0.30),
            end: Alignment(slide + 0.65, 0.30),
            colors: <Color>[
              tokens.shimmerBase,
              tokens.shimmerHighlight,
              tokens.shimmerBase,
            ],
            stops: const <double>[0.0, 0.5, 1.0],
          ),
        );
      },
    );
  }
}
