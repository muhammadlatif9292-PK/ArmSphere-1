import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';
import '../utils/reduced_motion.dart';

/// WhatsApp-style full-screen photo & crest viewer.
///
/// Features:
/// - Smooth Hero entrance/exit (falls back cleanly when [heroTag] is omitted).
/// - Pinch-to-zoom (`InteractiveViewer`, 1.0x–4.0x) and double-tap zoom toggle.
/// - Vertical drag-down to dismiss with proportionally fading black backdrop.
/// - Graceful monogram fallback when no network image is available or loading fails.
/// - Zero `BackdropFilter` for smooth performance on low-end Android devices.
class FullScreenMediaViewer extends StatefulWidget {
  final String? imageUrl;
  final String? assetPath;
  final String title;
  final String? fallbackMonogram;
  final Object? heroTag;
  final String? actionLabel;
  final VoidCallback? onActionPressed;

  const FullScreenMediaViewer({
    super.key,
    this.imageUrl,
    this.assetPath,
    required this.title,
    this.fallbackMonogram,
    this.heroTag,
    this.actionLabel,
    this.onActionPressed,
  });

  static Future<void> show(
    BuildContext context, {
    String? imageUrl,
    String? assetPath,
    required String title,
    String? fallbackMonogram,
    Object? heroTag,
    String? actionLabel,
    VoidCallback? onActionPressed,
  }) {
    final reduced = ReducedMotion.isReduced(context);
    return Navigator.of(context, rootNavigator: true).push<void>(
      PageRouteBuilder<void>(
        opaque: false,
        barrierDismissible: true,
        barrierColor: Colors.transparent,
        transitionDuration:
            reduced ? Duration.zero : const Duration(milliseconds: 240),
        reverseTransitionDuration:
            reduced ? Duration.zero : const Duration(milliseconds: 200),
        pageBuilder: (_, __, ___) => FullScreenMediaViewer(
          imageUrl: imageUrl,
          assetPath: assetPath,
          title: title,
          fallbackMonogram: fallbackMonogram,
          heroTag: heroTag,
          actionLabel: actionLabel,
          onActionPressed: onActionPressed,
        ),
        transitionsBuilder: (_, animation, __, child) {
          if (reduced) return child;
          return FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
            child: child,
          );
        },
      ),
    );
  }

  @override
  State<FullScreenMediaViewer> createState() => _FullScreenMediaViewerState();
}

