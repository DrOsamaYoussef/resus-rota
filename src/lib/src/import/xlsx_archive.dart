/// An .xlsx workbook, opened as the parts it actually is.
///
/// A workbook is a zip of XML parts. The sheet a person sees is named in
/// `xl/workbook.xml` and its real part is named by the relationship id, never by
/// the file name: one department's file stores `xl/worksheets/sheet1.xml`, ours
/// would store `xl/worksheets/JANUARY-2027.xml`, and a reader that looks for a
/// name reads exactly one of them. This reader resolves sheets through the
/// relationships, so both are the same file to it.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// One worksheet, by the name on its tab and the part that holds it.
class SheetPart {
  /// The tab name a person sees, e.g. `JANUARY 2027`.
  final String name;

  /// The part inside the zip, e.g. `xl/worksheets/sheet1.xml`.
  final String path;

  const SheetPart(this.name, this.path);

  @override
  String toString() => '$name -> $path';
}

/// What a workbook holds, read once and kept as text.
class XlsxArchive {
  /// Every part by its path inside the zip.
  final Map<String, String> parts;

  /// The shared string table, in order: cells point at it by index.
  final List<String> sharedStrings;

  /// The fill colour of each cell style, by style index, as `RRGGBB`, or null
  /// when that style carries no fill. Weekend shading is read from here rather
  /// than guessed from a colour's meaning.
  final List<String?> fillByStyle;

  /// The sheets in workbook order.
  final List<SheetPart> sheets;
  final Set<int> dateStyles;
  final bool date1904;
  final Map<String, Uint8List> images;

  const XlsxArchive({
    required this.parts,
    required this.sharedStrings,
    required this.fillByStyle,
    required this.sheets,
    this.dateStyles = const {},
    this.date1904 = false,
    this.images = const {},
  });

