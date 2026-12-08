import 'package:flutter/material.dart';
import 'package:qr/qr.dart';
import '../theme/app_theme.dart';

/// Standards-compliant ISO/IEC 18004 QR Code renderer used for the single
/// permanent User Profile QR Identity in Settings & Profile.
///
/// Renders a genuine, camera-scannable QR matrix with a clean white quiet zone
/// so `mobile_scanner` and standard optical QR readers decode it reliably.
class ArmSphereQrMatrixView extends StatelessWidget {
  final String payload;
  final double size;

  const ArmSphereQrMatrixView({
    super.key,
    String? payload,
    String? data,
    this.size = 220,
  }) : payload = payload ?? data ?? '';

  @override
  Widget build(BuildContext context) {
    final effectivePayload =
        payload.trim().isEmpty ? 'ARMSPHERE-ATHLETE-QR:UNASSIGNED' : payload.trim();

    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.goldPrimary, width: 1.8),
        boxShadow: [
          BoxShadow(
            color: AppTheme.goldPrimary.withValues(alpha: 0.22),
            blurRadius: 18,
            spreadRadius: 1,
          ),
        ],
      ),
      child: CustomPaint(
        painter: _IsoQrCodePainter(payload: effectivePayload),
        size: Size.square((size - 32).clamp(48.0, 1024.0)),
      ),
    );
  }
}

class _IsoQrCodePainter extends CustomPainter {
  final String payload;
  final QrImage _qrImage;

  _IsoQrCodePainter({required this.payload})
      : _qrImage = QrImage(
          QrCode.fromData(
            data: payload,
            errorCorrectLevel: QrErrorCorrectLevel.M,
          ),
        );

  @override
  void paint(Canvas canvas, Size size) {
    final int moduleCount = _qrImage.moduleCount;
    if (moduleCount <= 0 || size.width <= 0 || size.height <= 0) return;

    // 2-module quiet zone inside the white card for instant camera detection
    const int quietModules = 2;
    final int totalModules = moduleCount + (quietModules * 2);
    final double cell = size.width / totalModules;

    final Paint darkPaint = Paint()
      ..color = const Color(0xFF070A11)
      ..style = PaintingStyle.fill
      ..isAntiAlias = false;

    for (int row = 0; row < moduleCount; row++) {
      for (int col = 0; col < moduleCount; col++) {
        if (_qrImage.isDark(row, col)) {
          final double left = (col + quietModules) * cell;
          final double top = (row + quietModules) * cell;
          canvas.drawRect(
            Rect.fromLTWH(left, top, cell + 0.35, cell + 0.35),
            darkPaint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _IsoQrCodePainter oldDelegate) =>
      oldDelegate.payload != payload;
}
