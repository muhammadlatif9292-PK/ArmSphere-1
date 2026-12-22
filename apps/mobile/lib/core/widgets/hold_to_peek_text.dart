import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';

/// Displays truncated text cleanly without marquee scrolling.
/// On long-press, reveals the full untruncated text inside an opaque,
/// theme-aware overlay popover with haptic feedback.
class HoldToPeekText extends StatefulWidget {
  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextAlign? textAlign;
  final TextOverflow overflow;
  final String? label;

  const HoldToPeekText(
    this.text, {
    super.key,
    this.style,
    this.maxLines = 1,
    this.textAlign,
    this.overflow = TextOverflow.ellipsis,
    this.label,
  });

  @override
  State<HoldToPeekText> createState() => _HoldToPeekTextState();
}

class _HoldToPeekTextState extends State<HoldToPeekText> {
  OverlayEntry? _overlayEntry;
  Timer? _autoDismissTimer;

  void _dismissPopover() {
    _autoDismissTimer?.cancel();
    _autoDismissTimer = null;
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  void _showPopover() {
    final trimmed = widget.text.trim();
    if (trimmed.isEmpty) return;

    _dismissPopover();
    HapticFeedback.selectionClick();

    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    final tokens = ArmSphereThemeTokens.of(context);
    final renderBox = context.findRenderObject() as RenderBox?;
    final mediaQuery = MediaQuery.of(context);
    final screenSize = mediaQuery.size;
    final padding = mediaQuery.padding;

    double targetTop = screenSize.height * 0.42;
    if (renderBox != null && renderBox.hasSize) {
      final anchorPos = renderBox.localToGlobal(Offset.zero);
      final aboveSpace = anchorPos.dy - padding.top - 16;
      final belowY = anchorPos.dy + renderBox.size.height + 10;
      if (aboveSpace > 96) {
        targetTop = (anchorPos.dy - 10).clamp(padding.top + 16, screenSize.height - padding.bottom - 120);
      } else {
        targetTop = belowY.clamp(padding.top + 16, screenSize.height - padding.bottom - 120);
      }
    }

    final bool anchorAbove = renderBox != null &&
        renderBox.hasSize &&
        (renderBox.localToGlobal(Offset.zero).dy - padding.top - 16) > 96;

    _overlayEntry = OverlayEntry(
      builder: (overlayCtx) {
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: _dismissPopover,
                child: const SizedBox.expand(),
              ),
            ),
            Positioned(
              left: 20,
              right: 20,
              top: anchorAbove ? null : targetTop,
              bottom: anchorAbove
                  ? (screenSize.height - targetTop).clamp(
                      padding.bottom + 16,
                      screenSize.height - padding.top - 80,
                    )
                  : null,
              child: Material(
                color: Colors.transparent,
                child: GestureDetector(
                  onTap: _dismissPopover,
                  child: Container(
                    key: const ValueKey<String>('hold_to_peek_popover'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.modalSurface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: tokens.primaryAccent.withValues(alpha: 0.55),
                        width: 1.1,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.45),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (widget.label != null &&
                            widget.label!.trim().isNotEmpty) ...[
                          Text(
                            widget.label!.toUpperCase(),
                            style: TextStyle(
                              fontFamily: AppTheme.fontDisplay,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.8,
                              color: tokens.primaryAccent,
                            ),
                          ),
                          const SizedBox(height: 4),
                        ],
                        SelectableText(
                          trimmed,
                          style: TextStyle(
                            fontFamily: AppTheme.fontBody,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                            color: tokens.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );

    overlay.insert(_overlayEntry!);
    _autoDismissTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) _dismissPopover();
    });
  }

  @override
  void dispose() {
    _dismissPopover();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPress: _showPopover,
      child: Text(
        widget.text,
        style: widget.style,
        maxLines: widget.maxLines,
        textAlign: widget.textAlign,
        overflow: widget.overflow,
      ),
    );
  }
}
