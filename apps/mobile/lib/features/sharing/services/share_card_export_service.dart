import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'share_card_web_download_stub.dart'
    if (dart.library.html) 'share_card_web_download_web.dart';

/// Computes a memory-safe [RenderRepaintBoundary.toImage] pixel ratio targeting
/// 1080×1920 where device memory allows, while capping ratios cleanly on
/// constrained / low-memory devices so export never causes OOM crashes.
double computeSafeExportPixelRatio({
  required Size logicalSize,
  double targetWidth = 1080.0,
  double targetHeight = 1920.0,
  double maxPixelRatio = 3.5,
  bool lowMemoryMode = false,
}) {
  if (logicalSize.width <= 0 || logicalSize.height <= 0) {
    return lowMemoryMode ? 1.5 : 2.0;
  }
  final ratioW = targetWidth / logicalSize.width;
  final ratioH = targetHeight / logicalSize.height;
  final ideal = math.min(ratioW, ratioH);
  final effectiveCap = lowMemoryMode ? math.min(maxPixelRatio, 2.0) : maxPixelRatio;
  final clamped = ideal.clamp(1.0, effectiveCap);
  // Secondary byte-budget safeguard (~16 MP max RGBA buffer even on weird aspect ratios)
  const double maxTotalPixels = 1080.0 * 1920.0 * 1.25;
  final projectedPixels =
      (logicalSize.width * clamped) * (logicalSize.height * clamped);
  if (projectedPixels > maxTotalPixels && projectedPixels > 0) {
    final scaleBack = math.sqrt(maxTotalPixels / projectedPixels);
    return (clamped * scaleBack).clamp(1.0, effectiveCap);
  }
  return clamped;
}

@immutable
class ShareCardCaptureResult {
  final Uint8List? pngBytes;
  final int widthPx;
  final int heightPx;
  final double pixelRatio;
  final String? errorMessage;

  const ShareCardCaptureResult({
    required this.pngBytes,
    required this.widthPx,
    required this.heightPx,
    required this.pixelRatio,
    this.errorMessage,
  });

  bool get isSuccess => pngBytes != null && pngBytes!.isNotEmpty;
}

@immutable
class ShareCardPlatformActionResult {
  final bool success;
  final bool unsupportedPlatform;
  final String message;

  const ShareCardPlatformActionResult({
    required this.success,
    this.unsupportedPlatform = false,
    required this.message,
  });
}

/// Abstract platform delegate for native share sheet and gallery image saving,
/// cleanly injectable in tests without external plugin lock-in.
abstract class ShareCardPlatformDelegate {
  Future<ShareCardPlatformActionResult> sharePng({
    required Uint8List pngBytes,
    required String fileName,
    required String shareText,
    String? subject,
  });

  Future<ShareCardPlatformActionResult> savePngToGallery({
    required Uint8List pngBytes,
    required String fileName,
  });
}

class _MethodChannelShareCardDelegate implements ShareCardPlatformDelegate {
  static const MethodChannel _channel =
      MethodChannel('com.armsphere.mobile/share_cards');

  const _MethodChannelShareCardDelegate();

  @override
  Future<ShareCardPlatformActionResult> sharePng({
    required Uint8List pngBytes,
    required String fileName,
    required String shareText,
    String? subject,
  }) async {
    try {
      final ok = await _channel.invokeMethod<bool>(
        'shareCardImage',
        <String, dynamic>{
          'bytes': pngBytes,
          'fileName': fileName,
          'text': shareText,
          if (subject != null) 'subject': subject,
        },
      );
      if (ok == true) {
        return const ShareCardPlatformActionResult(
          success: true,
          message: 'Share sheet opened',
        );
      }
      return const ShareCardPlatformActionResult(
        success: false,
        message: 'Could not open native share sheet.',
      );
    } on MissingPluginException {
      return const ShareCardPlatformActionResult(
        success: false,
        unsupportedPlatform: true,
        message: 'Native image sharing is unavailable on this platform.',
      );
    } catch (e) {
      return ShareCardPlatformActionResult(
        success: false,
        message: 'Share failed: $e',
      );
    }
  }

  @override
  Future<ShareCardPlatformActionResult> savePngToGallery({
    required Uint8List pngBytes,
    required String fileName,
  }) async {
    if (kIsWeb) {
      final downloaded = await triggerWebPngDownload(
        pngBytes: pngBytes,
        fileName: fileName,
      );
      if (downloaded) {
        return const ShareCardPlatformActionResult(
          success: true,
          message: 'Downloaded PNG card to your browser.',
        );
      }
      return const ShareCardPlatformActionResult(
        success: false,
        message: 'Could not start browser download.',
      );
    }
    try {
      final ok = await _channel.invokeMethod<bool>(
        'saveCardImage',
        <String, dynamic>{
          'bytes': pngBytes,
          'fileName': fileName,
        },
      );
      if (ok == true) {
        return const ShareCardPlatformActionResult(
          success: true,
          message: 'Saved to Gallery • Pictures/ArmSphere',
        );
      }
      return const ShareCardPlatformActionResult(
        success: false,
        message: 'Could not save card image to gallery.',
      );
    } on PlatformException catch (e) {
      if (e.code == 'PERMISSION_DENIED') {
        return ShareCardPlatformActionResult(
          success: false,
          message: e.message?.trim().isNotEmpty == true
              ? e.message!.trim()
              : 'Storage permission is required to save share cards. Allow Photos/Media access in device Settings.',
        );
      }
      if (e.code == 'PERMISSION_PENDING') {
        return const ShareCardPlatformActionResult(
          success: false,
          message: 'Please finish the current storage permission prompt first.',
        );
      }
      return ShareCardPlatformActionResult(
        success: false,
        message: e.message?.trim().isNotEmpty == true
            ? e.message!.trim()
            : 'Could not save card image to gallery.',
      );
    } on MissingPluginException {
      return const ShareCardPlatformActionResult(
        success: false,
        unsupportedPlatform: true,
        message: 'Gallery image saving is unavailable on this platform.',
      );
    } catch (e) {
      return ShareCardPlatformActionResult(
        success: false,
        message: 'Save failed: $e',
      );
    }
  }
}

