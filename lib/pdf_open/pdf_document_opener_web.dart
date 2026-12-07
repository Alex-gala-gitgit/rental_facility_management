import 'dart:convert';
import 'dart:html' as html;
import 'dart:typed_data';

void openSavedPdfInBrowser(Uint8List bytes) {
  final url =
      html.Url.createObjectUrlFromBlob(html.Blob([bytes], 'application/pdf'));
  try {
    // Open the ready file directly from the tap, before Safari loses the gesture.
    final html.WindowBase? tab = html.window.open(url, '_blank');
    if (tab == null) throw StateError('The browser blocked the PDF tab.');
  } catch (_) {
    html.Url.revokeObjectUrl(url);
    rethrow;
  }
  Future<void>.delayed(
    const Duration(minutes: 5),
    () => html.Url.revokeObjectUrl(url),
  );
}

Future<void> openPdfDocument({
  required String fileName,
  required Future<Uint8List> Function() build,
}) async {
  // Reserve the tab synchronously while this call still belongs to the user's
  // button press. Browsers otherwise block window.open after PDF generation.
  final previewWindow = html.window.open('', '_blank');
  try {
    final bytes = await build();
    if (bytes.isEmpty) throw StateError('The generated PDF is empty.');
    // Do not navigate the new tab to a blob URL. On iOS Safari the blob can
    // belong to the opener's WebKit process and become unavailable in the new
    // tab, which surfaces as WebKitBlobResource error 1. Generated invoices
    // are small enough to hand off as an in-memory PDF data URL instead.
    final dataUrl = 'data:application/pdf;base64,${base64Encode(bytes)}';
    previewWindow.location.href = dataUrl;
  } catch (_) {
    previewWindow.close();
    rethrow;
  }
}

Future<void> openIssuedPdfDocument({
  required String fileName,
  required Future<Uri> Function() resolveUrl,
  required Future<Uint8List> Function() build,
}) async {
  // Keep this synchronous with the button press so mobile Safari permits the
  // new tab. Navigate to the signed HTTPS URL directly; Safari may leave
  // asynchronously generated data/blob PDF URLs stuck at about:blank.
  final previewWindow = html.window.open('about:blank', '_blank');
  try {
    final uri = await resolveUrl();
    if (uri.scheme != 'https') {
      throw StateError('The invoice PDF link is invalid.');
    }
    previewWindow.location.href = uri.toString();
  } catch (_) {
    previewWindow.close();
    rethrow;
  }
}
