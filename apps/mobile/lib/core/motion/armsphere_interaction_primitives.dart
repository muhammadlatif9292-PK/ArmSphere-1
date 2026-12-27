import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../services/sensory_feedback_service.dart';
import '../theme/app_theme.dart';
import '../utils/reduced_motion.dart';
import '../widgets/mythic_typography.dart';
import 'armsphere_motion.dart';

/// Damped horizontal error shake triggered whenever [trigger] increments.
///
/// Uses [AnimatedBuilder] with cached [child] so inner subtrees never rebuild
/// per frame. Instantly degrades to a static layout under [ReducedMotion].
class ArmErrorShake extends StatefulWidget {
  final int trigger;
  final double amplitude;
  final Duration duration;
  final Widget child;

  const ArmErrorShake({
    super.key,
    required this.trigger,
    required this.child,
    this.amplitude = 7.0,
    this.duration = const Duration(milliseconds: 320),
  });

  @override
  State<ArmErrorShake> createState() => _ArmErrorShakeState();
}

class _ArmErrorShakeState extends State<ArmErrorShake>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
  }

  @override
  void didUpdateWidget(covariant ArmErrorShake oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.duration != oldWidget.duration) {
      _controller.duration = widget.duration;
    }
    if (widget.trigger > oldWidget.trigger && !ReducedMotion.isReduced(context)) {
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
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final double t = _controller.value;
        final double dx = (t > 0.0 && t < 1.0 && !ReducedMotion.isReduced(context))
            ? math.sin(t * math.pi * 4.0) * widget.amplitude * (1.0 - t)
            : 0.0;
        return Transform.translate(offset: Offset(dx, 0.0), child: child);
      },
    );
  }
}

/// Accessible, Android-safe 6-digit OTP / TOTP input driven by a single real
/// [TextField] behind animated dual-theme boxes.
///
/// Key guarantees:
/// - **Screen readers & autofill:** uses `Opacity(alwaysIncludeSemantics: true)`
///   with [AutofillHints.oneTimeCode], so TalkBack/VoiceOver, SMS/WhatsApp
///   autofill, backspace, and paste (`123 456` / `123-456`) work reliably.
/// - **Zero leaks:** manages an internal [FocusNode] only when the caller does
///   not supply one, disposing it cleanly.
/// - **Privacy:** never logs, toasts, or persists entered digits.
/// - **Responsive:** scales smoothly on `320dp` phones and enlarged font sizes.
class ArmOtpDigitInput extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final Key? fieldKey;
  final int length;
  final bool enabled;
  final bool hasError;
  final int errorTrigger;
  final bool autofocus;
  final String semanticLabel;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onCompleted;

  const ArmOtpDigitInput({
    super.key,
    required this.controller,
    this.focusNode,
    this.fieldKey,
    this.length = 6,
    this.enabled = true,
    this.hasError = false,
    this.errorTrigger = 0,
    this.autofocus = false,
    this.semanticLabel = '6-digit verification code',
    this.onChanged,
    this.onCompleted,
  }) : assert(length >= 4 && length <= 8);

  @override
  State<ArmOtpDigitInput> createState() => _ArmOtpDigitInputState();
}

class _ArmOtpDigitInputState extends State<ArmOtpDigitInput> {
  FocusNode? _ownedFocusNode;
  String _lastText = '';
  int _lastSelectionOffset = 0;
  Offset? _tapDownLocal;
  Duration? _tapDownTime;
  Duration? _lastTapUpTime;

  FocusNode get _focusNode => widget.focusNode ?? _ownedFocusNode!;

  @override
  void initState() {
    super.initState();
    if (widget.focusNode == null) {
      _ownedFocusNode = FocusNode(debugLabel: 'ArmOtpDigitInput');
    }
    _lastText = widget.controller.text;
    widget.controller.addListener(_handleControllerChange);
    _focusNode.addListener(_handleFocusChange);
  }

