// lib/features/verification/services/cnic_ocr_service.dart
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/verification_models.dart';

/// Abstraction for on-device CNIC text extraction.
///
/// Important honesty & security boundary:
/// - OCR ONLY extracts candidate text from the athlete's captured CNIC photo
///   to help pre-fill form fields.
/// - It NEVER authenticates a government record or verifies identity.
/// - If on-device OCR is unavailable or fails on a device, the flow smoothly
///   falls back to manual entry and confirmation without blocking submission.
abstract class CnicOcrExtractor {
  Future<CnicOcrParseResult> extractFromImagePath(String imagePath);
}

class PlatformCnicOcrExtractor implements CnicOcrExtractor {
  static const MethodChannel _channel = MethodChannel('com.armsphere.app/cnic_ocr');

  const PlatformCnicOcrExtractor();

  @override
  Future<CnicOcrParseResult> extractFromImagePath(String imagePath) async {
    try {
      final rawText = await _channel.invokeMethod<String>(
        'recognizeTextFromFile',
        <String, dynamic>{'imagePath': imagePath},
      );
      if (rawText == null || rawText.trim().isEmpty) {
        return const CnicOcrParseResult(
          manualFallbackUsed: true,
          note:
              'Automatic text reading returned no text. Please enter your CNIC details manually.',
        );
      }
      return parseCnicOcrText(rawText);
    } on MissingPluginException {
      return const CnicOcrParseResult(
        manualFallbackUsed: true,
        note:
            'On-device OCR is unavailable on this device. Please enter your CNIC details manually.',
      );
    } catch (_) {
      return const CnicOcrParseResult(
        manualFallbackUsed: true,
        note:
            'Could not read the CNIC automatically. Please enter and verify your details manually.',
      );
    }
  }
}

final cnicOcrExtractorProvider = Provider<CnicOcrExtractor>((ref) {
  return const PlatformCnicOcrExtractor();
});
