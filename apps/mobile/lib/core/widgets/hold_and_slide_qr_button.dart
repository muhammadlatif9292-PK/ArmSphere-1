import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../storage/hive_storage.dart';
import '../theme/app_theme.dart';
import '../utils/reduced_motion.dart';

enum _QrSlideSelection { myQr, scanMatch }

/// Keyboard-style hold-and-slide dual QR action button for the Arena Hero Card.
///
/// - **Quick tap**: immediately triggers [onMyQr] (`OfficialQrPassSheet`).
/// - **Long-press (~220ms) + drag/slide**: reveals an opaque floating obsidian-gold
///   bubble selector above the button with two choices:
///   - Left (default under thumb): **My QR**
///   - Right (slide right): **Scan Match**
///   Releasing executes the highlighted option with haptic feedback.
/// - Shows a one-time compact discoverability hint persisted in [hiveStorage].
/// - Strictly honors [ReducedMotion.isReduced] (instant show/hide, no bounce).
class HoldAndSlideQrButton extends StatefulWidget {
  final VoidCallback onMyQr;
  final VoidCallback onScanMatch;
  final HiveStorage? hiveStorage;
  final bool showFirstTimeHint;

  static const String hintSeenStorageKey = 'arena_qr_hold_slide_hint_seen_v1';

  const HoldAndSlideQrButton({
    super.key,
    required this.onMyQr,
    required this.onScanMatch,
    this.hiveStorage,
    this.showFirstTimeHint = true,
  });

  @override
  State<HoldAndSlideQrButton> createState() => _HoldAndSlideQrButtonState();
}

class _HoldAndSlideQrButtonState extends State<HoldAndSlideQrButton> {
  final GlobalKey _buttonKey = GlobalKey();
  OverlayEntry? _overlayEntry;
  Timer? _hintTimer;
  bool _isPressed = false;
  bool _menuVisible = false;
  bool _showHint = false;
  _QrSlideSelection _selection = _QrSlideSelection.myQr;
  Offset? _dragStartGlobal;

  @override
  void initState() {
    super.initState();
    _initHintState();
  }

  void _initHintState() {
    if (!widget.showFirstTimeHint || widget.hiveStorage == null) return;
    try {
      final seen = widget.hiveStorage!.getCachedData(
        HoldAndSlideQrButton.hintSeenStorageKey,
      );
      if (seen == true) return;
      _showHint = true;
      _hintTimer = Timer(const Duration(seconds: 7), () {
        if (mounted && _showHint) {
          _dismissHint(persist: true);
        }
      });
    } catch (_) {}
  }

  void _dismissHint({bool persist = true}) {
    _hintTimer?.cancel();
    _hintTimer = null;
    if (_showHint && mounted) {
      setState(() => _showHint = false);
    } else {
      _showHint = false;
    }
    if (persist && widget.hiveStorage != null) {
      unawaited(
        widget.hiveStorage!
            .cacheData(HoldAndSlideQrButton.hintSeenStorageKey, true)
            .catchError((_) {}),
      );
    }
  }

  @override
  void dispose() {
    _hintTimer?.cancel();
    _removeOverlay();
    super.dispose();
  }