class _FullScreenMediaViewerState extends State<FullScreenMediaViewer>
    with SingleTickerProviderStateMixin {
  final TransformationController _transformCtrl = TransformationController();
  late final AnimationController _snapBackCtrl;
  Animation<double>? _snapBackAnim;
  double _dragOffsetY = 0.0;
  bool _isZoomed = false;

  @override
  void initState() {
    super.initState();
    _snapBackCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 190),
    )..addListener(() {
        final anim = _snapBackAnim;
        if (anim != null && mounted) {
          setState(() => _dragOffsetY = anim.value);
        }
      });
    _transformCtrl.addListener(_onTransformChanged);
  }

  void _onTransformChanged() {
    final scale = _transformCtrl.value.getMaxScaleOnAxis();
    final zoomed = scale > 1.04;
    if (zoomed != _isZoomed && mounted) {
      setState(() => _isZoomed = zoomed);
    }
  }

  void _toggleDoubleTapZoom(TapDownDetails details) {
    HapticFeedback.selectionClick();
    if (_isZoomed) {
      _transformCtrl.value = Matrix4.identity();
    } else {
      final pos = details.localPosition;
      const double scale = 2.4;
      final matrix = Matrix4.diagonal3Values(scale, scale, 1.0)
        ..setTranslationRaw(
          -pos.dx * (scale - 1.0),
          -pos.dy * (scale - 1.0),
          0.0,
        );
      _transformCtrl.value = matrix;
    }
  }

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    if (_isZoomed) return;
    setState(() {
      _dragOffsetY += details.delta.dy;
    });
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    if (_isZoomed) return;
    final velocity = details.primaryVelocity ?? 0.0;
    if (_dragOffsetY.abs() > 110 || velocity.abs() > 700) {
      Navigator.of(context).maybePop();
      return;
    }
    if (ReducedMotion.isReduced(context)) {
      setState(() => _dragOffsetY = 0.0);
      return;
    }
    _snapBackAnim = Tween<double>(begin: _dragOffsetY, end: 0.0).animate(
      CurvedAnimation(parent: _snapBackCtrl, curve: Curves.easeOutCubic),
    );
    _snapBackCtrl.forward(from: 0.0);
  }

  @override
  void dispose() {
    _transformCtrl.removeListener(_onTransformChanged);
    _transformCtrl.dispose();
    _snapBackCtrl.dispose();
    super.dispose();
  }

  Widget _buildFallbackMonogram(ArmSphereThemeTokens tokens) {
    final text = (widget.fallbackMonogram?.trim().isNotEmpty == true)
        ? widget.fallbackMonogram!.trim().toUpperCase()
        : (widget.title.trim().isNotEmpty
            ? widget.title.trim().substring(0, widget.title.trim().length >= 2 ? 2 : 1).toUpperCase()
            : 'AS');
    return Container(
      width: 240,
      height: 240,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: tokens.denseCardSurface,
        border: Border.all(
          color: tokens.primaryAccent.withValues(alpha: 0.65),
          width: 2.0,
        ),
      ),
      alignment: Alignment.center,
      child: Text(
        text.length > 4 ? text.substring(0, 4) : text,
        maxLines: 1,
        style: TextStyle(
          fontFamily: AppTheme.fontDisplay,
          fontSize: text.length >= 4 ? 44 : 58,
          fontWeight: FontWeight.w900,
          letterSpacing: 1.5,
          color: tokens.primaryAccentLight,
        ),
      ),
    );
  }

  Widget _buildMediaContent(ArmSphereThemeTokens tokens) {
    final url = widget.imageUrl?.trim() ?? '';
    final asset = widget.assetPath?.trim() ?? '';
    final hasNetwork =
        url.startsWith('https://') || url.startsWith('http://');

    if (hasNetwork) {
      return Image.network(
        url,
        fit: BoxFit.contain,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => _buildFallbackMonogram(tokens),
        loadingBuilder: (_, child, progress) {
          if (progress == null) return child;
          return SizedBox(
            width: 240,
            height: 240,
            child: Center(
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: tokens.primaryAccentLight,
              ),
            ),
          );
        },
      );
    }
    if (asset.isNotEmpty) {
      return Image.asset(
        asset,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => _buildFallbackMonogram(tokens),
      );
    }
    return _buildFallbackMonogram(tokens);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final dismissProgress = (_dragOffsetY.abs() / 280.0).clamp(0.0, 1.0);
    final backdropAlpha = (1.0 - dismissProgress * 0.72).clamp(0.18, 1.0);
    final contentScale = (1.0 - dismissProgress * 0.14).clamp(0.84, 1.0);

    final media = _buildMediaContent(tokens);
    final heroMedia = widget.heroTag != null
        ? Hero(tag: widget.heroTag!, child: media)
        : media;

    return Scaffold(
      key: const ValueKey<String>('full_screen_media_viewer'),
      backgroundColor: Colors.black.withValues(alpha: backdropAlpha),
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context).maybePop(),
              onDoubleTapDown: _toggleDoubleTapZoom,
              onDoubleTap: () {},
              onVerticalDragUpdate: _onVerticalDragUpdate,
              onVerticalDragEnd: _onVerticalDragEnd,
              child: Center(
                child: Transform.translate(
                  offset: Offset(0, _dragOffsetY),
                  child: Transform.scale(
                    scale: contentScale,
                    child: InteractiveViewer(
                      transformationController: _transformCtrl,
                      minScale: 1.0,
                      maxScale: 4.0,
                      panEnabled: _isZoomed,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 56,
                        ),
                        child: heroMedia,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            // Top Header
            Positioned(
              top: 6,
              left: 12,
              right: 12,
              child: Opacity(
                opacity: (1.0 - dismissProgress * 1.4).clamp(0.0, 1.0),
                child: Row(
                  children: [
                    IconButton(
                      key: const ValueKey<String>('media_viewer_close_btn'),
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Colors.white,
                        size: 26,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Optional bottom navigation action (e.g., View Passport)
            if (widget.actionLabel != null && widget.onActionPressed != null)
              Positioned(
                bottom: 24,
                left: 0,
                right: 0,
                child: Opacity(
                  opacity: (1.0 - dismissProgress * 1.4).clamp(0.0, 1.0),
                  child: Center(
                    child: OutlinedButton.icon(
                      key: const ValueKey<String>('media_viewer_action_btn'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: tokens.primaryAccentLight,
                        backgroundColor: Colors.black.withValues(alpha: 0.68),
                        side: BorderSide(
                          color: tokens.primaryAccent.withValues(alpha: 0.72),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 10,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                      onPressed: () {
                        Navigator.of(context).pop();
                        widget.onActionPressed?.call();
                      },
                      icon: const Icon(Icons.person_outline_rounded, size: 17),
                      label: Text(
                        widget.actionLabel!,
                        style: const TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w800,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
