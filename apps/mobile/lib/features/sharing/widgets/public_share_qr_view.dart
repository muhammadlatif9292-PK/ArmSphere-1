import 'package:flutter/material.dart';
import 'package:qr/qr.dart';
import '../models/share_card_models.dart';

/// Isolated Public Share URL QR renderer strictly for Path A public links.
///
/// SECURITY BOUNDARY:
/// Completely separate from [OfficialQrPassSheet] and [ArmSphereQrMatrixView].
/// Calls [PublicShareLinkConfig.assertSafePublicSharePayload] so it can ONLY
/// ever encode a verified `https://` public URL and NEVER encodes
/// `ARMSPHERE-ATHLETE-QR:<userId>`.
class PublicShareQrMatrixView extends StatelessWidget {
  final String publicUrl;
  final double size;
  final Color borderColor;

  const PublicShareQrMatrixView({
    super.key,
    required this.publicUrl,
    this.size = 76,
    this.borderColor = const Color(0xFFD4AF5A),
  });

  @override
  Widget build(BuildContext context) {
    final safeUrl = PublicShareLinkConfig.assertSafePublicSharePayload(
      publicUrl,
    );

    return Semantics(
      label: 'Public ArmSphere profile QR link',
      image: true,
      child: Container(
        key: const ValueKey<String>('public_share_qr_matrix'),
        width: size,
        height: size,
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: borderColor, width: 1.4),
        ),
        child: CustomPaint(
          painter: _PublicUrlQrPainter(payload: safeUrl),
          size: Size.square((size - 10).clamp(32.0, 256.0)),
        ),
      ),
    );
  }
}

class _PublicUrlQrPainter extends CustomPainter {
  final String payload;
  final QrImage _qrImage;

  _PublicUrlQrPainter({required this.payload})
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

    const int quietModules = 2;
    final int totalModules = moduleCount + (quietModules * 2);
    final double cell = size.width / totalModules;

    final paint = Paint()
      ..color = const Color(0xFF0A0D14)
      ..style = PaintingStyle.fill
      ..isAntiAlias = false;

    for (int row = 0; row < moduleCount; row++) {
      for (int col = 0; col < moduleCount; col++) {
        if (_qrImage.isDark(row, col)) {
          canvas.drawRect(
            Rect.fromLTWH(
              (col + quietModules) * cell,
              (row + quietModules) * cell,
              cell + 0.3,
              cell + 0.3,
            ),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PublicUrlQrPainter oldDelegate) =>
      oldDelegate.payload != payload;
}