  void _removeOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
    _menuVisible = false;
  }

  void _showOverlay(Offset globalPosition) {
    _removeOverlay();
    final renderBox =
        _buttonKey.currentContext?.findRenderObject() as RenderBox?;
    final overlayState = Overlay.maybeOf(context);
    if (renderBox == null || overlayState == null) return;

    final buttonPos = renderBox.localToGlobal(Offset.zero);
    final buttonSize = renderBox.size;
    final screenSize = MediaQuery.sizeOf(context);
    final reduced = ReducedMotion.isReduced(context);

    const double bubbleWidth = 220.0;
    const double bubbleHeight = 56.0;
    const double edgeMargin = 12.0;

    // Right-align overlay near button while keeping strictly inside viewport bounds.
    final rawLeft = (buttonPos.dx + buttonSize.width) - bubbleWidth;
    final double left = rawLeft.clamp(
      edgeMargin,
      (screenSize.width - bubbleWidth - edgeMargin).clamp(edgeMargin, double.infinity),
    );
    final double preferredTop = buttonPos.dy - bubbleHeight - 10.0;
    final double top = preferredTop >= MediaQuery.paddingOf(context).top + 8.0
        ? preferredTop
        : buttonPos.dy + buttonSize.height + 10.0;

    _selection = _QrSlideSelection.myQr;
    _dragStartGlobal = globalPosition;
    _menuVisible = true;

    _overlayEntry = OverlayEntry(
      builder: (overlayContext) {
        final tokens = ArmSphereThemeTokens.of(overlayContext);
        return Positioned(
          left: left,
          top: top,
          width: bubbleWidth,
          child: Material(
            color: Colors.transparent,
            child: _HoldSlideBubbleMenu(
              key: const ValueKey('arena_qr_slide_menu'),
              selection: _selection,
              reducedMotion: reduced,
              tokens: tokens,
              height: bubbleHeight,
            ),
          ),
        );
      },
    );
    overlayState.insert(_overlayEntry!);
  }

  void _updateSelectionFromGlobal(Offset globalPosition) {
    if (!_menuVisible || _overlayEntry == null) return;
    final startDx = _dragStartGlobal?.dx ?? globalPosition.dx;
    final deltaX = globalPosition.dx - startDx;

    // Hysteresis threshold so small finger wobble doesn't flicker selection.
    final _QrSlideSelection next;
    if (deltaX >= 24.0) {
      next = _QrSlideSelection.scanMatch;
    } else if (deltaX <= -12.0) {
      next = _QrSlideSelection.myQr;
    } else {
      next = _selection == _QrSlideSelection.scanMatch && deltaX >= 10.0
          ? _QrSlideSelection.scanMatch
          : _QrSlideSelection.myQr;
    }

    if (next != _selection) {
      _selection = next;
      HapticFeedback.selectionClick();
      _overlayEntry?.markNeedsBuild();
    }
  }

  void _handleLongPressStart(LongPressStartDetails details) {
    _dismissHint(persist: true);
    HapticFeedback.mediumImpact();
    setState(() => _isPressed = true);
    _showOverlay(details.globalPosition);
  }

  void _handleLongPressMoveUpdate(LongPressMoveUpdateDetails details) {
    _updateSelectionFromGlobal(details.globalPosition);
  }

  void _handleLongPressEnd(LongPressEndDetails details) {
    final chosen = _selection;
    final hadMenu = _menuVisible;
    _removeOverlay();
    _dragStartGlobal = null;
    if (mounted) {
      setState(() => _isPressed = false);
    }
    if (!hadMenu) return;
    HapticFeedback.mediumImpact();
    if (chosen == _QrSlideSelection.scanMatch) {
      widget.onScanMatch();
    } else {
      widget.onMyQr();
    }
  }

  void _handleLongPressCancel() {
    _removeOverlay();
    _dragStartGlobal = null;
    if (mounted) {
      setState(() => _isPressed = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = ArmSphereThemeTokens.of(context);
    final reduced = ReducedMotion.isReduced(context);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Semantics(
          button: true,
          label: 'Open Official QR Pass. Long press and slide right to Scan Match.',
          child: RawGestureDetector(
            key: const ValueKey('arena_hero_qr_button'),
            behavior: HitTestBehavior.opaque,
            gestures: <Type, GestureRecognizerFactory>{
              TapGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                () => TapGestureRecognizer(),
                (instance) {
                  instance
                    ..onTapDown = (_) {
                      if (mounted) setState(() => _isPressed = true);
                    }
                    ..onTapCancel = () {
                      if (mounted && !_menuVisible) {
                        setState(() => _isPressed = false);
                      }
                    }
                    ..onTap = () {
                      if (mounted) setState(() => _isPressed = false);
                      _dismissHint(persist: true);
                      widget.onMyQr();
                    };
                },
              ),
              LongPressGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
                () => LongPressGestureRecognizer(
                  duration: const Duration(milliseconds: 220),
                ),
                (instance) {
                  instance
                    ..onLongPressStart = _handleLongPressStart
                    ..onLongPressMoveUpdate = _handleLongPressMoveUpdate
                    ..onLongPressEnd = _handleLongPressEnd
                    ..onLongPressCancel = _handleLongPressCancel;
                },
              ),
            },
            child: AnimatedScale(
              scale: (!reduced && _isPressed) ? 0.94 : 1.0,
              duration: reduced ? Duration.zero : const Duration(milliseconds: 110),
              curve: Curves.easeOutCubic,
              child: Container(
                key: _buttonKey,
                padding: const EdgeInsets.symmetric(
                  horizontal: 9,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: _menuVisible
                      ? tokens.primaryAccent.withValues(alpha: 0.22)
                      : tokens.canvas.withValues(alpha: 0.78),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: _menuVisible
                        ? tokens.primaryAccent
                        : tokens.primaryAccent.withValues(alpha: 0.72),
                    width: _menuVisible ? 1.4 : 1.0,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.qr_code_2_rounded,
                      size: 14,
                      color: tokens.primaryAccentLight,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'QR',
                      style: TextStyle(
                        fontFamily: AppTheme.fontDisplay,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.6,
                        color: tokens.primaryAccentLight,
                      ),
                    ),
                    const SizedBox(width: 3),
                    Icon(
                      Icons.qr_code_scanner_rounded,
                      size: 10,
                      color: tokens.primaryAccent.withValues(alpha: 0.78),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_showHint) ...[
          const SizedBox(height: 5),
          GestureDetector(
            onTap: () => _dismissHint(persist: true),
            child: Container(
              key: const ValueKey('arena_qr_hold_hint'),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: tokens.modalSurface,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: tokens.primaryAccent.withValues(alpha: 0.55),
                  width: 0.9,
                ),
              ),
              child: Text(
                'Hold to Scan Match',
                style: TextStyle(
                  fontFamily: AppTheme.fontDisplay,
                  fontSize: 8.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.25,
                  color: tokens.primaryAccentLight,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _HoldSlideBubbleMenu extends StatelessWidget {
  final _QrSlideSelection selection;
  final bool reducedMotion;
  final ArmSphereThemeTokens tokens;
  final double height;

  const _HoldSlideBubbleMenu({
    super.key,
    required this.selection,
    required this.reducedMotion,
    required this.tokens,
    required this.height,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        // Opaque obsidian-gold surface — zero BackdropFilter blur.
        color: tokens.modalSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: tokens.primaryAccent.withValues(alpha: 0.85),
          width: 1.3,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.55),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          Expanded(
            child: _SlideOptionBubble(
              key: const ValueKey('qr_slide_option_my_qr'),
              icon: Icons.qr_code_2_rounded,
              label: 'My QR',
              isSelected: selection == _QrSlideSelection.myQr,
              reducedMotion: reducedMotion,
              tokens: tokens,
            ),
          ),
          const SizedBox(width: 5),
          Expanded(
            child: _SlideOptionBubble(
              key: const ValueKey('qr_slide_option_scan_match'),
              icon: Icons.qr_code_scanner_rounded,
              label: 'Scan Match',
              isSelected: selection == _QrSlideSelection.scanMatch,
              reducedMotion: reducedMotion,
              tokens: tokens,
            ),
          ),
        ],
      ),
    );
  }
}

class _SlideOptionBubble extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isSelected;
  final bool reducedMotion;
  final ArmSphereThemeTokens tokens;

  const _SlideOptionBubble({
    super.key,
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.reducedMotion,
    required this.tokens,
  });

  @override
  Widget build(BuildContext context) {
    final bgColor = isSelected
        ? tokens.primaryAccent
        : tokens.cardSurface;
    final fgColor = isSelected
        ? (tokens.isLight ? Colors.white : Colors.black)
        : tokens.textSecondary;

    final content = Container(
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isSelected ? tokens.primaryAccentLight : tokens.cardBorder,
          width: isSelected ? 1.2 : 0.8,
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 15, color: fgColor),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: AppTheme.fontDisplay,
                fontSize: 10.5,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.2,
                color: fgColor,
              ),
            ),
          ),
        ],
      ),
    );

    if (reducedMotion) return content;

    return AnimatedScale(
      scale: isSelected ? 1.04 : 0.96,
      duration: const Duration(milliseconds: 110),
      curve: Curves.easeOutCubic,
      child: content,
    );
  }
}
