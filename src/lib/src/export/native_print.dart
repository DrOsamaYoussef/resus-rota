/// Printing on a phone or tablet, as opposed to in a browser.
///
/// The sheet is one document with two carriers. On the web it is HTML written
/// into a hidden frame and printed by the browser; here the same HTML is
/// rendered to a PDF and handed to the platform's own print sheet (Android's
/// PrintManager, iOS's print controller), so the head gets the same page and
/// can still choose "Save as PDF".
///
/// The HTML is converted on the device, which renders it through a WebView. The
/// tint and the weekend rule are in that HTML as CSS, so they travel, but they
/// are only proven once the PDF this produces has been looked at on the device.
library;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:printing/printing.dart';

/// True when this build can print through the platform rather than the browser.
bool get canPrintNatively => !kIsWeb;

/// Sends [html] to the platform print sheet. Returns false when the head backs
/// out of the print sheet, and throws when the conversion fails, so the caller
/// can say what died instead of looking like a dead button.
Future<bool> printSheetNative(String html, {required String name}) async {
  if (kIsWeb) return false;
  return Printing.layoutPdf(
    onLayout: (format) => Printing.convertHtml(
      html: html,
      format: format,
    ),
  );
}
