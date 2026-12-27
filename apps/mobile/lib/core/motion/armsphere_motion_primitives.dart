import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../services/sensory_feedback_service.dart';
import '../theme/app_theme.dart';
import '../utils/reduced_motion.dart';
import '../widgets/main_shell_screen.dart';
import 'armsphere_glass_reflection.dart';
import 'armsphere_motion.dart';

/// Mechanical *Strap-Cinch* segmented toggle.
///
/// The active bezel cinches smoothly across with subtle mid-travel tension
/// (`200ms`, zero elastic slop) and triggers `selectionClick`. Honors
/// `MediaQuery.disableAnimationsOf(context)`.
class StrapCinchToggle<T> extends StatelessWidget {
  final List<T> items;
  final T selected;
  final String Function(T item) labelBuilder;
  final IconData Function(T item)? iconBuilder;
  final ValueChanged<T> onChanged;
  final double height;
  final Color? activeBorderColor;
  final Color? activeFillColor;
  final Color? activeTextColor;
  final EdgeInsetsGeometry padding;

  const StrapCinchToggle({
    super.key,
    required this.items,
    required this.selected,
    required this.labelBuilder,
    required this.onChanged,
    this.iconBuilder,
    this.height = 40.0,
    this.activeBorderColor,
    this.activeFillColor,
    this.activeTextColor,
    this.padding = const EdgeInsets.all(3),
  });

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final tokens = ArmSphereThemeTokens.of(context);
    final material = ArmSphereMotionMaterial.fromTokens(tokens);
    final reduced = ReducedMotion.isReduced(context);
    final int selectedIndex = items.indexOf(selected).clamp(0, items.length - 1);
    final double alignmentX = items.length == 1
        ? 0.0
        : -1.0 + (2.0 * selectedIndex / (items.length - 1));
    final Color effectiveActiveBorder =
        activeBorderColor ?? material.activeHighlight;
    final Color effectiveActiveFill =
        activeFillColor ?? material.activeHighlight.withValues(alpha: 0.18);
    final Color effectiveActiveText =
        activeTextColor ?? (tokens.isLight ? tokens.textPure : tokens.textPure);