/// Memory-safe RepaintBoundary rasterizer and native Share/Save coordinator.
///
/// Guarantees:
/// - Caps raster pixel ratio via [computeSafeExportPixelRatio].
/// - Disposes [ui.Image] immediately inside `finally` after encoding PNG bytes.
/// - Retries once at a lower ratio on memory pressure / OOM and returns a clean
///   [ShareCardCaptureResult] error instead of crashing.
class ShareCardExportService {
  static ShareCardPlatformDelegate _platformDelegate =
      const _MethodChannelShareCardDelegate();

  static ShareCardPlatformDelegate get platformDelegate => _platformDelegate;

  @visibleForTesting
  static void overridePlatformDelegateForTesting(
    ShareCardPlatformDelegate delegate,
  ) {
    _platformDelegate = delegate;
  }

  @visibleForTesting
  static void resetPlatformDelegateForTesting() {
    _platformDelegate = const _MethodChannelShareCardDelegate();
  }

  /// Captures a [RepaintBoundary] identified by [boundaryKey] into PNG bytes,
  /// releasing native [ui.Image] resources immediately.
  static Future<ShareCardCaptureResult> captureBoundaryPng(
    GlobalKey boundaryKey, {
    bool lowMemoryMode = false,
    double maxPixelRatio = 3.5,
  }) async {
    final renderObject = boundaryKey.currentContext?.findRenderObject();
    if (renderObject is! RenderRepaintBoundary) {
      return const ShareCardCaptureResult(
        pngBytes: null,
        widthPx: 0,
        heightPx: 0,
        pixelRatio: 1.0,
        errorMessage: 'Card preview is not ready to capture yet.',
      );
    }

    final logicalSize = renderObject.size;
    if (logicalSize.isEmpty) {
      return const ShareCardCaptureResult(
        pngBytes: null,
        widthPx: 0,
        heightPx: 0,
        pixelRatio: 1.0,
        errorMessage: 'Card preview has zero layout bounds.',
      );
    }

    final primaryRatio = computeSafeExportPixelRatio(
      logicalSize: logicalSize,
      maxPixelRatio: maxPixelRatio,
      lowMemoryMode: lowMemoryMode,
    );

    final firstAttempt = await _rasterizeOnce(
      renderObject,
      pixelRatio: primaryRatio,
    );
    if (firstAttempt.isSuccess) return firstAttempt;

    // Graceful low-memory retry at conservative ratio if initial capture failed.
    if (primaryRatio > 1.5) {
      return _rasterizeOnce(renderObject, pixelRatio: 1.5);
    }
    return firstAttempt;
  }

  static Future<ShareCardCaptureResult> _rasterizeOnce(
    RenderRepaintBoundary boundary, {
    required double pixelRatio,
  }) async {
    ui.Image? image;
    try {
      image = await boundary.toImage(pixelRatio: pixelRatio);
      final widthPx = image.width;
      final heightPx = image.height;
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) {
        return ShareCardCaptureResult(
          pngBytes: null,
          widthPx: widthPx,
          heightPx: heightPx,
          pixelRatio: pixelRatio,
          errorMessage: 'Could not encode PNG image bytes.',
        );
      }
      final bytes = byteData.buffer.asUint8List(
        byteData.offsetInBytes,
        byteData.lengthInBytes,
      );
      return ShareCardCaptureResult(
        pngBytes: bytes,
        widthPx: widthPx,
        heightPx: heightPx,
        pixelRatio: pixelRatio,
      );
    } on OutOfMemoryError {
      return ShareCardCaptureResult(
        pngBytes: null,
        widthPx: 0,
        heightPx: 0,
        pixelRatio: pixelRatio,
        errorMessage: 'Device memory limit reached while exporting image.',
      );
    } catch (e) {
      return ShareCardCaptureResult(
        pngBytes: null,
        widthPx: 0,
        heightPx: 0,
        pixelRatio: pixelRatio,
        errorMessage: 'Unable to export card image: $e',
      );
    } finally {
      try {
        image?.dispose();
      } catch (_) {}
    }
  }

  static Future<ShareCardPlatformActionResult> shareCapturedCard({
    required Uint8List pngBytes,
    required String fileName,
    required String shareText,
    String? subject,
  }) {
    return _platformDelegate.sharePng(
      pngBytes: pngBytes,
      fileName: fileName,
      shareText: shareText,
      subject: subject,
    );
  }

  static Future<ShareCardPlatformActionResult> saveCapturedCard({
    required Uint8List pngBytes,
    required String fileName,
  }) {
    return _platformDelegate.savePngToGallery(
      pngBytes: pngBytes,
      fileName: fileName,
    );
  }
}
