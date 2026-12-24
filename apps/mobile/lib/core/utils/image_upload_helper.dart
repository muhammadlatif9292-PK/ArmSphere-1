import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Server-aligned hard upload limit for Athlete avatars and Organization logos.
const int kMaxStandardImageUploadBytes = 2 * 1024 * 1024; // 2 MB

/// Result of inspecting raw image bytes + file name before upload.
@immutable
class ImageFormatDetectionResult {
  final String? mimeType;
  final bool isHeicOrHeif;
  final String? errorMessage;

  const ImageFormatDetectionResult({
    this.mimeType,
    this.isHeicOrHeif = false,
    this.errorMessage,
  });

  bool get isSupported => mimeType != null && !isHeicOrHeif;
}

/// Result of validating and optionally resizing an image before upload.
@immutable
class PreparedImageUploadResult {
  final bool success;
  final Uint8List? bytes;
  final String? mimeType;
  final String? fileName;
  final String? errorMessage;

  const PreparedImageUploadResult._({
    required this.success,
    this.bytes,
    this.mimeType,
    this.fileName,
    this.errorMessage,
  });

  factory PreparedImageUploadResult.ok({
    required Uint8List bytes,
    required String mimeType,
    required String fileName,
  }) =>
      PreparedImageUploadResult._(
        success: true,
        bytes: bytes,
        mimeType: mimeType,
        fileName: fileName,
      );

  factory PreparedImageUploadResult.error(String message) =>
      PreparedImageUploadResult._(
        success: false,
        errorMessage: message,
      );
}

const Set<String> _kHeifBrands = <String>{
  'heic',
  'heix',
  'hevc',
  'hevx',
  'heim',
  'heis',
  'hevm',
  'hevs',
  'mif1',
  'msf1',
};

/// Detects canonical image MIME type (`image/jpeg`, `image/png`, `image/webp`)
/// from file magic bytes, explicitly catching HEIC/HEIF photos so users receive
/// clear guidance instead of a generic server signature failure.
ImageFormatDetectionResult detectImageFormatForUpload(
  Uint8List bytes,
  String fileName,
) {
  final lowerName = fileName.trim().toLowerCase();

  if (bytes.isEmpty) {
    return const ImageFormatDetectionResult(
      errorMessage: 'Selected image file is empty. Please choose another photo.',
    );
  }

  // PNG: 89 50 4E 47 0D 0A 1A 0A
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0D &&
      bytes[5] == 0x0A &&
      bytes[6] == 0x1A &&
      bytes[7] == 0x0A) {
    return const ImageFormatDetectionResult(mimeType: 'image/png');
  }

  // WebP: RIFF....WEBP
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return const ImageFormatDetectionResult(mimeType: 'image/webp');
  }

  // JPEG: FF D8 FF
  if (bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF) {
    return const ImageFormatDetectionResult(mimeType: 'image/jpeg');
  }

  // HEIC / HEIF ISO BMFF container: ....ftyp<brand>
  if (bytes.length >= 12 &&
      bytes[4] == 0x66 && // f
      bytes[5] == 0x74 && // t
      bytes[6] == 0x79 && // y
      bytes[7] == 0x70) {
    final brand = String.fromCharCodes(bytes.sublist(8, 12)).toLowerCase();
    if (_kHeifBrands.contains(brand)) {
      return const ImageFormatDetectionResult(
        isHeicOrHeif: true,
        errorMessage:
            'HEIC/HEIF photos are not supported yet. Please pick a JPEG, PNG, or WebP image (or set Camera format to Most Compatible / JPEG).',
      );
    }
    if (brand == 'avif' || brand == 'avis') {
      return const ImageFormatDetectionResult(
        errorMessage:
            'AVIF images are not supported yet. Please choose a JPEG, PNG, or WebP image.',
      );
    }
  }

  // GIF: GIF87a / GIF89a
  if (bytes.length >= 6 &&
      bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x38) {
    return const ImageFormatDetectionResult(
      errorMessage:
          'GIF images are not supported. Please choose a JPEG, PNG, or WebP photo.',
    );
  }

  // Extension-only fallback when file extension is explicitly unsupported
  if (lowerName.endsWith('.heic') || lowerName.endsWith('.heif')) {
    return const ImageFormatDetectionResult(
      isHeicOrHeif: true,
      errorMessage:
          'HEIC/HEIF photos are not supported yet. Please pick a JPEG, PNG, or WebP image (or set Camera format to Most Compatible / JPEG).',
    );
  }

  return const ImageFormatDetectionResult(
    errorMessage: 'Please choose a valid JPEG, PNG, or WebP image.',
  );
}

/// Returns the canonical lowercase file extension for a supported MIME type.
String extensionForImageMime(String mimeType) {
  switch (mimeType.trim().toLowerCase()) {
    case 'image/png':
      return 'png';
    case 'image/webp':
      return 'webp';
    case 'image/jpeg':
    case 'image/jpg':
    default:
      return 'jpg';
  }
}