    return Container(
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        color: tokens.recessedSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: tokens.cardBorder, width: 1.0),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final double slotWidth = constraints.maxWidth / items.length;
          return Stack(
            children: [
              AnimatedAlign(
                duration: reduced
                    ? Duration.zero
                    : ArmSphereMotion.everyday,
                curve: ArmSphereMotion.knuckleAlignCurve,
                alignment: Alignment(alignmentX, 0.0),
                child: FractionallySizedBox(
                  widthFactor: 1.0 / items.length,
                  heightFactor: 1.0,
                  child: Container(
                    decoration: BoxDecoration(
                      color: effectiveActiveFill,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: effectiveActiveBorder.withValues(alpha: 0.85),
                        width: 1.1,
                      ),
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (int i = 0; i < items.length; i++)
                    SizedBox(
                      width: slotWidth,
                      height: double.infinity,
                      child: _StrapCinchOption(
                        label: labelBuilder(items[i]),
                        icon: iconBuilder?.call(items[i]),
                        isSelected: i == selectedIndex,
                        activeColor: effectiveActiveText,
                        inactiveColor: tokens.textSecondary,
                        reduced: reduced,
                        onTap: () {
                          if (items[i] == selected) return;
                          SensoryFeedbackService.instance
                              .triggerHaptic(HapticFeedbackType.selection);
                          onChanged(items[i]);
                        },
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _StrapCinchOption extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool isSelected;
  final Color activeColor;
  final Color inactiveColor;
  final bool reduced;
  final VoidCallback onTap;

  const _StrapCinchOption({
    required this.label,
    required this.isSelected,
    required this.activeColor,
    required this.inactiveColor,
    required this.reduced,
    required this.onTap,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: AnimatedDefaultTextStyle(
              duration: reduced
                  ? Duration.zero
                  : ArmSphereMotion.micro,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 11.5,
                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                letterSpacing: 0.4,
                color: isSelected ? activeColor : inactiveColor,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(
                      icon,
                      size: 14,
                      color: isSelected ? activeColor : inactiveColor,
                    ),
                    const SizedBox(width: 4),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Visual state for [BiomechanicalPrimaryButton].
enum ActionButtonState { idle, loading, success, error }

/// Resistance-based primary CTA button with:
/// - Touch-down `0.97x` compression + top-rim darkening (`90ms`), zero-bounce release (`160ms`).
/// - Local touch-point light well inside the button surface.
/// - Strictly pointer-only magnetic pull (`<= 3.5px` inside `MouseRegion`, ZERO touch shift!).
/// - Fixed-width **Progress-to-Success Morph** (`idle` -> thin gold ring -> drawn checkmark)
///   and `2px` horizontal error micro-nudge on failure.
class BiomechanicalPrimaryButton extends StatefulWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final ActionButtonState state;
  final double height;
  final bool enablePointerMagnetism;
  final bool useGoldMetallic;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final BorderRadius borderRadius;
  final String? semanticLabel;

  const BiomechanicalPrimaryButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.state = ActionButtonState.idle,
    this.height = 50.0,
    this.enablePointerMagnetism = true,
    this.useGoldMetallic = true,
    this.backgroundColor,
    this.foregroundColor,
    this.borderRadius = const BorderRadius.all(Radius.circular(12)),
    this.semanticLabel,
  });

  @override
  State<BiomechanicalPrimaryButton> createState() =>
      _BiomechanicalPrimaryButtonState();
}

class _BiomechanicalPrimaryButtonState extends State<BiomechanicalPrimaryButton>
    with TickerProviderStateMixin {
  late final AnimationController _pressController;
  late final AnimationController _errorNudgeController;
  late final AnimationController _checkController;
  Offset _pointerOffset = Offset.zero;
  Offset? _hoverLocalPos;
  Offset? _touchLocalPos;
  bool _isPressed = false;
  bool _isHovered = false;
  bool _isFocused = false;

  @override
  void initState() {
    super.initState();
    _pressController = AnimationController(
      vsync: this,
      duration: ArmSphereMotion.pressDown,
      reverseDuration: ArmSphereMotion.pressRelease,
    );
    _errorNudgeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    _checkController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
      value: widget.state == ActionButtonState.success ? 1.0 : 0.0,
    );
  }

  @override
  void didUpdateWidget(covariant BiomechanicalPrimaryButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    final reduced = ReducedMotion.isReduced(context);
    if (widget.state == ActionButtonState.success &&
        oldWidget.state != ActionButtonState.success) {
      if (reduced) {
        _checkController.value = 1.0;
      } else {
        _checkController.forward(from: 0.0);
      }
      SensoryFeedbackService.instance.triggerHaptic(HapticFeedbackType.light);
    } else if (widget.state == ActionButtonState.error &&
        oldWidget.state != ActionButtonState.error) {
      if (!reduced) {
        _errorNudgeController.forward(from: 0.0);
      }
      SensoryFeedbackService.instance.triggerHaptic(HapticFeedbackType.medium);
    }
  }

  @override
  void dispose() {
    _pressController.dispose();
    _errorNudgeController.dispose();
    _checkController.dispose();
    super.dispose();
  }

  void _onHover(PointerHoverEvent event, BoxConstraints constraints) {
    if (!widget.enablePointerMagnetism ||
        event.kind == PointerDeviceKind.touch ||
        ReducedMotion.isReduced(context)) {
      return;
    }
    final center = Offset(constraints.maxWidth / 2, widget.height / 2);
    final delta = (event.localPosition - center) * 0.08;
    setState(() {
      _isHovered = true;
      _hoverLocalPos = event.localPosition;
      _pointerOffset = ArmSphereMotion.clampPointerMagnet(delta, maxShift: 3.5);
    });
  }

  void _onExit(PointerExitEvent event) {
    if (!_isHovered && _pointerOffset == Offset.zero) return;
    setState(() {
      _isHovered = false;
      _hoverLocalPos = null;
      _pointerOffset = Offset.zero;
    });
  }

  bool get _isInteractive =>
      widget.onPressed != null &&
      (widget.state == ActionButtonState.idle ||
          widget.state == ActionButtonState.error);

  void _handleDown(TapDownDetails details) {
    if (!_isInteractive) {
      return;
    }
    final reduced = ReducedMotion.isReduced(context);
    setState(() {
      _isPressed = true;
      _touchLocalPos = details.localPosition;
    });
    if (!reduced) {
      _pressController.forward();
    }
  }

  void _handleUp(TapUpDetails details) {
    final bool wasPressed = _isPressed;
    if (_isPressed) {
      setState(() => _isPressed = false);
      _pressController.reverse();
    }
    if (wasPressed && _isInteractive) {
      SensoryFeedbackService.instance.triggerHaptic(HapticFeedbackType.light);
      widget.onPressed!();
    }
  }

  void _activateFromKeyboard() {
    if (!_isInteractive) return;
    SensoryFeedbackService.instance.triggerHaptic(HapticFeedbackType.light);
    widget.onPressed!();
  }

  void _handleCancel() {
    if (_isPressed) {
      setState(() => _isPressed = false);
      _pressController.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final reduced = ReducedMotion.isReduced(context);
    final bool isInteractive = _isInteractive;
    final bool isError = widget.state == ActionButtonState.error;
    final bool isSuccess = widget.state == ActionButtonState.success;

    final Color effectiveFg = widget.foregroundColor ??
        (isInteractive || isSuccess
            ? (widget.useGoldMetallic ? const Color(0xFF0E0A06) : tokens.textPure)
            : tokens.textMuted);

    final Color borderColor = _isFocused && isInteractive
        ? tokens.primaryAccentLight
        : isError
            ? tokens.combatCrimson.withValues(alpha: 0.9)
            : (isSuccess
                ? tokens.semanticEmerald.withValues(alpha: 0.85)
                : (isInteractive && widget.useGoldMetallic
                    ? const Color(0x8CF5DC93)
                    : tokens.cardBorder));

    final Gradient? fillGradient = (isInteractive || isSuccess) &&
            widget.useGoldMetallic &&
            widget.backgroundColor == null
        ? LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: isSuccess
                ? <Color>[
                    tokens.semanticEmerald,
                    tokens.semanticEmerald.withValues(alpha: 0.86),
                  ]
                : <Color>[
                    _isPressed
                        ? const Color(0xFFD5B05A)
                        : const Color(0xFFE8C46A),
                    _isPressed
                        ? const Color(0xFFB58B34)
                        : const Color(0xFFC99D42),
                  ],
          )
        : null;

    final Color solidBg = widget.backgroundColor ??
        (isInteractive ? tokens.cardSurface : tokens.recessedSurface);

    Widget stateBody;
    switch (widget.state) {
      case ActionButtonState.loading:
        stateBody = SizedBox(
          key: const ValueKey<String>('bio_btn_loading'),
          width: 20,
          height: 20,
          child: CircularProgressIndicator(
            strokeWidth: 2.2,
            color: widget.foregroundColor ??
                (widget.useGoldMetallic
                    ? const Color(0xFF0E0A06)
                    : tokens.primaryAccent),
          ),
        );
        break;
      case ActionButtonState.success:
        stateBody = SizedBox(
          key: const ValueKey<String>('bio_btn_success'),
          width: 22,
          height: 22,
          child: AnimatedBuilder(
            animation: _checkController,
            builder: (_, __) => CustomPaint(
              painter: _CheckDrawPainter(
                progress: reduced ? 1.0 : _checkController.value,
                color: effectiveFg,
                strokeWidth: 2.6,
              ),
            ),
          ),
        );
        break;
      case ActionButtonState.idle:
      case ActionButtonState.error:
        stateBody = Row(
          key: const ValueKey<String>('bio_btn_label'),
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.icon != null) ...[
              Icon(widget.icon, size: 18, color: effectiveFg),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                  letterSpacing: 0.35,
                  color: effectiveFg,
                ),
              ),
            ),
          ],
        );
        break;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        return FocusableActionDetector(
          enabled: isInteractive,
          mouseCursor: isInteractive
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          onShowFocusHighlight: (focused) {
            if (_isFocused != focused && mounted) {
              setState(() => _isFocused = focused);
            }
          },
          actions: <Type, Action<Intent>>{
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                _activateFromKeyboard();
                return null;
              },
            ),
            ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
              onInvoke: (_) {
                _activateFromKeyboard();
                return null;
              },
            ),
          },
          child: MouseRegion(
            cursor: isInteractive
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            onHover: (e) => _onHover(e, constraints),
            onExit: _onExit,
            child: Semantics(
              button: true,
              enabled: isInteractive,
              focusable: isInteractive,
              focused: _isFocused,
              label: widget.semanticLabel ?? widget.label,
              child: AnimatedContainer(
                duration:
                    reduced ? Duration.zero : const Duration(milliseconds: 140),
                curve: ArmSphereMotion.knuckleAlignCurve,
                transform: Matrix4.translationValues(
                  _pointerOffset.dx,
                  _pointerOffset.dy,
                  0,
                ),
                child: AnimatedBuilder(
                  animation: Listenable.merge([
                    _pressController,
                    _errorNudgeController,
                  ]),
                  builder: (context, child) {
                    final double scale = reduced
                        ? 1.0
                        : (1.0 - (_pressController.value * 0.03));
                    final double errT = _errorNudgeController.value;
                    final double errDx = (!reduced && errT > 0.0 && errT < 1.0)
                        ? math.sin(errT * math.pi * 4) * 2.0 * (1.0 - errT)
                        : 0.0;
                    return Transform.translate(
                      offset: Offset(errDx, 0),
                      child: Transform.scale(scale: scale, child: child),
                    );
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: _handleDown,
                    onTapUp: _handleUp,
                    onTapCancel: _handleCancel,
                    child: ClipRRect(
                      borderRadius: widget.borderRadius,
                      child: Container(
                        height: widget.height,
                        decoration: BoxDecoration(
                          color: fillGradient == null ? solidBg : null,
                          gradient: fillGradient,
                          borderRadius: widget.borderRadius,
                          border: Border.all(
                            color: borderColor,
                            width: _isFocused && isInteractive ? 2.0 : 1.0,
                          ),
                        ),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            if (_isHovered &&
                                _hoverLocalPos != null &&
                                !_isPressed &&
                                !reduced &&
                                isInteractive)
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: CustomPaint(
                                    painter: GlassReflectionPainter(
                                      focalPoint: _hoverLocalPos!,
                                      isLight: tokens.isLight,
                                      intensity: widget.useGoldMetallic ? 1.15 : 0.95,
                                    ),
                                  ),
                                ),
                              ),
                            if (_isPressed &&
                                _touchLocalPos != null &&
                                !reduced)
                              Positioned.fill(
                                child: CustomPaint(
                                  painter: _TouchLightWellPainter(
                                    center: _touchLocalPos!,
                                    color:
                                        Colors.black.withValues(alpha: 0.16),
                                  ),
                                ),
                              ),
                            if (widget.useGoldMetallic && isInteractive)
                              Positioned(
                                top: 0,
                                left: 12,
                                right: 12,
                                height: 1,
                                child: ColoredBox(
                                  color: _isPressed
                                      ? const Color(0x40F5DC93)
                                      : const Color(0x8CF5DC93),
                                ),
                              ),
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 14),
                              child: AnimatedSwitcher(
                                duration: ArmSphereMotion.resolveFade(
                                  context,
                                  const Duration(milliseconds: 160),
                                ),
                                child: stateBody,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CheckDrawPainter extends CustomPainter {
  final double progress;
  final Color color;
  final double strokeWidth;

  const _CheckDrawPainter({
    required this.progress,
    required this.color,
    this.strokeWidth = 2.4,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final p = progress.clamp(0.0, 1.0);
    if (p <= 0.0) return;
    final path = Path()
      ..moveTo(size.width * 0.18, size.height * 0.54)
      ..lineTo(size.width * 0.42, size.height * 0.78)
      ..lineTo(size.width * 0.84, size.height * 0.26);
    final metrics = path.computeMetrics().toList();
    if (metrics.isEmpty) return;
    final extract = metrics.first.extractPath(0, metrics.first.length * p);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(extract, paint);
  }

  @override
  bool shouldRepaint(covariant _CheckDrawPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

class _TouchLightWellPainter extends CustomPainter {
  final Offset center;
  final Color color;

  const _TouchLightWellPainter({required this.center, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final radius = math.max(size.width, size.height) * 0.55;
    final rect = Offset.zero & size;
    final paint = Paint()
      ..shader = RadialGradient(
        colors: [color, color.withValues(alpha: 0.0)],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawRect(rect, paint);
  }

  @override
  bool shouldRepaint(covariant _TouchLightWellPainter oldDelegate) =>
      oldDelegate.center != center || oldDelegate.color != color;
}

/// *Tension Hold* Ring (`560ms`) — traces a razor-thin gold arc around [child]
/// while pressed. Lifting early cancels cleanly; completing triggers
/// `selectionClick` + [onHoldComplete]. Always keeps [onTap] functional.
class TensionHoldRing extends StatefulWidget {
  final Widget child;
  final VoidCallback onHoldComplete;
  final VoidCallback? onTap;
  final Duration duration;
  final BorderRadius borderRadius;
  final Color? ringColor;

  const TensionHoldRing({
    super.key,
    required this.child,
    required this.onHoldComplete,
    this.onTap,
    this.duration = ArmSphereMotion.tensionHold,
    this.borderRadius = const BorderRadius.all(Radius.circular(999)),
    this.ringColor,
  });

  @override
  State<TensionHoldRing> createState() => _TensionHoldRingState();
}

class _TensionHoldRingState extends State<TensionHoldRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        SensoryFeedbackService.instance
            .triggerHaptic(HapticFeedbackType.selection);
        widget.onHoldComplete();
        _controller.reset();
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _startHold() {
    if (ReducedMotion.isReduced(context)) return;
    _controller.forward(from: 0.0);
  }

  void _cancelHold() {
    if (_controller.isAnimating || _controller.value > 0.0) {
      _controller.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final Color color = widget.ringColor ?? tokens.primaryAccentLight;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onLongPressStart: (_) => _startHold(),
      onLongPressEnd: (_) => _cancelHold(),
      onLongPressCancel: _cancelHold,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          return CustomPaint(
            foregroundPainter: _controller.value > 0.0
                ? _TensionRingPainter(
                    progress: _controller.value,
                    color: color,
                    borderRadius: widget.borderRadius,
                  )
                : null,
            child: child,
          );
        },
        child: widget.child,
      ),
    );
  }
}

class _TensionRingPainter extends CustomPainter {
  final double progress;
  final Color color;
  final BorderRadius borderRadius;

  const _TensionRingPainter({
    required this.progress,
    required this.color,
    required this.borderRadius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0 || progress <= 0.0) return;
    final rrect = borderRadius.toRRect(Offset.zero & size).deflate(0.9);
    final path = Path()..addRRect(rrect);
    final metrics = path.computeMetrics().toList();
    if (metrics.isEmpty) return;
    final metric = metrics.first;
    final extract = metric.extractPath(0, metric.length * progress.clamp(0.0, 1.0));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(extract, paint);
  }

  @override
  bool shouldRepaint(covariant _TensionRingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

/// *Chalk-Trace Centerline Divider* — hairline gold/silver rule drawing
/// symmetrically outward from dead-center (`0 -> 100%`, `260ms`).
class ChalkTraceDivider extends StatefulWidget {
  final Color? color;
  final double thickness;
  final double maxWidth;
  final Duration duration;
  final Duration delay;
  final bool animate;

  const ChalkTraceDivider({
    super.key,
    this.color,
    this.thickness = 1.0,
    this.maxWidth = double.infinity,
    this.duration = ArmSphereMotion.chalkTrace,
    this.delay = Duration.zero,
    this.animate = true,
  });

  @override
  State<ChalkTraceDivider> createState() => _ChalkTraceDividerState();
}

class _ChalkTraceDividerState extends State<ChalkTraceDivider>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Timer? _delayTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!widget.animate || ReducedMotion.isReduced(context)) {
        _controller.value = 1.0;
      } else if (widget.delay > Duration.zero) {
        _delayTimer = Timer(widget.delay, () {
          if (mounted) _controller.forward();
        });
      } else {
        _controller.forward();
      }
    });
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final material = ArmSphereMotionMaterial.of(context);
    final Color lineColor = widget.color ?? material.specularHighlight;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final double t = ReducedMotion.isReduced(context)
            ? 1.0
            : ArmSphereMotion.torqueMassCurve.transform(_controller.value);
        return Align(
          alignment: Alignment.center,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: widget.maxWidth),
            child: FractionallySizedBox(
              widthFactor: t.clamp(0.0, 1.0),
              child: Container(
                height: widget.thickness,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      lineColor.withValues(alpha: 0.0),
                      lineColor.withValues(alpha: 0.72),
                      lineColor.withValues(alpha: 0.0),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// *Wax-Seal Authority Stamp* (`1.18 -> 1.0`, `220ms`) for official seals,
/// approvals, and verified credentials.
///
/// Passive mount displays (`playHaptic: false`, default) stay silent so
/// reopening an already-verified screen never buzzes the athlete's hand.
class WaxSealAuthorityStamp extends StatefulWidget {
  final Widget child;
  final bool triggerOnMount;
  final int triggerKey;
  final bool playHaptic;

  const WaxSealAuthorityStamp({
    super.key,
    required this.child,
    this.triggerOnMount = true,
    this.triggerKey = 0,
    this.playHaptic = false,
  });

  @override
  State<WaxSealAuthorityStamp> createState() => _WaxSealAuthorityStampState();
}

class _WaxSealAuthorityStampState extends State<WaxSealAuthorityStamp>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.triggerOnMount && !ReducedMotion.isReduced(context)) {
        _fire(emitHaptic: widget.playHaptic);
      } else {
        _controller.value = 1.0;
      }
    });
  }

  void _fire({required bool emitHaptic}) {
    _controller.forward(from: 0.0).then((_) {
      if (mounted && emitHaptic) {
        SensoryFeedbackService.instance.triggerHaptic(HapticFeedbackType.medium);
      }
    });
  }

  @override
  void didUpdateWidget(covariant WaxSealAuthorityStamp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerKey != oldWidget.triggerKey &&
        !ReducedMotion.isReduced(context)) {
      _fire(emitHaptic: widget.playHaptic);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = ReducedMotion.isReduced(context);
    if (reduced) return widget.child;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final t = ArmSphereMotion.deadStopCurve.transform(_controller.value);
        final scale = 1.18 - (0.18 * t);
        final opacity = (t * 2.2).clamp(0.0, 1.0);
        return Opacity(
          opacity: opacity,
          child: Transform.scale(scale: scale, child: child),
        );
      },
      child: widget.child,
    );
  }
}

/// *Brushed Chalk-Mist Release* — `4` ultra-fine horizontal translucent mist
/// streaks sweeping `18px` outward and fading over `380ms` (cool magnesium in
/// Classic Arena, warm golden ash in Forged Mythic). ZERO chunky particle dots!
class BrushedChalkMistRelease extends StatefulWidget {
  final int triggerKey;
  final double width;
  final double height;

  const BrushedChalkMistRelease({
    super.key,
    required this.triggerKey,
    this.width = 220,
    this.height = 48,
  });

  @override
  State<BrushedChalkMistRelease> createState() =>
      _BrushedChalkMistReleaseState();
}

class _BrushedChalkMistReleaseState extends State<BrushedChalkMistRelease>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: ArmSphereMotion.chalkMistRelease,
    );
    if (widget.triggerKey > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !ReducedMotion.isReduced(context)) {
          _controller.forward(from: 0.0);
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant BrushedChalkMistRelease oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerKey != oldWidget.triggerKey &&
        widget.triggerKey > 0 &&
        !ReducedMotion.isReduced(context)) {
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (ReducedMotion.isReduced(context)) return const SizedBox.shrink();
    final material = ArmSphereMotionMaterial.of(context);
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (_, __) {
          final p = _controller.value;
          if (p <= 0.0 || p >= 1.0) return const SizedBox.shrink();
          return CustomPaint(
            size: Size(widget.width, widget.height),
            painter: _ChalkMistStreakPainter(
              progress: p,
              color: material.chalkMistColor,
            ),
          );
        },
      ),
    );
  }
}

class _ChalkMistStreakPainter extends CustomPainter {
  final double progress;
  final Color color;

