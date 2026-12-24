import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Pure-math CustomPainter for the ArmSphere Hybrid Curved-Cradle + Luminous Dot
/// floating navigation capsule.
///
/// Renders:
/// - Smoked-glass floating capsule (`capsuleFill`) with zero `BackdropFilter`.
/// - Smooth, symmetrical concave top-edge cradle centered on [normalizedIndex]
///   (`0.0 .. tabCount - 1`) that glides horizontally without warping borders.
/// - Crisp hairline perimeter (`capsuleBorder`) plus metallic crown sheen
///   (`topHairline`) tracing the cradle rim.
/// - A refined luminous orb (`dotColor`) nestled inside the cradle directly
///   above the active tab icon with a tight ambient halo (no neon smudge).
class HybridCradleDockPainter extends CustomPainter {
  final double normalizedIndex;
  final int tabCount;
  final Color capsuleFill;
  final Color capsuleBorder;
  final Color topHairline;
  final Color dotColor;
  final Color shadowColor;
  final bool isLight;
  final double topInset;
  final double cornerRadius;

  const HybridCradleDockPainter({
    required this.normalizedIndex,
    required this.tabCount,
    required this.capsuleFill,
    required this.capsuleBorder,
    required this.topHairline,
    required this.dotColor,
    required this.shadowColor,
    required this.isLight,
    this.topInset = 5.0,
    this.cornerRadius = 26.0,
  });

  Path _buildCapsulePath(Size size) {
    final w = size.width;
    final h = size.height;
    final top = topInset;
    final r = math.min(cornerRadius, math.min((h - top) / 2, w / 2));

    final safeCount = math.max(1, tabCount);
    final slotW = w / safeCount;
    final clampedIdx = normalizedIndex.clamp(0.0, (safeCount - 1).toDouble());
    final rawCenterX = slotW * (clampedIdx + 0.5);

    // Subtle concave cradle notch parameters (pure math, crisp at 320–1200dp).
    final halfSpan = math.min(26.0, slotW * 0.42);
    final cradleDepth = 6.2;
    final minCenter = r + halfSpan * 0.55;
    final maxCenter = math.max(minCenter, w - r - halfSpan * 0.55);
    final cx = rawCenterX.clamp(minCenter, maxCenter);

    final startX = math.max(r, cx - halfSpan);
    final endX = math.min(w - r, cx + halfSpan);
    final actualHalf = math.max(6.0, (endX - startX) / 2);
    final midX = (startX + endX) / 2;

    final path = Path();
    path.moveTo(r, top);

    // Top edge into cradle left lip
    if (startX > r) {
      path.lineTo(startX, top);
    }

    // Symmetrical smooth concave cradle dip (C1 continuous horizontal tangents)
    path.cubicTo(
      startX + actualHalf * 0.36,
      top,
      midX - actualHalf * 0.44,
      top + cradleDepth,
      midX,
      top + cradleDepth,
    );
    path.cubicTo(
      midX + actualHalf * 0.44,
      top + cradleDepth,
      endX - actualHalf * 0.36,
      top,
      endX,
      top,
    );

    // Top edge to top-right corner
    path.lineTo(w - r, top);
    path.arcToPoint(
      Offset(w, top + r),
      radius: Radius.circular(r),
      clockwise: true,
    );
    path.lineTo(w, h - r);
    path.arcToPoint(
      Offset(w - r, h),
      radius: Radius.circular(r),
      clockwise: true,
    );
    path.lineTo(r, h);
    path.arcToPoint(
      Offset(0, h - r),
      radius: Radius.circular(r),
      clockwise: true,
    );
    path.lineTo(0, top + r);
    path.arcToPoint(
      Offset(r, top),
      radius: Radius.circular(r),
      clockwise: true,
    );
    path.close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final capsulePath = _buildCapsulePath(size);

    // Elevation shadow matched to capsule contour (follows cradle cleanly).
    canvas.drawShadow(
      capsulePath,
      shadowColor,
      isLight ? 8.0 : 14.0,
      false,
    );

    // Smoked-glass capsule fill (subtle vertical sheen for physical depth).
    final fillRect = Rect.fromLTWH(0, topInset, size.width, size.height - topInset);
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Color.lerp(capsuleFill, Colors.white, isLight ? 0.14 : 0.04) ?? capsuleFill,
          capsuleFill,
        ],
      ).createShader(fillRect)
      ..style = PaintingStyle.fill;
    canvas.drawPath(capsulePath, fillPaint);

    // Crisp outer hairline border.
    final borderPaint = Paint()
      ..color = capsuleBorder
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..isAntiAlias = true;
    canvas.drawPath(capsulePath, borderPaint);

    // Metallic crown highlight sweeping across the top edge & cradle contour.
    final topLipPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        stops: const [0.0, 0.2, 0.5, 0.8, 1.0],
        colors: [
          topHairline.withValues(alpha: 0.0),
          topHairline.withValues(alpha: 0.65),
          topHairline,
          topHairline.withValues(alpha: 0.65),
          topHairline.withValues(alpha: 0.0),
        ],
      ).createShader(fillRect)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..isAntiAlias = true;
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(16, 0, math.max(0.0, size.width - 32), topInset + 12));
    canvas.drawPath(capsulePath, topLipPaint);
    canvas.restore();

    // Luminous Active Orb / Dot nestled cleanly inside the cradle.
    final safeCount = math.max(1, tabCount);
    final slotW = size.width / safeCount;
    final clampedIdx = normalizedIndex.clamp(0.0, (safeCount - 1).toDouble());
    final r = math.min(cornerRadius, math.min((size.height - topInset) / 2, size.width / 2));
    final halfSpan = math.min(26.0, slotW * 0.42);
    final minCenter = r + halfSpan * 0.55;
    final maxCenter = math.max(minCenter, size.width - r - halfSpan * 0.55);
    final dotCenter = Offset(
      (slotW * (clampedIdx + 0.5)).clamp(minCenter, maxCenter),
      topInset + 0.4,
    );

    // Controlled ambient halo (crisp — zero muddy neon smudge).
    final haloPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          dotColor.withValues(alpha: isLight ? 0.34 : 0.42),
          dotColor.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromCircle(center: dotCenter, radius: 10.5));
    canvas.drawCircle(dotCenter, 10.5, haloPaint);

    // Solid luminous core orb (5.0dp diameter) with tiny specular center.
    final dotPaint = Paint()
      ..color = dotColor
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    canvas.drawCircle(dotCenter, 2.5, dotPaint);

    final specularPaint = Paint()
      ..color = Colors.white.withValues(alpha: isLight ? 0.55 : 0.72)
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    canvas.drawCircle(dotCenter + const Offset(-0.6, -0.6), 0.9, specularPaint);
  }

  @override
  bool shouldRepaint(covariant HybridCradleDockPainter oldDelegate) {
    return oldDelegate.normalizedIndex != normalizedIndex ||
        oldDelegate.tabCount != tabCount ||
        oldDelegate.capsuleFill != capsuleFill ||
        oldDelegate.capsuleBorder != capsuleBorder ||
        oldDelegate.topHairline != topHairline ||
        oldDelegate.dotColor != dotColor ||
        oldDelegate.shadowColor != shadowColor ||
        oldDelegate.isLight != isLight ||
        oldDelegate.topInset != topInset ||
        oldDelegate.cornerRadius != cornerRadius;
  }
}