/// Produces a safe upload filename whose extension always matches [canonicalMime].
String canonicalUploadFileName(
  String rawName,
  String canonicalMime, {
  String fallbackStem = 'armsphere_image',
}) {
  final ext = extensionForImageMime(canonicalMime);
  final trimmed = rawName.trim();
  if (trimmed.isEmpty) {
    return '$fallbackStem.$ext';
  }
  final baseOnly = trimmed
      .replaceAll('\\', '/')
      .split('/')
      .last
      .replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  final dotIdx = baseOnly.lastIndexOf('.');
  final rawStem = dotIdx > 0 ? baseOnly.substring(0, dotIdx) : baseOnly;
  final cleanStem = rawStem.replaceAll(RegExp(r'^[._]+|[._]+$'), '');
  final finalStem = cleanStem.isEmpty ? fallbackStem : cleanStem;
  return '$finalStem.$ext';
}

/// Maps `image_picker` / Android / iOS platform errors into clear user-facing copy.
String formatImagePickerError(Object error) {
  if (error is PlatformException) {
    switch (error.code.toLowerCase()) {
      case 'camera_access_denied':
        return 'Camera permission is denied. Enable Camera access for ArmSphere in device Settings to take a photo.';
      case 'photo_access_denied':
      case 'gallery_access_denied':
        return 'Photo library permission is denied. Allow Photos/Media access for ArmSphere in device Settings.';
      case 'no_available_camera':
        return 'No camera is available on this device. Please choose a photo from your Gallery.';
      case 'already_active':
        return 'The photo picker is already open. Please finish or cancel your current selection.';
      case 'invalid_image':
        return 'That image could not be read. Please try a different JPEG, PNG, or WebP photo.';
      default:
        final msg = error.message?.trim();
        if (msg != null && msg.isNotEmpty) {
          return msg;
        }
    }
  }
  return 'Could not open the photo picker. Please try again.';
}

/// Attempts to downscale an oversized image using `dart:ui` so large PNG screenshots
/// can fit under the server's 2 MB cap without adding external image packages.
Future<Uint8List?> _tryDownscaleToPngUnderLimit({
  required Uint8List sourceBytes,
  required int maxBytes,
}) async {
  const List<int> targetSizes = <int>[960, 720, 512, 384];
  for (final maxDim in targetSizes) {
    ui.Codec? probeCodec;
    ui.Codec? scaledCodec;
    ui.Image? original;
    ui.Image? scaled;
    try {
      probeCodec = await ui.instantiateImageCodec(sourceBytes);
      final probeFrame = await probeCodec.getNextFrame();
      original = probeFrame.image;
      final width = original.width;
      final height = original.height;
      original.dispose();
      original = null;
      probeCodec.dispose();
      probeCodec = null;

      if (width <= 0 || height <= 0) return null;
      final bool landscape = width >= height;
      final int? targetW = landscape ? maxDim : null;
      final int? targetH = landscape ? null : maxDim;

      scaledCodec = await ui.instantiateImageCodec(
        sourceBytes,
        targetWidth: width > maxDim || height > maxDim ? targetW : width,
        targetHeight: width > maxDim || height > maxDim ? targetH : height,
      );
      final scaledFrame = await scaledCodec.getNextFrame();
      scaled = scaledFrame.image;
      final byteData = await scaled.toByteData(format: ui.ImageByteFormat.png);
      if (byteData != null) {
        final candidate = byteData.buffer.asUint8List();
        if (candidate.isNotEmpty && candidate.length <= maxBytes) {
          return candidate;
        }
      }
    } catch (_) {
      return null;
    } finally {
      original?.dispose();
      scaled?.dispose();
      probeCodec?.dispose();
      scaledCodec?.dispose();
    }
  }
  return null;
}

/// Validates magic bytes, ensures canonical filename extension, and downscales
/// oversized PNG/WebP/JPEG images when possible so uploads reliably meet the 2 MB cap.
Future<PreparedImageUploadResult> prepareImageForUpload({
  required Uint8List bytes,
  required String fileName,
  String fallbackStem = 'armsphere_image',
  int maxBytes = kMaxStandardImageUploadBytes,
  String maxSizeLabel = '2 MB',
}) async {
  final detection = detectImageFormatForUpload(bytes, fileName);
  if (!detection.isSupported || detection.mimeType == null) {
    return PreparedImageUploadResult.error(
      detection.errorMessage ??
          'Please choose a valid JPEG, PNG, or WebP image.',
    );
  }

  Uint8List finalBytes = bytes;
  String finalMime = detection.mimeType!;

  if (finalBytes.length > maxBytes) {
    final resized = await _tryDownscaleToPngUnderLimit(
      sourceBytes: finalBytes,
      maxBytes: maxBytes,
    );
    if (resized != null) {
      finalBytes = resized;
      finalMime = 'image/png';
    } else {
      final mb = (bytes.length / (1024 * 1024)).toStringAsFixed(1);
      return PreparedImageUploadResult.error(
        'Selected image is $mb MB, which exceeds the $maxSizeLabel limit. Please crop it or choose a smaller JPEG/WebP photo.',
      );
    }
  }

  final canonicalName = canonicalUploadFileName(
    fileName,
    finalMime,
    fallbackStem: fallbackStem,
  );

  return PreparedImageUploadResult.ok(
    bytes: finalBytes,
    mimeType: finalMime,
    fileName: canonicalName,
  );
}