  const _ChalkMistStreakPainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final eased = ArmSphereMotion.knuckleAlignCurve.transform(progress);
    final alpha = (1.0 - progress).clamp(0.0, 1.0);
    final double sweep = 18.0 * eased;
    final List<({double y, double len, double stroke, int dir})> wisps = [
      (y: size.height * 0.24, len: size.width * 0.34, stroke: 1.4, dir: -1),
      (y: size.height * 0.44, len: size.width * 0.46, stroke: 1.0, dir: 1),
      (y: size.height * 0.62, len: size.width * 0.30, stroke: 1.2, dir: -1),
      (y: size.height * 0.80, len: size.width * 0.42, stroke: 0.9, dir: 1),
    ];

    for (final wisp in wisps) {
      final double startX = wisp.dir > 0
          ? size.width * 0.54 + sweep
          : size.width * 0.46 - sweep;
      final double endX = startX + (wisp.dir * wisp.len * (0.55 + 0.45 * eased));
      final rect = Rect.fromPoints(
        Offset(math.min(startX, endX), wisp.y - wisp.stroke),
        Offset(math.max(startX, endX), wisp.y + wisp.stroke),
      );
      final paint = Paint()
        ..strokeWidth = wisp.stroke
        ..strokeCap = StrokeCap.round
        ..shader = LinearGradient(
          colors: [
            color.withValues(alpha: 0.0),
            color.withValues(alpha: alpha * 0.85),
            color.withValues(alpha: 0.0),
          ],
        ).createShader(rect);
      canvas.drawLine(Offset(startX, wisp.y), Offset(endX, wisp.y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _ChalkMistStreakPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

/// *Hydraulic Accordion* (`220ms`) — clean height expand/collapse with
/// crisp chevron rotation and zero bounce.
class HydraulicAccordion extends StatelessWidget {
  final bool isExpanded;
  final Widget child;

  const HydraulicAccordion({
    super.key,
    required this.isExpanded,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedSize(
      duration: ArmSphereMotion.resolve(context, ArmSphereMotion.accordion),
      curve: ArmSphereMotion.knuckleAlignCurve,
      alignment: Alignment.topCenter,
      child: isExpanded
          ? AnimatedOpacity(
              duration: ArmSphereMotion.resolveFade(
                context,
                const Duration(milliseconds: 180),
              ),
              opacity: isExpanded ? 1.0 : 0.0,
              child: child,
            )
          : const SizedBox(width: double.infinity, height: 0),
    );
  }
}

/// Controlled settle dialog (`0.96 -> 1.0`, `190ms`) over smoked obsidian.
Future<T?> showArmSphereDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  String? barrierLabel,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: barrierLabel ?? 'Dismiss',
    barrierColor: AppTheme.overlayG6Barrier,
    transitionDuration: ArmSphereMotion.resolve(
      context,
      ArmSphereMotion.dialogSettle,
    ),
    pageBuilder: (dialogCtx, _, __) => builder(dialogCtx),
    transitionBuilder: (dialogCtx, anim, _, child) {
      if (ReducedMotion.isReduced(dialogCtx)) return child;
      final curved = CurvedAnimation(
        parent: anim,
        curve: ArmSphereMotion.knuckleAlignCurve,
        reverseCurve: ArmSphereMotion.popReverseCurve,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Weighted drag-responsive bottom sheet wrapper (`280ms`, 1:1 thumb drag to dismiss).
class WeightedDragSheet extends StatefulWidget {
  final Widget child;
  final VoidCallback? onDismiss;

  const WeightedDragSheet({
    super.key,
    required this.child,
    this.onDismiss,
  });

  @override
  State<WeightedDragSheet> createState() => _WeightedDragSheetState();
}

class _WeightedDragSheetState extends State<WeightedDragSheet> {
  double _dragOffset = 0.0;

  @override
  Widget build(BuildContext context) {
    final reduced = ReducedMotion.isReduced(context);
    return GestureDetector(
      onVerticalDragUpdate: (details) {
        if (details.delta.dy > 0 || _dragOffset > 0) {
          setState(() {
            _dragOffset = (_dragOffset + details.delta.dy).clamp(0.0, 260.0);
          });
        }
      },
      onVerticalDragEnd: (details) {
        if (_dragOffset > 96 || (details.primaryVelocity ?? 0) > 650) {
          if (widget.onDismiss != null) {
            widget.onDismiss!();
          } else {
            Navigator.of(context).maybePop();
          }
        } else {
          setState(() => _dragOffset = 0.0);
        }
      },
      child: AnimatedContainer(
        duration: _dragOffset > 0 || reduced
            ? Duration.zero
            : ArmSphereMotion.sheetSettle,
        curve: ArmSphereMotion.torqueMassCurve,
        transform: Matrix4.translationValues(0, _dragOffset, 0),
        child: widget.child,
      ),
    );
  }
}

/// Restrained `1.8s` *Heartbeat* ring that automatically stops under reduced
/// motion or when `TickerMode` is disabled (off-screen tabs).
class HeartbeatLiveRing extends StatefulWidget {
  final Widget child;
  final Color? color;
  final double maxScale;
  final bool active;

  const HeartbeatLiveRing({
    super.key,
    required this.child,
    this.color,
    this.maxScale = 1.28,
    this.active = true,
  });

  @override
  State<HeartbeatLiveRing> createState() => _HeartbeatLiveRingState();
}

class _HeartbeatLiveRingState extends State<HeartbeatLiveRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: ArmSphereMotion.heartbeatPeriod,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncRunning();
  }

  @override
  void didUpdateWidget(covariant HeartbeatLiveRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _syncRunning();
  }

  void _syncRunning() {
    final bool shouldRun = widget.active &&
        TickerMode.of(context) &&
        !ReducedMotion.isReduced(context);
    if (shouldRun && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!shouldRun && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 0.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active || ReducedMotion.isReduced(context)) {
      return widget.child;
    }
    final Color ringColor =
        widget.color ?? ArmSphereThemeTokens.of(context).primaryAccent;
    return Stack(
      alignment: Alignment.center,
      children: [
        IgnorePointer(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (_, __) {
              final p = Curves.easeOut.transform(_controller.value);
              return Transform.scale(
                scale: 1.0 + (widget.maxScale - 1.0) * p,
                child: Opacity(
                  opacity: ((1.0 - p) * 0.42).clamp(0.0, 0.42),
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: ringColor, width: 1.2),
                    ),
                    child: Opacity(opacity: 0.0, child: widget.child),
                  ),
                ),
              );
            },
          ),
        ),
        widget.child,
      ],
    );
  }
}

/// Single-pass angled specular catchlight sweeping *once* across metallic
/// crests, `#1` podium crowns, or featured hero cards. Never loops forever.
class SpecularCatchlightPass extends StatefulWidget {
  final Widget child;
  final Duration duration;
  final Duration delay;
  final bool enabled;
  final BorderRadius borderRadius;

