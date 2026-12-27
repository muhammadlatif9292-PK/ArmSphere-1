import 'package:flutter/material.dart';

/// Shared zero-blur, sapphire-crystal reflective glass sheen painter for
/// pointer hover states across ArmSphere cards and primary buttons.
///
/// Replaces flat tinted circular blobs with two crisp physical reflections:
/// 1. A tilted diagonal specular band gliding smoothly with the cursor X/Y
///    position (pure cool-white light — zero muddy yellow/brown color wash).
/// 2. A narrow top-edge refraction glint tracking directly above the cursor,
///    simulating overhead arena light catching beveled crystal glass.
class GlassReflectionPainter extends CustomPainter {
  final Offset focalPoint;
  final bool isLight;
  final double intensity;

  const GlassReflectionPainter({
    required this.focalPoint,
    required this.isLight,
    this.intensity = 1.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0 || intensity <= 0.0) return;
    final double clamped = intensity.clamp(0.0, 1.5);
    final double nx = (focalPoint.dx / size.width).clamp(0.0, 1.0);
    final double center = (nx * 1.16) - 0.08;

    final double peakAlpha = (isLight ? 0.24 : 0.115) * clamped;
    final double shoulderAlpha = (isLight ? 0.08 : 0.032) * clamped;
    final double secondaryAlpha = (isLight ? 0.05 : 0.018) * clamped;

    final Rect rect = Offset.zero & size;

    // 1. Primary tilted crystal sheen band (clean diagonal white reflection)
    final double s0 = (center - 0.30).clamp(0.0, 1.0);
    final double s1 = (center - 0.11).clamp(s0, 1.0);
    final double s2 = center.clamp(s1, 1.0);
    final double s3 = (center + 0.09).clamp(s2, 1.0);
    final double s4 = (center + 0.28).clamp(s3, 1.0);

    final Paint sheenPaint = Paint()
      ..shader = LinearGradient(
        begin: const Alignment(-1.0, -0.72),
        end: const Alignment(1.0, 0.72),
        stops: <double>[s0, s1, s2, s3, s4],
        colors: <Color>[
          const Color(0x00FFFFFF),
          Color.fromRGBO(255, 255, 255, shoulderAlpha),
          Color.fromRGBO(255, 255, 255, peakAlpha),
          Color.fromRGBO(255, 255, 255, secondaryAlpha),
          const Color(0x00FFFFFF),
        ],
      ).createShader(rect);
    canvas.drawRect(rect, sheenPaint);

    // 2. Razor-sharp top-edge refraction glint following cursor X
    final double rimAlpha = (isLight ? 0.58 : 0.42) * clamped;
    final double rimCenter = nx;
    final double r0 = (rimCenter - 0.24).clamp(0.0, 1.0);
    final double r1 = rimCenter.clamp(r0, 1.0);
    final double r2 = (rimCenter + 0.24).clamp(r1, 1.0);

    final Rect rimRect = Rect.fromLTWH(0, 0, size.width, 1.6);
    final Paint rimPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        stops: <double>[r0, r1, r2],
        colors: <Color>[
          const Color(0x00FFFFFF),
          Color.fromRGBO(255, 255, 255, rimAlpha),
          const Color(0x00FFFFFF),
        ],
      ).createShader(rimRect);
    canvas.drawRect(rimRect, rimPaint);

    // 3. Whisper-thin left-top diagonal corner frost sheen
    final Paint cornerPaint = Paint()
      ..shader = RadialGradient(
        center: Alignment((nx * 2.0) - 1.0, -1.05),
        radius: 0.75,
        colors: <Color>[
          Color.fromRGBO(255, 255, 255, (isLight ? 0.14 : 0.055) * clamped),
          const Color(0x00FFFFFF),
        ],
      ).createShader(rect);
    canvas.drawRect(rect, cornerPaint);
  }

  @override
  bool shouldRepaint(covariant GlassReflectionPainter oldDelegate) =>
      oldDelegate.focalPoint != focalPoint ||
      oldDelegate.isLight != isLight ||
      oldDelegate.intensity != intensity;
}
