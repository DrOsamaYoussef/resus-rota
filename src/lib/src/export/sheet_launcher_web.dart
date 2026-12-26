// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use

import 'dart:async';
import 'dart:convert';
import 'dart:html' as html;
import 'dart:typed_data';

/// Delivers a sheet on the web.
///
/// A CSV becomes a real download: a Blob and a link the browser saves, so the
/// file exists afterwards. The sheet becomes a print job: the HTML is written
/// into a hidden frame in this page and printed from there, so there is no new
/// tab to be blocked and no blank page. A `data:` URL in a new tab is blocked by
/// every current browser, which is why the old path opened an empty tab and
/// printed nothing.
///
/// Returns the file name for a download, and null for a print job.
Future<String?> deliverSheet(String filename, String contents,
    {bool print = true}) async {
  final bytes = utf8.encode(contents);
  final type = print ? 'text/html;charset=utf-8' : 'text/csv;charset=utf-8';
  final url = html.Url.createObjectUrlFromBlob(html.Blob([bytes], type));
  if (!print) {
    final anchor = html.AnchorElement(href: url)
      ..download = filename
      ..style.display = 'none';
    html.document.body?.children.add(anchor);
    anchor.click();
    anchor.remove();
    // The browser needs the URL alive while it reads it.
    Timer(const Duration(seconds: 30), () => html.Url.revokeObjectUrl(url));
    return filename;
  }

  final frame = html.IFrameElement()
    ..style.display = 'none'
    ..style.width = '0'
    ..style.height = '0';
  // The sheet asks for its own print. Reaching into the frame's window from
  // here needs a cast the compiled code refuses (`contentWindow` is a
  // cross-frame proxy, not a Window), and the frame is same-origin anyway, so
  // the call belongs inside it.
  frame.srcdoc = _withPrint(contents);
  html.document.body?.children.add(frame);
  Timer(const Duration(seconds: 60), () => frame.remove());
  return null;
}

/// The sheet with one line added at the end: print yourself once you are up.
String _withPrint(String contents) {
  const call = '<script>window.addEventListener("load", function () { '
      'window.print(); });</script>';
  final lower = contents.toLowerCase();
  final body = lower.lastIndexOf('</body>');
  if (body < 0) return '$contents$call';
  return '${contents.substring(0, body)}$call${contents.substring(body)}';
}

/// Delivers a backup file. It is a download like the CSV, with its own type, so
/// the browser keeps the extension and a reader can open it.
Future<String?> deliverBackup(String filename, String contents) async {
  final bytes = utf8.encode(contents);
  final url = html.Url.createObjectUrlFromBlob(
      html.Blob([bytes], 'application/json;charset=utf-8'));
  final anchor = html.AnchorElement(href: url)
    ..download = filename
    ..style.display = 'none';
  html.document.body?.children.add(anchor);
  anchor.click();
  anchor.remove();
  Timer(const Duration(seconds: 30), () => html.Url.revokeObjectUrl(url));
  return filename;
}

/// Delivers a workbook the app built. It goes out as bytes, not as text: an
/// .xlsx is a zip, and a workbook written through a string would be a file that
/// opens as damage. The name keeps its extension so a reader opens it with the
/// spreadsheet app rather than a browser tab.
Future<String?> deliverWorkbook(String filename, Uint8List bytes) async {
  final url = html.Url.createObjectUrlFromBlob(html.Blob(
      [bytes],
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'));
  final anchor = html.AnchorElement(href: url)
    ..download = filename
    ..style.display = 'none';
  html.document.body?.children.add(anchor);
  anchor.click();
  anchor.remove();
  Timer(const Duration(seconds: 30), () => html.Url.revokeObjectUrl(url));
  return filename;
}