  /// Opens a workbook. Throws [XlsxFormatException] when the bytes are not a
  /// workbook this reader can follow, with the reason a person can act on.
  static XlsxArchive open(Uint8List bytes) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } catch (e) {
      throw XlsxFormatException('this file is not a zip archive: $e');
    }
    final parts = <String, String>{};
    final images = <String, Uint8List>{};
    for (final file in archive) {
      if (!file.isFile) continue;
      final name = file.name;
      if (name.startsWith('xl/media/') &&
          RegExp(r'\.(png|jpe?g)$', caseSensitive: false).hasMatch(name) &&
          file.size <= 2 * 1024 * 1024) {
        images[name] = Uint8List.fromList(file.content);
        continue;
      }
      if (!name.endsWith('.xml') && !name.endsWith('.rels')) continue;
      try {
        parts[name] = utf8.decode(file.content as List<int>);
      } catch (_) {
        // A part that is not UTF-8 XML is not something this reader needs.
      }
    }
    if (!parts.keys.any((p) => p.endsWith('xl/workbook.xml'))) {
      throw const XlsxFormatException(
          'no xl/workbook.xml in the file: this is not an .xlsx workbook');
    }
    final workbook = parts.entries
        .firstWhere((e) => e.key.endsWith('xl/workbook.xml'))
        .value;
    final rels = parts.entries
        .firstWhere((e) => e.key.endsWith('xl/_rels/workbook.xml.rels'),
            orElse: () => const MapEntry('', ''))
        .value;
    final shared = parts.entries
        .firstWhere((e) => e.key.endsWith('xl/sharedStrings.xml'),
            orElse: () => const MapEntry('', ''))
        .value;
    final styles = parts.entries
        .firstWhere((e) => e.key.endsWith('xl/styles.xml'),
            orElse: () => const MapEntry('', ''))
        .value;

    return XlsxArchive(
      parts: parts,
      sharedStrings: _sharedStrings(shared),
      fillByStyle: _fillsByStyle(styles),
      sheets: _sheets(workbook, rels),
      dateStyles: _dateStyles(styles),
      date1904: RegExp(r'<workbookPr\b[^>]*\bdate1904="(?:1|true)"')
          .hasMatch(workbook),
      images: images,
    );
  }

  /// The XML of a sheet, or null when the relationship named a part that is not
  /// in the zip.
  String? sheetXml(SheetPart sheet) => parts[sheet.path];

  /// Embedded PNG/JPEG pictures which are anchored above the duty grid. Never
  /// fetch an external relationship or pick one of several pictures silently.
  List<String> headerImages(SheetPart sheet, int beforeRow) {
    final drawingId = _attr(
        RegExp(r'<(?:\w+:)?drawing\b[^>]*>')
                .firstMatch(sheetXml(sheet) ?? '')
                ?.group(0) ??
            '',
        'r:id');
    final drawing = _related(sheet.path, drawingId, 'drawing');
    if (drawing == null) return const [];
    final result = <String>{};
    final anchor = RegExp(
        r'<(?:\w+:)?(?:oneCellAnchor|twoCellAnchor)\b[^>]*>(.*?)</(?:\w+:)?(?:oneCellAnchor|twoCellAnchor)>',
        dotAll: true);
    for (final match in anchor.allMatches(parts[drawing] ?? '')) {
      final text = match.group(1)!;
      final row = int.tryParse(RegExp(r'<(?:\w+:)?row>(\d+)</(?:\w+:)?row>')
              .firstMatch(text)
              ?.group(1) ??
          '');
      if (row == null || row >= beforeRow) continue;
      final image = _related(drawing, _attr(text, 'r:embed'), 'image');
      final bytes = images[image];
      if (image == null || bytes == null || bytes.length < 8) continue;
      final isPng = bytes[0] == 0x89 &&
          bytes[1] == 0x50 &&
          bytes[2] == 0x4E &&
          bytes[3] == 0x47;
      final isJpeg = bytes[0] == 0xff && bytes[1] == 0xd8 && bytes[2] == 0xff;
      if (!isPng && !isJpeg) continue;
      result.add(
          'data:image/${isPng ? 'png' : 'jpeg'};base64,${base64Encode(bytes)}');
    }
    return result.toList();
  }

  String? _related(String part, String? id, String type) {
    if (id == null) return null;
    final at = part.lastIndexOf('/');
    final rels = parts[
            '${part.substring(0, at)}/_rels/${part.substring(at + 1)}.rels'] ??
        '';
    for (final match in RegExp(r'<Relationship\b[^>]*>').allMatches(rels)) {
      final tag = match.group(0)!;
      if (_attr(tag, 'Id') != id ||
          _attr(tag, 'TargetMode') == 'External' ||
          !(_attr(tag, 'Type')?.endsWith('/$type') ?? false)) continue;
      final target = Uri.tryParse(_attr(tag, 'Target') ?? '');
      if (target == null || target.hasScheme || target.hasAuthority)
        return null;
      final path = Uri(path: '/$part').resolveUri(target).path;
      return path.startsWith('/xl/') ? path.substring(1) : null;
    }
    return null;
  }

  static Set<int> _dateStyles(String styles) {
    const builtIn = {
      14,
      15,
      16,
      17,
      22,
      27,
      28,
      29,
      30,
      31,
      34,
      35,
      36,
      50,
      51,
      52,
      53,
      54,
      55,
      56,
      57,
      58
    };
    final dateFormats = {...builtIn};
    for (final m in RegExp(r'<numFmt\b[^>]*>').allMatches(styles)) {
      final tag = m.group(0)!;
      final id = int.tryParse(_attr(tag, 'numFmtId') ?? '');
      final format = _unescape(_attr(tag, 'formatCode') ?? '')
          .replaceAll(RegExp(r'"[^"]*"|\[[^\]]*\]|\\.'), '')
          .toLowerCase();
      // Require a day or year field. Time-only styles and unformatted numbers
      // must never be turned into dates by the file reader.
      if (id != null && RegExp(r'[dy]').hasMatch(format)) dateFormats.add(id);
    }
    final body = RegExp(r'<cellXfs\b[^>]*>(.*?)</cellXfs>', dotAll: true)
            .firstMatch(styles)
            ?.group(1) ??
        '';
    return {
      for (final (index, xf) in RegExp(r'<xf\b[^>]*>').allMatches(body).indexed)
        if (dateFormats
            .contains(int.tryParse(_attr(xf.group(0)!, 'numFmtId') ?? '')))
          index,
    };
  }

  static List<SheetPart> _sheets(String workbook, String rels) {
    final targets = <String, String>{};
    for (final m in RegExp(r'<Relationship[^>]*>').allMatches(rels)) {
      final tag = m.group(0)!;
      final id = _attr(tag, 'Id');
      final target = _attr(tag, 'Target');
      if (id != null && target != null) targets[id] = target;
    }
    final out = <SheetPart>[];
    for (final m in RegExp(r'<sheet[^>]*>').allMatches(workbook)) {
      final tag = m.group(0)!;
      final name = _attr(tag, 'name') ?? 'sheet ${out.length + 1}';
      final rid = _attr(tag, 'r:id');
      final target = rid == null ? null : targets[rid];
      if (target == null) continue;
      // Targets are relative to xl/, and may be written with a leading slash.
      var path = target.startsWith('/')
          ? target.substring(1)
          : 'xl/${target.replaceFirst(RegExp(r'^\./'), '')}';
      out.add(SheetPart(_unescape(name), path));
    }
    return out;
  }

  static List<String> _sharedStrings(String xml) {
    if (xml.isEmpty) return const [];
    final out = <String>[];
    for (final m in RegExp(r'<si>(.*?)</si>', dotAll: true).allMatches(xml)) {
      out.add(_textOf(m.group(1)!));
    }
    return out;
  }

  /// Every `<t>` inside a fragment, joined: a rich string is stored as runs and
  /// a reader that takes only the first run loses half a name.
  static String _textOf(String fragment) {
    final buf = StringBuffer();
    for (final m
        in RegExp(r'<t[^>]*>(.*?)</t>', dotAll: true).allMatches(fragment)) {
      buf.write(_unescape(m.group(1)!));
    }
    return buf.toString();
  }

  static List<String?> _fillsByStyle(String styles) {
    if (styles.isEmpty) return const [];
    final fills = <String?>[];
    for (final m
        in RegExp(r'<fill>(.*?)</fill>', dotAll: true).allMatches(styles)) {
      final body = m.group(1)!;
      final colour =
          RegExp(r'<fgColor[^>]*rgb="([0-9A-Fa-f]{6,8})"').firstMatch(body);
      final indexed = RegExp(r'<fgColor[^>]*indexed="(\d+)"').firstMatch(body);
      final pattern = body.contains('patternType="none"') ||
              body.contains('patternType="solid"') == false
          ? body.contains('patternType="solid"')
          : true;
      if (colour != null) {
        var rgb = colour.group(1)!.toUpperCase();
        if (rgb.length == 8) rgb = rgb.substring(2);
        fills.add(pattern ? rgb : null);
      } else if (indexed != null) {
        fills.add(pattern ? 'INDEXED:${indexed.group(1)}' : null);
      } else {
        fills.add(null);
      }
    }
    // cellXfs -> xf -> fillId
    final out = <String?>[];
    final xfs = RegExp(r'<cellXfs[^>]*>(.*?)</cellXfs>', dotAll: true)
        .firstMatch(styles)
        ?.group(1);
    if (xfs == null) return out;
    for (final m in RegExp(r'<xf[^>]*>').allMatches(xfs)) {
      final fillId = int.tryParse(_attr(m.group(0)!, 'fillId') ?? '0') ?? 0;
      out.add(fillId >= 0 && fillId < fills.length ? fills[fillId] : null);
    }
    return out;
  }

  static String? _attr(String tag, String name) {
    final m = RegExp('$name="([^"]*)"').firstMatch(tag);
    return m?.group(1);
  }

  static String _unescape(String s) => s
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&');
}

/// The workbook could not be read, with a reason a person can act on.
class XlsxFormatException implements Exception {
  final String message;
  const XlsxFormatException(this.message);
  @override
  String toString() => message;
}
