import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// One page of paper holding the sheet's own pixels.
///
/// The print path used to hand the browser an HTML document, which made the
/// printed sheet a second drawing of the month. Now the sheet is drawn once as
/// a widget, captured once as an image, and the print is that image on the
/// department's paper: what prints is what the head saw.
Future<Uint8List> sheetPdfFromPng(Uint8List png,
    {String paperSize = 'A4'}) async {
  final format = switch (paperSize) {
    'A3' => PdfPageFormat.a3,
    'Letter' => PdfPageFormat.letter,
    'Legal' => PdfPageFormat.legal,
    _ => PdfPageFormat.a4,
  };
  final document = pw.Document();
  final image = pw.MemoryImage(png);
  document.addPage(pw.Page(
    pageFormat: format.landscape,
    margin: pw.EdgeInsets.zero,
    build: (context) =>
        pw.Image(image, fit: pw.BoxFit.contain, width: format.width, height: format.height),
  ));
  return document.save();
}
