import 'dart:typed_data';

/// Non-web stub for triggering a browser file download.
Future<void> triggerBrowserFileDownload({
  required Uint8List bytes,
  required String fileName,
  String mimeType = 'text/csv;charset=utf-8',
}) async {
  // No-op on non-web targets (e.g. VM unit tests).
}
