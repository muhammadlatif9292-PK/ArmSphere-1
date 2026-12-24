// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:html' as html;
import 'dart:typed_data';

/// Triggers a direct browser file download of a rendered PNG share card on
/// Flutter Web without requiring a native gallery plugin.
Future<bool> triggerWebPngDownload({
  required Uint8List pngBytes,
  required String fileName,
}) async {
  try {
    final safeName = fileName.trim().isEmpty
        ? 'armsphere_card.png'
        : (fileName.toLowerCase().endsWith('.png')
            ? fileName.trim()
            : '${fileName.trim()}.png');
    final blob = html.Blob(<dynamic>[pngBytes], 'image/png');
    final url = html.Url.createObjectUrlFromBlob(blob);
    final anchor = html.AnchorElement(href: url)
      ..download = safeName
      ..style.display = 'none';
    html.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    Future<void>.delayed(
      const Duration(seconds: 1),
      () => html.Url.revokeObjectUrl(url),
    );
    return true;
  } catch (_) {
    return false;
  }
}