  @override
  void didUpdateWidget(covariant ArmOtpDigitInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      oldWidget.controller.removeListener(_handleControllerChange);
      widget.controller.addListener(_handleControllerChange);
      _lastText = widget.controller.text;
    }
    if (widget.focusNode != oldWidget.focusNode) {
      (oldWidget.focusNode ?? _ownedFocusNode)
          ?.removeListener(_handleFocusChange);
      if (widget.focusNode == null) {
        _ownedFocusNode ??= FocusNode(debugLabel: 'ArmOtpDigitInput');
      } else {
        _ownedFocusNode?.dispose();
        _ownedFocusNode = null;
      }
      _focusNode.addListener(_handleFocusChange);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleControllerChange);
    _focusNode.removeListener(_handleFocusChange);
    _ownedFocusNode?.dispose();
    super.dispose();
  }

  void _handleFocusChange() {
    if (mounted) setState(() {});
  }

  void _handleControllerChange() {
    final String text = widget.controller.text;
    final TextSelection sel = widget.controller.selection;
    final int nextOffset = (sel.isValid && sel.baseOffset >= 0)
        ? sel.baseOffset.clamp(0, text.length)
        : text.length;
    if (text == _lastText) {
      if (nextOffset != _lastSelectionOffset) {
        _lastSelectionOffset = nextOffset;
        if (mounted) setState(() {});
      }
      return;
    }
    final int previousLength = _lastText.length;
    _lastText = text;
    _lastSelectionOffset = nextOffset;
    if (mounted) setState(() {});
    widget.onChanged?.call(text);
    if (text.length == widget.length) {
      SensoryFeedbackService.instance.triggerHaptic(HapticFeedbackType.selection);
      widget.onCompleted?.call(text);
    } else if (text.length > previousLength) {
      SensoryFeedbackService.instance.triggerHaptic(HapticFeedbackType.selection);
    }
  }

  void _snapSelectionForTap(
    Offset localPos,
    double maxWidth,
    double gap,
  ) {
    if (!widget.enabled) return;
    final double totalGaps = gap * (widget.length - 1);
    final double slotWidth = ((maxWidth - totalGaps) / widget.length)
        .clamp(1.0, double.infinity);
    final int tappedIndex = (localPos.dx / (slotWidth + gap))
        .floor()
        .clamp(0, widget.length - 1);
    final String text = widget.controller.text;
    final int targetOffset = tappedIndex < text.length
        ? (tappedIndex + 1).clamp(0, text.length)
        : text.length;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.enabled) return;
      // Preserve native double-tap / drag non-collapsed selections.
      if (!widget.controller.selection.isCollapsed) return;
      _focusNode.requestFocus();
      if (widget.controller.text == text) {
        widget.controller.selection =
            TextSelection.collapsed(offset: targetOffset);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ArmSphereThemeTokens tokens = ArmSphereThemeTokens.of(context);
    final bool reduced = ReducedMotion.isReduced(context);
    final String value = widget.controller.text;
    final bool hasFocus = _focusNode.hasFocus;
    final bool isComplete = value.length == widget.length && !widget.hasError;

    return ArmErrorShake(
      trigger: widget.errorTrigger,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final double gap = constraints.maxWidth < 310 ? 5.0 : 8.0;
          final double boxHeight =
              (MediaQuery.textScalerOf(context).scale(1.0) > 1.3) ? 62.0 : 56.0;
          final TextSelection sel = widget.controller.selection;
          final int caretOffset = (sel.isValid && sel.baseOffset >= 0)
              ? sel.baseOffset.clamp(0, value.length)
              : value.length;
          final int activeIndex = value.isEmpty
              ? 0
              : (caretOffset == value.length && value.length < widget.length
                  ? value.length
                  : (caretOffset > 0
                      ? (caretOffset - 1).clamp(0, widget.length - 1)
                      : 0));

          return Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (event) {
              _tapDownLocal = event.localPosition;
              _tapDownTime = event.timeStamp;
            },
            onPointerUp: (event) {
              final Offset? downPos = _tapDownLocal;
              final Duration? downTime = _tapDownTime;
              final Duration? prevTapUp = _lastTapUpTime;
              _tapDownLocal = null;
              _tapDownTime = null;
              _lastTapUpTime = event.timeStamp;
              if (downPos == null || downTime == null) return;
              // Skip double-tap sequences so native word selection is preserved.
              if (prevTapUp != null &&
                  (event.timeStamp - prevTapUp).inMilliseconds < 320) {
                return;
              }
              final double dist = (event.localPosition - downPos).distance;
              final int elapsedMs = (event.timeStamp - downTime).inMilliseconds;
              if (dist < 12.0 && elapsedMs < 400) {
                _snapSelectionForTap(
                  event.localPosition,
                  constraints.maxWidth,
                  gap,
                );
              }
            },
            onPointerCancel: (_) {
              _tapDownLocal = null;
              _tapDownTime = null;
            },
            child: SizedBox(
              height: boxHeight,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Animated visual digit cells (decorative; semantics live on the TextField)
                  ExcludeSemantics(
                    child: Row(
                      children: [
                        for (int i = 0; i < widget.length; i++) ...[
                          if (i > 0) SizedBox(width: gap),
                          Expanded(
                            child: _OtpDigitCell(
                              digit: i < value.length ? value[i] : '',
                              isActive: hasFocus &&
                                  widget.enabled &&
                                  i == activeIndex,
                              isFilled: i < value.length,
                              isComplete: isComplete,
                              hasError: widget.hasError,
                              tokens: tokens,
                              reduced: reduced,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  // Single invisible real TextField keeping TalkBack/VoiceOver,
                  // paste, backspace, and SMS/WhatsApp autofill intact.
                  Positioned.fill(
                    child: Opacity(
                      opacity: 0.0,
                      alwaysIncludeSemantics: true,
                      child: TextField(
                        key: widget.fieldKey,
                        controller: widget.controller,
                        focusNode: _focusNode,
                        enabled: widget.enabled,
                        autofocus: widget.autofocus,
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.done,
                        autofillHints: const <String>[
                          AutofillHints.oneTimeCode,
                        ],
                        enableSuggestions: false,
                        autocorrect: false,
                        showCursor: false,
                        enableInteractiveSelection: true,
                        maxLength: widget.length,
                        inputFormatters: <TextInputFormatter>[
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(widget.length),
                        ],
                        textAlignVertical: TextAlignVertical.center,
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          counterText: '',
                          labelText: widget.semanticLabel,
                          contentPadding:
                              const EdgeInsets.symmetric(vertical: 16),
                        ),
                      ),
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

class _OtpDigitCell extends StatelessWidget {
  final String digit;
  final bool isActive;
  final bool isFilled;
  final bool isComplete;
  final bool hasError;
  final ArmSphereThemeTokens tokens;
  final bool reduced;

  const _OtpDigitCell({
    required this.digit,
    required this.isActive,
    required this.isFilled,
    required this.isComplete,
    required this.hasError,
    required this.tokens,
    required this.reduced,
  });

  @override
  Widget build(BuildContext context) {
    final Color borderColor = hasError
        ? tokens.combatCrimson
        : isComplete
            ? tokens.semanticEmerald
            : isActive
                ? tokens.primaryAccent
                : isFilled
                    ? tokens.primaryAccent.withValues(alpha: 0.55)
                    : tokens.cardBorder;

    final Color bgColor = hasError
        ? tokens.combatCrimson.withValues(alpha: tokens.isLight ? 0.08 : 0.12)
        : isComplete
            ? tokens.semanticEmerald
                .withValues(alpha: tokens.isLight ? 0.08 : 0.12)
            : isActive
                ? Color.alphaBlend(
                    tokens.primaryAccent.withValues(alpha: 0.08),
                    tokens.recessedSurface,
                  )
                : tokens.recessedSurface;

    return AnimatedContainer(
      duration: reduced ? Duration.zero : ArmSphereMotion.micro,
      curve: ArmSphereMotion.knuckleAlignCurve,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: borderColor,
          width: (isActive || hasError || isComplete) ? 1.6 : 1.0,
        ),
        boxShadow: isActive && !hasError
            ? <BoxShadow>[
                BoxShadow(
                  color: tokens.primaryAccent.withValues(alpha: 0.24),
                  blurRadius: 10,
                  spreadRadius: -2,
                ),
              ]
            : const <BoxShadow>[],
      ),
      child: AnimatedSwitcher(
        duration: reduced ? Duration.zero : const Duration(milliseconds: 110),
        transitionBuilder: (child, animation) => reduced
            ? child
            : ScaleTransition(
                scale: Tween<double>(begin: 0.72, end: 1.0).animate(
                  CurvedAnimation(
                    parent: animation,
                    curve: ArmSphereMotion.knuckleAlignCurve,
                  ),
                ),
                child: FadeTransition(opacity: animation, child: child),
              ),
        child: digit.isNotEmpty
            ? TabularMetricText(
                digit,
                key: ValueKey<String>('otp_digit_$digit'),
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: hasError
                      ? tokens.combatCrimson
                      : isComplete
                          ? tokens.semanticEmerald
                          : tokens.textPure,
                ),
              )
            : isActive
                ? Container(
                    key: const ValueKey<String>('otp_cursor'),
                    width: 2,
                    height: 22,
                    decoration: BoxDecoration(
                      color: tokens.primaryAccent,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  )
                : const SizedBox.shrink(key: ValueKey<String>('otp_empty')),
      ),
    );
  }
}

/// Circular resend cooldown indicator driven strictly by real server-returned
/// cooldown seconds (`retryAfterSeconds` / `resendCooldownSeconds`).
///
/// Never invents a client-side quota; exposes a minimum `48dp` tap target.
class ArmOtpResendRing extends StatelessWidget {
  final int remainingSeconds;
  final int totalSeconds;
  final bool isSending;
  final bool hasRequestedOnce;
  final String sendLabel;
  final String resendLabel;
  final VoidCallback? onPressed;
  final Key? buttonKey;

  const ArmOtpResendRing({
    super.key,
    required this.remainingSeconds,
    this.totalSeconds = 60,
    this.isSending = false,
    this.hasRequestedOnce = false,
    this.sendLabel = 'Send WhatsApp Code',
    this.resendLabel = 'Resend WhatsApp Code',
    this.onPressed,
    this.buttonKey,
  });

  @override
  Widget build(BuildContext context) {
    final ArmSphereThemeTokens tokens = ArmSphereThemeTokens.of(context);
    final bool reduced = ReducedMotion.isReduced(context);
    final int safeTotal = totalSeconds < 1 ? 1 : totalSeconds;
    final int safeRemaining = remainingSeconds.clamp(0, safeTotal);
    final bool isCoolingDown = safeRemaining > 0;
    final bool canTap = !isSending && !isCoolingDown && onPressed != null;
    final double progress = 1.0 - (safeRemaining / safeTotal);
    final Color activeFg = tokens.isLight ? Colors.white : const Color(0xFF0E0A06);
    final String label = isCoolingDown
        ? 'Resend available in ${safeRemaining}s'
        : (hasRequestedOnce ? resendLabel : sendLabel);

    return Semantics(
      button: true,
      enabled: canTap,
      label: isSending ? 'Sending verification code' : label,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: SizedBox(
          width: double.infinity,
          child: Material(
            color: canTap
                ? tokens.primaryAccent
                : tokens.recessedSurface,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              key: buttonKey,
              onTap: canTap ? onPressed : null,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: canTap
                        ? tokens.primaryAccent.withValues(alpha: 0.9)
                        : tokens.cardBorder,
                    width: 1.0,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (isSending) ...[
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.1,
                          color: tokens.textMuted,
                        ),
                      ),
                      const SizedBox(width: 10),
                    ] else if (isCoolingDown) ...[
                      SizedBox(
                        width: 24,
                        height: 24,
                        child: TweenAnimationBuilder<double>(
                          tween: Tween<double>(end: progress),
                          duration: reduced
                              ? Duration.zero
                              : const Duration(milliseconds: 350),
                          curve: Curves.easeOutCubic,
                          builder: (context, value, _) {
                            return CustomPaint(
                              painter: _CooldownRingPainter(
                                progress: value,
                                trackColor: tokens.cardBorder,
                                arcColor: tokens.primaryAccent,
                              ),
                              child: Center(
                                child: TabularMetricText(
                                  '$safeRemaining',
                                  style: TextStyle(
                                    fontFamily: AppTheme.fontMono,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                    color: tokens.primaryAccentLight,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                    ] else ...[
                      Icon(
                        hasRequestedOnce
                            ? Icons.refresh_rounded
                            : Icons.send_rounded,
                        size: 18,
                        color: canTap ? activeFg : tokens.textMuted,
                      ),
                      const SizedBox(width: 8),
                    ],
                    Flexible(
                      child: TabularMetricText(
                        isSending ? 'Sending...' : label,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                          color: canTap ? activeFg : tokens.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CooldownRingPainter extends CustomPainter {
  final double progress;
  final Color trackColor;
  final Color arcColor;

  const _CooldownRingPainter({
    required this.progress,
    required this.trackColor,
    required this.arcColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double radius = (math.min(size.width, size.height) / 2) - 1.5;
    final Paint trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawCircle(center, radius, trackPaint);

    final Paint arcPaint = Paint()
      ..color = arcColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    final double sweep = 2 * math.pi * progress.clamp(0.0, 1.0);
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      sweep,
      false,
      arcPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _CooldownRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.arcColor != arcColor;
}

/// Async-locked, drift-tolerant hold-to-confirm safety button for irreversible
/// actions (e.g., referee bout certification).
///
/// Safety guarantees:
/// - [resetAfterConfirm] defaults to `false`: once confirmed, the button stays
///   locked until the parent remounts with a new record key or resets state.
/// - Tolerates slight thumb drift up to [dragTolerance] dp outside bounds so
///   vibrating/sweaty hands at a tournament table do not abort at 90%.
/// - Exposes an accessible confirm action (`CustomSemanticsAction`) and honors
///   [ReducedMotion] via a crisp tap path invoking [onAccessibleConfirm] (or
///   [onConfirmed] directly when no dialog callback is provided).
class ArmHoldToConfirmButton extends StatefulWidget {
  final String label;
  final String confirmedLabel;
  final String busyLabel;
  final String? disabledLabel;
  final IconData icon;
  final Duration holdDuration;
  final bool resetAfterConfirm;
  final bool isEnabled;
  final bool isBusy;
  final bool isConfirmed;
  final Color? accentColor;
  final double dragTolerance;
  final VoidCallback onConfirmed;
  final VoidCallback? onAccessibleConfirm;

  const ArmHoldToConfirmButton({
    super.key,
    required this.label,
    required this.onConfirmed,
    this.confirmedLabel = 'CONFIRMED',
    this.busyLabel = 'SUBMITTING...',
    this.disabledLabel,
    this.icon = Icons.verified_rounded,
    this.holdDuration = const Duration(milliseconds: 700),
    this.resetAfterConfirm = false,
    this.isEnabled = true,
    this.isBusy = false,
    this.isConfirmed = false,
    this.accentColor,
    this.dragTolerance = 36.0,
    this.onAccessibleConfirm,
  });

  @override
  State<ArmHoldToConfirmButton> createState() => _ArmHoldToConfirmButtonState();
}

class _ArmHoldToConfirmButtonState extends State<ArmHoldToConfirmButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  final GlobalKey _boxKey = GlobalKey();
  int? _activePointerId;
  bool _locallyConfirmed = false;
  bool _isFocused = false;

  bool get _effectiveConfirmed => widget.isConfirmed || _locallyConfirmed;
  bool get _canInteract =>
      widget.isEnabled && !widget.isBusy && !_effectiveConfirmed;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.holdDuration,
    );
    _controller.addStatusListener(_onStatusChanged);
  }

  @override
  void didUpdateWidget(covariant ArmHoldToConfirmButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.holdDuration != oldWidget.holdDuration) {
      _controller.duration = widget.holdDuration;
    }
    if (!widget.isEnabled && oldWidget.isEnabled) {
      _cancelHold();
    }
    if (oldWidget.isConfirmed && !widget.isConfirmed && widget.resetAfterConfirm) {
      _locallyConfirmed = false;
      _controller.reset();
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_onStatusChanged);
    _controller.dispose();
    super.dispose();
  }

  void _onStatusChanged(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted) {
      _activePointerId = null;
      _commitConfirm();
    }
  }

  void _commitConfirm() {
    if (_effectiveConfirmed || widget.isBusy || !widget.isEnabled) return;
    SensoryFeedbackService.instance.triggerHaptic(HapticFeedbackType.heavy);
    if (widget.resetAfterConfirm) {
      _controller.reset();
    } else {
      setState(() => _locallyConfirmed = true);
    }
    widget.onConfirmed();
  }

  void _triggerAccessibleConfirm() {
    if (!_canInteract) return;
    if (widget.onAccessibleConfirm != null) {
      widget.onAccessibleConfirm!();
    } else {
      _commitConfirm();
    }
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (!_canInteract || ReducedMotion.isReduced(context)) return;
    if (_activePointerId != null) return;
    _activePointerId = event.pointer;
    SensoryFeedbackService.instance.triggerHaptic(HapticFeedbackType.selection);
    _controller.forward(from: 0.0);
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (_activePointerId != event.pointer) return;
    final RenderBox? box =
        _boxKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final Rect bounds = (Offset.zero & box.size).inflate(widget.dragTolerance);
    final Offset local = box.globalToLocal(event.position);
    if (!bounds.contains(local)) {
      _cancelHold();
    }
  }

  void _handlePointerUp(PointerUpEvent event) {
    if (_activePointerId != event.pointer) return;
    _activePointerId = null;
    if (_controller.status != AnimationStatus.completed) {
      if (_controller.value > 0.0) {
        _controller.reverse();
      } else {
        _controller.stop();
        _controller.reset();
      }
    }
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    if (_activePointerId != event.pointer) return;
    _cancelHold();
  }

  void _cancelHold() {
    _activePointerId = null;
    if (_controller.status != AnimationStatus.completed) {
      if (_controller.value > 0.0) {
        _controller.reverse();
      } else {
        _controller.stop();
        _controller.reset();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ArmSphereThemeTokens tokens = ArmSphereThemeTokens.of(context);
    final bool reduced = ReducedMotion.isReduced(context);
    final Color accent = widget.accentColor ?? tokens.primaryAccent;
    final bool confirmed = _effectiveConfirmed;
    final bool busy = widget.isBusy;
    final bool enabled = widget.isEnabled;

    final Color borderColor = _isFocused && _canInteract
        ? tokens.primaryAccentLight
        : confirmed
            ? tokens.semanticEmerald
            : (enabled ? accent.withValues(alpha: 0.8) : tokens.cardBorder);
    final String activeText = confirmed
        ? widget.confirmedLabel
        : busy
            ? widget.busyLabel
            : !enabled
                ? (widget.disabledLabel ?? widget.label)
                : widget.label;
    final Color textColor = confirmed
        ? tokens.semanticEmerald
        : (enabled ? tokens.textPure : tokens.textMuted);

    final Widget surface = AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final double progress = confirmed ? 1.0 : _controller.value;
        final double fillWidthFactor = progress.clamp(0.0, 1.0);
        return Container(
          key: _boxKey,
          constraints: const BoxConstraints(minHeight: 52),
          decoration: BoxDecoration(
            color: tokens.recessedSurface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: borderColor,
              width: _isFocused && _canInteract ? 2.2 : 1.25,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Progress fill sweep driven strictly by hold animation
              Positioned.fill(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: fillWidthFactor,
                    heightFactor: 1.0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: confirmed
                            ? tokens.semanticEmerald.withValues(alpha: 0.22)
                            : accent.withValues(alpha: 0.28),
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (busy) ...[
                      SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: accent,
                        ),
                      ),
                    ] else ...[
                      Icon(
                        confirmed
                            ? Icons.verified_rounded
                            : (enabled ? widget.icon : Icons.lock_outline_rounded),
                        size: 18,
                        color: confirmed
                            ? tokens.semanticEmerald
                            : (enabled ? accent : tokens.textMuted),
                      ),
                    ],
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        activeText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: AppTheme.fontDisplay,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          letterSpacing: 0.55,
                          color: textColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );

    final Map<CustomSemanticsAction, VoidCallback> actions = _canInteract
        ? <CustomSemanticsAction, VoidCallback>{
            const CustomSemanticsAction(label: 'Confirm'):
                _triggerAccessibleConfirm,
          }
        : const <CustomSemanticsAction, VoidCallback>{};

    return FocusableActionDetector(
      enabled: _canInteract,
      mouseCursor:
          _canInteract ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onShowFocusHighlight: (focused) {
        if (_isFocused != focused && mounted) {
          setState(() => _isFocused = focused);
        }
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _triggerAccessibleConfirm();
            return null;
          },
        ),
        ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
          onInvoke: (_) {
            _triggerAccessibleConfirm();
            return null;
          },
        ),
      },
      child: Semantics(
        button: true,
        enabled: _canInteract,
        focusable: _canInteract,
        focused: _isFocused,
        label: activeText,
        hint: _canInteract
            ? (reduced
                ? 'Double tap or press Enter to confirm'
                : 'Press and hold to confirm, press Enter, or use the Confirm accessibility action')
            : null,
        customSemanticsActions: actions,
        child: reduced
            ? GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _canInteract ? _triggerAccessibleConfirm : null,
                child: surface,
              )
            : Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: _handlePointerDown,
                onPointerMove: _handlePointerMove,
                onPointerUp: _handlePointerUp,
                onPointerCancel: _handlePointerCancel,
                child: surface,
              ),
      ),
    );
  }
}

/// Visual state for [ArmQrScanReticle].
///
/// Deliberately uses finite one-shot animations (no infinite `.repeat()`) so
/// screen tests using `pumpAndSettle()` always settle deterministically.
enum ArmQrReticleState { scanning, validating, locked, error }

/// State-reactive corner-bracket overlay for ArmSphere's live QR camera.
///
/// - `scanning`: crisp theme-accent corner brackets with subtle dark surround.
/// - `validating`: brackets contract slightly and highlight in warm accent.
/// - `locked`: brackets snap tight inward and flash emerald with a check icon.
/// - `error`: brackets flash crimson with a one-shot [ArmErrorShake].
class ArmQrScanReticle extends StatelessWidget {
  final ArmQrReticleState state;
  final int errorTrigger;

  const ArmQrScanReticle({
    super.key,
    required this.state,
    this.errorTrigger = 0,
  });

  @override
  Widget build(BuildContext context) {
    final ArmSphereThemeTokens tokens = ArmSphereThemeTokens.of(context);
    final bool reduced = ReducedMotion.isReduced(context);

    final Color accentColor = switch (state) {
      ArmQrReticleState.scanning => tokens.primaryAccent,
      ArmQrReticleState.validating => tokens.primaryAccentLight,
      ArmQrReticleState.locked => tokens.semanticEmerald,
      ArmQrReticleState.error => tokens.combatCrimson,
    };
    final double inset = switch (state) {
      ArmQrReticleState.scanning => 0.0,
      ArmQrReticleState.validating => 8.0,
      ArmQrReticleState.locked => 16.0,
      ArmQrReticleState.error => 0.0,
    };

    return IgnorePointer(
      child: ArmErrorShake(
        trigger: errorTrigger,
        amplitude: 8.0,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(end: inset),
          duration: reduced ? Duration.zero : const Duration(milliseconds: 220),
          curve: ArmSphereMotion.knuckleAlignCurve,
          builder: (context, animatedInset, _) {
            return Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(
                  painter: _QrStateReticlePainter(
                    inset: animatedInset,
                    accentColor: accentColor,
                    isEmphasized: state != ArmQrReticleState.scanning,
                  ),
                ),
                if (state == ArmQrReticleState.locked)
                  Center(
                    child: Container(
                      key: const ValueKey<String>('qr_reticle_locked_badge'),
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: tokens.semanticEmerald.withValues(alpha: 0.2),
                        border: Border.all(
                          color: tokens.semanticEmerald,
                          width: 2.2,
                        ),
                      ),
                      child: Icon(
                        Icons.check_rounded,
                        size: 36,
                        color: tokens.semanticEmerald,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _QrStateReticlePainter extends CustomPainter {
  final double inset;
  final Color accentColor;
  final bool isEmphasized;

  const _QrStateReticlePainter({
    required this.inset,
    required this.accentColor,
    required this.isEmphasized,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final double baseSize = (size.shortestSide * 0.68).clamp(180.0, 290.0);
    final double boxSize = (baseSize - (inset * 2)).clamp(140.0, baseSize);
    final Rect scanRect = Rect.fromCenter(
      center: Offset(size.width / 2, size.height / 2),
      width: boxSize,
      height: boxSize,
    );
    final RRect scanRRect =
        RRect.fromRectAndRadius(scanRect, const Radius.circular(20));

    final Path overlayPath = Path()
      ..addRect(Offset.zero & size)
      ..addRRect(scanRRect)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(
      overlayPath,
      Paint()..color = const Color(0x8804060A),
    );

    if (isEmphasized) {
      canvas.drawRRect(
        scanRRect,
        Paint()
          ..color = accentColor.withValues(alpha: 0.26)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    }

    final Paint bracketPaint = Paint()
      ..color = accentColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = isEmphasized ? 4.0 : 3.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    const double cornerLen = 30.0;
    const double r = 18.0;
    final double l = scanRect.left;
    final double t = scanRect.top;
    final double ri = scanRect.right;
    final double b = scanRect.bottom;

    // Top-left
    canvas.drawPath(
      Path()
        ..moveTo(l, t + cornerLen)
        ..lineTo(l, t + r)
        ..quadraticBezierTo(l, t, l + r, t)
        ..lineTo(l + cornerLen, t),
      bracketPaint,
    );
    // Top-right
    canvas.drawPath(
      Path()
        ..moveTo(ri - cornerLen, t)
        ..lineTo(ri - r, t)
        ..quadraticBezierTo(ri, t, ri, t + r)
        ..lineTo(ri, t + cornerLen),
      bracketPaint,
    );
    // Bottom-left
    canvas.drawPath(
      Path()
        ..moveTo(l, b - cornerLen)
        ..lineTo(l, b - r)
        ..quadraticBezierTo(l, b, l + r, b)
        ..lineTo(l + cornerLen, b),
      bracketPaint,
    );
    // Bottom-right
    canvas.drawPath(
      Path()
        ..moveTo(ri - cornerLen, b)
        ..lineTo(ri - r, b)
        ..quadraticBezierTo(ri, b, ri, b - r)
        ..lineTo(ri, b - cornerLen),
      bracketPaint,
    );

    // Subtle static horizontal reference guide line at midpoint (no infinite loop)
    final double midY = scanRect.center.dy;
    canvas.drawLine(
      Offset(l + 18, midY),
      Offset(ri - 18, midY),
      Paint()
        ..color = accentColor.withValues(alpha: isEmphasized ? 0.55 : 0.30)
        ..strokeWidth = 1.4,
    );
  }

  @override
  bool shouldRepaint(covariant _QrStateReticlePainter oldDelegate) =>
      oldDelegate.inset != inset ||
      oldDelegate.accentColor != accentColor ||
      oldDelegate.isEmphasized != isEmphasized;
}