  const SpecularCatchlightPass({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 560),
    this.delay = const Duration(milliseconds: 120),
    this.enabled = true,
    this.borderRadius = const BorderRadius.all(Radius.circular(16)),
  });

  @override
  State<SpecularCatchlightPass> createState() => _SpecularCatchlightPassState();
}

class _SpecularCatchlightPassState extends State<SpecularCatchlightPass>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Timer? _delayTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.enabled || ReducedMotion.isReduced(context)) {
        return;
      }
      _delayTimer = Timer(widget.delay, () {
        if (mounted) _controller.forward(from: 0.0);
      });
    });
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || ReducedMotion.isReduced(context)) {
      return widget.child;
    }
    final material = ArmSphereMotionMaterial.of(context);
    return Stack(
      children: [
        widget.child,
        Positioned.fill(
          child: IgnorePointer(
            child: ClipRRect(
              borderRadius: widget.borderRadius,
              child: AnimatedBuilder(
                animation: _controller,
                builder: (_, __) {
                  final v = _controller.value;
                  if (v <= 0.0 || v >= 1.0) return const SizedBox.shrink();
                  final slide = -1.6 + (v * 3.2);
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment(slide - 0.35, -0.8),
                        end: Alignment(slide + 0.35, 0.8),
                        colors: [
                          material.specularHighlight.withValues(alpha: 0.0),
                          material.specularHighlight.withValues(alpha: 0.22),
                          material.specularHighlight.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// *Grip-Lock Crest* — two opposing half-crest arcs glide horizontally inward
/// and clasp tightly (`420ms`) when creating or joining a team.
///
/// Passive mounts stay silent (`playHaptic: false` by default) so existing
/// team members are never buzzed when simply opening their team page.
class GripLockCrestAnimation extends StatefulWidget {
  final Widget child;
  final int triggerKey;
  final bool playHaptic;

  const GripLockCrestAnimation({
    super.key,
    required this.child,
    this.triggerKey = 0,
    this.playHaptic = false,
  });

  @override
  State<GripLockCrestAnimation> createState() => _GripLockCrestAnimationState();
}

class _GripLockCrestAnimationState extends State<GripLockCrestAnimation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: ArmSphereMotion.gripLockCrest,
    );
    if (widget.triggerKey > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !ReducedMotion.isReduced(context)) {
          _fire(emitHaptic: widget.playHaptic);
        }
      });
    }
  }

  void _fire({required bool emitHaptic}) {
    _controller.forward(from: 0.0).then((_) {
      if (mounted && emitHaptic) {
        SensoryFeedbackService.instance.triggerHaptic(HapticFeedbackType.medium);
      }
    });
  }

  @override
  void didUpdateWidget(covariant GripLockCrestAnimation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerKey != oldWidget.triggerKey &&
        !ReducedMotion.isReduced(context)) {
      _fire(emitHaptic: widget.playHaptic);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final material = ArmSphereMotionMaterial.of(context);
    if (ReducedMotion.isReduced(context)) return widget.child;
    return AnimatedBuilder(
      animation: _controller,
      builder: (_, child) {
        final p = _controller.value;
        if (p <= 0.0 || p >= 1.0) return child!;
        final eased = ArmSphereMotion.torqueMassCurve.transform(p);
        final sep = 18.0 * (1.0 - eased);
        return Stack(
          alignment: Alignment.center,
          children: [
            child!,
            IgnorePointer(
              child: CustomPaint(
                size: const Size(84, 84),
                painter: _GripLockArcsPainter(
                  separation: sep,
                  alpha: (1.0 - ((p - 0.7).clamp(0.0, 0.3) / 0.3)).clamp(0.0, 1.0),
                  color: material.specularHighlight,
                ),
              ),
            ),
          ],
        );
      },
      child: widget.child,
    );
  }
}

class _GripLockArcsPainter extends CustomPainter {
  final double separation;
  final double alpha;
  final Color color;

  const _GripLockArcsPainter({
    required this.separation,
    required this.alpha,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..color = color.withValues(alpha: alpha * 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      rect.shift(Offset(-separation, 0)),
      math.pi * 0.65,
      math.pi * 0.7,
      false,
      paint,
    );
    canvas.drawArc(
      rect.shift(Offset(separation, 0)),
      -math.pi * 0.35,
      math.pi * 0.7,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _GripLockArcsPainter oldDelegate) =>
      oldDelegate.separation != separation || oldDelegate.alpha != alpha;
}

/// Composed cold-load arrival item (`8px` vertical settle, optional `35ms`
/// index stagger). Never blocks cached content and bypasses on reduced motion.
class ComposedEntranceItem extends StatefulWidget {
  final Widget child;
  final int index;
  final bool enabled;
  final double offsetY;
  final Duration staggerStep;
  final Duration duration;

  const ComposedEntranceItem({
    super.key,
    required this.child,
    this.index = 0,
    this.enabled = true,
    this.offsetY = 8.0,
    this.staggerStep = const Duration(milliseconds: 35),
    this.duration = const Duration(milliseconds: 260),
  });

  @override
  State<ComposedEntranceItem> createState() => _ComposedEntranceItemState();
}

class _ComposedEntranceItemState extends State<ComposedEntranceItem>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    if (!widget.enabled) {
      _controller.value = 1.0;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ReducedMotion.isReduced(context)) {
        _controller.value = 1.0;
        return;
      }
      final delay = widget.staggerStep * widget.index.clamp(0, 6);
      if (delay > Duration.zero) {
        _timer = Timer(delay, () {
          if (mounted) _controller.forward();
        });
      } else {
        _controller.forward();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || ReducedMotion.isReduced(context)) {
      return widget.child;
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (_, child) {
        final t = ArmSphereMotion.knuckleAlignCurve.transform(_controller.value);
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, widget.offsetY * (1.0 - t)),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// *28-Inch Pin-Line* vertical scroll progress rail with milestone tick notches.
class PinLineScrollRail extends StatelessWidget {
  final double progress;
  final int milestones;
  final Color? color;

  const PinLineScrollRail({
    super.key,
    required this.progress,
    this.milestones = 5,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final Color accent = color ?? tokens.primaryAccent;
    final double p = progress.clamp(0.0, 1.0);
    return IgnorePointer(
      child: SizedBox(
        width: 8,
        height: 112,
        child: CustomPaint(
          painter: _PinLinePainter(
            progress: p,
            milestones: milestones,
            trackColor: tokens.cardBorder,
            activeColor: accent,
          ),
        ),
      ),
    );
  }
}

class _PinLinePainter extends CustomPainter {
  final double progress;
  final int milestones;
  final Color trackColor;
  final Color activeColor;

  const _PinLinePainter({
    required this.progress,
    required this.milestones,
    required this.trackColor,
    required this.activeColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width * 0.5;
    final trackPaint = Paint()
      ..color = trackColor
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(x, 0), Offset(x, size.height), trackPaint);

    final fillPaint = Paint()
      ..color = activeColor
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(x, 0), Offset(x, size.height * progress), fillPaint);

    final count = milestones.clamp(2, 10);
    for (int i = 0; i < count; i++) {
      final frac = i / (count - 1);
      final y = size.height * frac;
      final reached = progress >= frac - 0.02;
      final tickPaint = Paint()
        ..color = reached ? activeColor : trackColor
        ..strokeWidth = reached ? 1.5 : 1.0;
      canvas.drawLine(Offset(x - 3, y), Offset(x + 3, y), tickPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _PinLinePainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.activeColor != activeColor;
}

/// Lateral *Right ↔ Left* arm orientation settle (`±5px` horizontal shift,
/// `200ms`, zero bounce).
///
/// Physically honest correction: switching between Right Arm and Left Arm is
/// a **lateral handedness change**, NOT pronation or supination (which refers
/// to forearm rotation around one arm's radius/ulna axis). Therefore we use a
/// crisp side-to-side settle instead of a misleading Y-axis twist.
class PronationAxisRoll extends StatelessWidget {
  final bool isRightArm;
  final Widget child;

  const PronationAxisRoll({
    super.key,
    required this.isRightArm,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final reduced = ReducedMotion.isReduced(context);
    if (reduced) return child;
    return TweenAnimationBuilder<double>(
      key: ValueKey<bool>(isRightArm),
      tween: Tween<double>(
        begin: isRightArm ? 5.0 : -5.0,
        end: 0.0,
      ),
      duration: ArmSphereMotion.everyday,
      curve: ArmSphereMotion.torqueMassCurve,
      builder: (_, dx, inner) {
        return Transform.translate(
          offset: Offset(dx, 0),
          child: inner,
        );
      },
      child: child,
    );
  }
}

/// Vertical tabular numeral cross-roll for `Right ↔ Left` ELO or `Metric ↔ Imperial`
/// value transitions. Never counts from `0` — transitions directly between real values.
class TabularRollText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final int direction;

  const TabularRollText(
    this.text, {
    super.key,
    this.style,
    this.direction = 1,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = (style ?? DefaultTextStyle.of(context).style).copyWith(
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
    final reduced = ReducedMotion.isReduced(context);
    if (reduced) {
      return Text(text, style: effectiveStyle, maxLines: 1, overflow: TextOverflow.ellipsis);
    }
    return ClipRect(
      child: AnimatedSwitcher(
        duration: ArmSphereMotion.pronationSwitch,
        switchInCurve: ArmSphereMotion.torqueMassCurve,
        switchOutCurve: ArmSphereMotion.popReverseCurve,
        transitionBuilder: (child, anim) {
          final isIncoming = child.key == ValueKey<String>(text);
          final double beginY = isIncoming ? 0.35 * direction : -0.35 * direction;
          return FadeTransition(
            opacity: anim,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: Offset(0, beginY),
                end: Offset.zero,
              ).animate(anim),
              child: child,
            ),
          );
        },
        child: Text(
          text,
          key: ValueKey<String>(text),
          style: effectiveStyle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}

/// *Receipt Seal* copy feedback button/row icon that snaps to a stamped checkmark
/// and emits a brief single gold hairline sweep (`260ms` + `lightImpact`).
class ReceiptSealCopyButton extends StatefulWidget {
  final VoidCallback onCopy;
  final ValueChanged<bool>? onCopiedChanged;
  final Color? color;
  final double size;
  final String tooltip;

  const ReceiptSealCopyButton({
    super.key,
    required this.onCopy,
    this.onCopiedChanged,
    this.color,
    this.size = 18,
    this.tooltip = 'Copy',
  });

  @override
  State<ReceiptSealCopyButton> createState() => _ReceiptSealCopyButtonState();
}

class _ReceiptSealCopyButtonState extends State<ReceiptSealCopyButton> {
  bool _copied = false;
  Timer? _resetTimer;

  void _trigger() {
    SensoryFeedbackService.instance.triggerHaptic(HapticFeedbackType.light);
    widget.onCopy();
    setState(() => _copied = true);
    widget.onCopiedChanged?.call(true);
    _resetTimer?.cancel();
    _resetTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) {
        setState(() => _copied = false);
        widget.onCopiedChanged?.call(false);
      }
    });
  }

  @override
  void dispose() {
    _resetTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final Color activeColor =
        _copied ? tokens.semanticEmerald : (widget.color ?? tokens.primaryAccent);
    return IconButton(
      tooltip: _copied ? 'Copied' : widget.tooltip,
      onPressed: _trigger,
      icon: AnimatedSwitcher(
        duration: ArmSphereMotion.resolveFade(
          context,
          ArmSphereMotion.receiptSeal,
        ),
        transitionBuilder: (child, anim) => ScaleTransition(
          scale: ReducedMotion.isReduced(context)
              ? const AlwaysStoppedAnimation<double>(1.0)
              : Tween<double>(begin: 0.72, end: 1.0).animate(anim),
          child: FadeTransition(opacity: anim, child: child),
        ),
        child: Icon(
          _copied ? Icons.check_rounded : Icons.copy_rounded,
          key: ValueKey<bool>(_copied),
          size: widget.size,
          color: activeColor,
        ),
      ),
    );
  }
}

/// Zero-flash **Foreground Tab Transition**.
///
/// Reads [MainShellScope.tabTransitionEpoch] & [MainShellScope.tabSlideDirection]
/// and glides ONLY this tab's foreground content horizontally (`±22px -> 0`)
/// over its OWN locked, 100%-opaque [MythicBackdropScaffold] — guaranteeing
/// crisp directional continuity between tabs with ZERO background flashing.
class TabForegroundTransition extends StatelessWidget {
  final int tabIndex;
  final Widget child;

  const TabForegroundTransition({
    super.key,
    required this.tabIndex,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final scope = MainShellScope.maybeOf(context);
    final reduced = ReducedMotion.isReduced(context);
    if (scope == null || reduced || scope.tabTransitionEpoch == 0) {
      return child;
    }
    final bool isActive = scope.activeTabIndex == tabIndex;
    if (!isActive) return child;

    final int direction = scope.tabSlideDirection >= 0 ? 1 : -1;
    return TweenAnimationBuilder<double>(
      key: ValueKey<String>(
        'tab_fg_${tabIndex}_${scope.tabTransitionEpoch}',
      ),
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 240),
      curve: ArmSphereMotion.knuckleAlignCurve,
      builder: (context, t, inner) {
        if (t >= 0.999) return inner!;
        final dx = 22.0 * direction * (1.0 - t);
        return Transform.translate(
          offset: Offset(dx, 0.0),
          child: Opacity(
            opacity: (0.86 + (0.14 * t)).clamp(0.0, 1.0),
            child: inner,
          ),
        );
      },
      child: child,
    );
  }
}

/// Single-shot expanding chalk-ring confirmation halo for key armwrestling
/// moments (radar pin lock, PR stamped, live bout focus). Never loops.
class ChalkGripRippleRing extends StatefulWidget {
  final int triggerKey;
  final Widget child;
  final Color? color;
  final double maxScale;

  const ChalkGripRippleRing({
    super.key,
    required this.triggerKey,
    required this.child,
    this.color,
    this.maxScale = 1.48,
  });

  @override
  State<ChalkGripRippleRing> createState() => _ChalkGripRippleRingState();
}

class _ChalkGripRippleRingState extends State<ChalkGripRippleRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
  }

  @override
  void didUpdateWidget(covariant ChalkGripRippleRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.triggerKey != oldWidget.triggerKey &&
        widget.triggerKey > 0 &&
        !ReducedMotion.isReduced(context)) {
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ringColor =
        widget.color ?? ArmSphereThemeTokens.of(context).primaryAccent;
    if (ReducedMotion.isReduced(context)) return widget.child;
    return Stack(
      alignment: Alignment.center,
      children: [
        IgnorePointer(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (_, __) {
              final p = _controller.value;
              if (p <= 0.0 || p >= 1.0) return const SizedBox.shrink();
              final eased = Curves.easeOutCubic.transform(p);
              return Transform.scale(
                scale: 1.0 + (widget.maxScale - 1.0) * eased,
                child: Opacity(
                  opacity: ((1.0 - p) * 0.65).clamp(0.0, 0.65),
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: ringColor,
                        width: 1.8 * (1.0 - p * 0.5),
                      ),
                    ),
                    child: Opacity(opacity: 0.0, child: widget.child),
                  ),
                ),
              );
            },
          ),
        ),
        widget.child,
      ],
    );
  }
}

/// Interactive central-pivot comparison row for **Tale of the Tape**.
///
/// Tapping or hovering highlights the selected row and surfaces the exact
/// real numerical difference without fabricating or exaggerating values.
class InteractiveTapeDeltaRow extends StatefulWidget {
  final String label;
  final String leftDisplay;
  final String rightDisplay;
  final double leftValue;
  final double rightValue;
  final Color leftColor;
  final Color rightColor;
  final bool isFocused;
  final VoidCallback? onTap;
  final String? deltaLabel;

  const InteractiveTapeDeltaRow({
    super.key,
    required this.label,
    required this.leftDisplay,
    required this.rightDisplay,
    required this.leftValue,
    required this.rightValue,
    required this.leftColor,
    required this.rightColor,
    this.isFocused = false,
    this.onTap,
    this.deltaLabel,
  });

  @override
  State<InteractiveTapeDeltaRow> createState() =>
      _InteractiveTapeDeltaRowState();
}

class _InteractiveTapeDeltaRowState extends State<InteractiveTapeDeltaRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final reduced = ReducedMotion.isReduced(context);
    final double total = (widget.leftValue.abs() + widget.rightValue.abs());
    final double leftShare =
        total <= 0 ? 0.5 : (widget.leftValue.abs() / total).clamp(0.08, 0.92);
    final double rightShare =
        total <= 0 ? 0.5 : (widget.rightValue.abs() / total).clamp(0.08, 0.92);
    final bool active = widget.isFocused || _hovered;
    final bool leftLeads = widget.leftValue > widget.rightValue;
    final bool rightLeads = widget.rightValue > widget.leftValue;

    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (e) {
        if (e.kind != PointerDeviceKind.touch) {
          setState(() => _hovered = true);
        }
      },
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap == null
            ? null
            : () {
                SensoryFeedbackService.instance
                    .triggerHaptic(HapticFeedbackType.selection);
                widget.onTap!();
              },
        child: AnimatedContainer(
          duration: reduced ? Duration.zero : const Duration(milliseconds: 180),
          curve: ArmSphereMotion.knuckleAlignCurve,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: active
                ? tokens.cardSurface.withValues(alpha: tokens.isLight ? 0.92 : 0.72)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active
                  ? tokens.primaryAccent.withValues(alpha: 0.48)
                  : Colors.transparent,
              width: 1.0,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.leftDisplay,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: active ? 14 : 13,
                        fontWeight:
                            leftLeads ? FontWeight.w800 : FontWeight.w600,
                        color: leftLeads ? widget.leftColor : tokens.textPure,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.label.toUpperCase(),
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          color: active
                              ? tokens.primaryAccent
                              : tokens.textMuted,
                        ),
                      ),
                      if (widget.isFocused &&
                          widget.deltaLabel != null &&
                          widget.deltaLabel!.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Text(
                            widget.deltaLabel!,
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: tokens.textSecondary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  Expanded(
                    child: Text(
                      widget.rightDisplay,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: active ? 14 : 13,
                        fontWeight:
                            rightLeads ? FontWeight.w800 : FontWeight.w600,
                        color:
                            rightLeads ? widget.rightColor : tokens.textPure,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: active ? 6 : 4,
                child: Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: FractionallySizedBox(
                          widthFactor: leftShare,
                          child: AnimatedContainer(
                            duration: reduced
                                ? Duration.zero
                                : const Duration(milliseconds: 220),
                            curve: ArmSphereMotion.torqueMassCurve,
                            decoration: BoxDecoration(
                              color: leftLeads
                                  ? widget.leftColor
                                  : widget.leftColor.withValues(alpha: 0.42),
                              borderRadius: const BorderRadius.horizontal(
                                left: Radius.circular(4),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Container(
                      width: 2,
                      height: active ? 8 : 6,
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      color: tokens.cardBorder,
                    ),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: rightShare,
                          child: AnimatedContainer(
                            duration: reduced
                                ? Duration.zero
                                : const Duration(milliseconds: 220),
                            curve: ArmSphereMotion.torqueMassCurve,
                            decoration: BoxDecoration(
                              color: rightLeads
                                  ? widget.rightColor
                                  : widget.rightColor.withValues(alpha: 0.42),
                              borderRadius: const BorderRadius.horizontal(
                                right: Radius.circular(4),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
