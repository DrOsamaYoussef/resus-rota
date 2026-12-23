/// Writes a month as a workbook a department can open, and that this app can
/// read back.
///
/// Two things decide the shape. The sheet is named after the month a person
/// reads (`JANUARY 2027`), and the part that holds it is named the same way
/// (`xl/worksheets/JANUARY-2027.xml`) with the relationship pointing at it, so
/// a reader that follows relationships and a reader that looks for a name both
/// find it. The cells carry the department's own codes, and each code's fill is
/// the same fill the printed sheet uses, so the workbook and the paper agree.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../model/model.dart';
import 'exporter.dart';

/// The workbook as bytes, ready to write to a file.
class XlsxWriter {
  /// One workbook holding one month.
  static Uint8List month(
    DepartmentConfig config,
    MonthSchedule schedule, {
    Map<String, String> labels = const {},
  }) {
    final dates = schedule.orderedDates;
    final sheetName = _sheetName(schedule);
    final partName = 'xl/worksheets/${sheetName.replaceAll(' ', '-')}.xml';
    final counts = schedule.countByDoctor();

    final rows = <String>[];
    var rowNumber = 1;

    String row(List<_Cell> cells, {int height = 15}) {
      final buf = StringBuffer('<row r="$rowNumber" ht="$height" customHeight="1">');
      for (final cell in cells) {
        buf.write(cell.xml(rowNumber));
      }
      buf.write('</row>');
      rowNumber++;
      return buf.toString();
    }

    if (config.hospital.trim().isNotEmpty) {
      rows.add(row([_Cell.text(0, config.hospital, style: _styleTitle)]));
    }
    rows.add(row([_Cell.text(0, config.name, style: _styleBold)]));
    rows.add(row([
      _Cell.text(
          0,
          '${labels['rota'] ?? 'DUTY ROTA FOR'} '
          '${_monthName(schedule.month).toUpperCase()} ${schedule.year}',
          style: _styleBold)
    ]));
    rows.add(row([]));

    rows.add(row([
      _Cell.text(0, labels['no'] ?? 'No.', style: _styleBold),
      _Cell.text(1, labels['days'] ?? 'Days', style: _styleBold),
      for (var i = 0; i < dates.length; i++)
        _Cell.text(2 + i, _weekdayShort(parseDateKey(dates[i]).weekday),
            style: config.weekendDays.contains(parseDateKey(dates[i]).weekday)
                ? _styleWeekend
                : _styleBold),
      _Cell.text(2 + dates.length, labels['shifts'] ?? 'Shifts',
          style: _styleBold),
    ]));
    rows.add(row([
      const _Cell.blank(0),
      const _Cell.blank(1),
      for (var i = 0; i < dates.length; i++)
        _Cell.text(2 + i, '${parseDateKey(dates[i]).day}',
            style: config.weekendDays.contains(parseDateKey(dates[i]).weekday)
                ? _styleWeekend
                : _stylePlain),
      const _Cell.blank(0),
    ]));

    for (var d = 0; d < config.doctors.length; d++) {
      final doctor = config.doctors[d];
      final cells = <_Cell>[
        _Cell.text(0, '${d + 1}'),
        _Cell.text(1, doctor.name, style: _styleBold),
      ];
      for (var i = 0; i < dates.length; i++) {
        final code = _codeOn(schedule, dates[i], doctor.id);
        final at = config.shiftCodes.indexWhere((c) => c.code == code);
        cells.add(_Cell.text(2 + i, code,
            style: code.isEmpty ? _stylePlain : _styleForCode(at)));
      }
      cells.add(_Cell.text(2 + dates.length, '${counts[doctor.id] ?? 0}',
          style: _styleBold));
      rows.add(row(cells));
    }

    final worksheet = '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<sheetData>
${rows.join('\n')}
</sheetData>
</worksheet>''';

    final archive = Archive();
    void add(String path, String content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(path, bytes.length, bytes));
    }

    add('[Content_Types].xml', _contentTypes(partName));
    add('_rels/.rels', _rootRels);
    add('xl/workbook.xml', _workbook(sheetName));
    add('xl/_rels/workbook.xml.rels', _workbookRels(partName));
    add('xl/styles.xml', _styles);
    add(partName, worksheet);

    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  static String _sheetName(MonthSchedule schedule) =>
      '${_monthName(schedule.month).toUpperCase()} ${schedule.year}';

  static String _codeOn(MonthSchedule schedule, String key, String doctorId) {
    final mine = schedule.days[key]!
        .where((s) => s.doctorId == doctorId)
        .map((s) => s.code)
        .toList();
    if (mine.isEmpty) return '';
    return mine.join(' ');
  }

  static String _esc(String v) => v
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  static const _months = [
    'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August',
    'September', 'October', 'November', 'December'
  ];
  static String _monthName(int m) => _months[m - 1];
  static const _daysShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  static String _weekdayShort(int w) => _daysShort[w - 1];

  static const int _stylePlain = 0;
  static const int _styleTitle = 1;
  static const int _styleBold = 2;
  static const int _styleWeekend = 3;
  static const int _styleCodeFirst = 4;

  static int _styleForCode(int index) {
    if (index < 0 || index >= Exporter.codeFills.length) return _stylePlain;
    return _styleCodeFirst + index;
  }

  static String get _styles {
    final fills = StringBuffer()
      ..writeln('<fill><patternFill patternType="none"/></fill>')
      ..writeln('<fill><patternFill patternType="gray125"/></fill>')
      ..writeln('<fill><patternFill patternType="solid">'
          '<fgColor rgb="FFEDEDED"/><bgColor indexed="64"/></patternFill></fill>');
    for (final hex in Exporter.codeFills) {
      // The fills are declared as CSS colours (#RRGGBB); a workbook wants the
      // six hex digits with an opaque alpha in front.
      final rgb = hex.replaceFirst('#', '').toUpperCase();
      fills.writeln('<fill><patternFill patternType="solid">'
          '<fgColor rgb="FF$rgb"/><bgColor indexed="64"/></patternFill></fill>');
    }
    final xfs = StringBuffer()
      ..writeln('<xf numFmtId="0" fontId="0" fillId="0" borderId="0"/>')
      ..writeln('<xf numFmtId="0" fontId="1" fillId="0" borderId="0" applyFont="1"/>')
      ..writeln('<xf numFmtId="0" fontId="2" fillId="0" borderId="0" applyFont="1"/>')
      ..writeln('<xf numFmtId="0" fontId="0" fillId="2" borderId="0" applyFill="1"/>');
    for (var i = 0; i < Exporter.codeFills.length; i++) {
      xfs.writeln('<xf numFmtId="0" fontId="0" fillId="${3 + i}" '
          'borderId="0" applyFill="1"/>');
    }
    return '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<fonts count="3">
<font><sz val="10"/><name val="Times New Roman"/></font>
<font><b/><sz val="14"/><name val="Times New Roman"/></font>
<font><b/><sz val="10"/><name val="Times New Roman"/></font>
</fonts>
<fills count="${3 + Exporter.codeFills.length}">
$fills</fills>
<borders count="1"><border/></borders>
<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
<cellXfs count="${4 + Exporter.codeFills.length}">
$xfs</cellXfs>
</styleSheet>''';
  }

  static String _workbook(String sheetName) => '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"
          xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
<sheets>
<sheet name="${_esc(sheetName)}" sheetId="1" r:id="rId1"/>
</sheets>
</workbook>''';

  static String _workbookRels(String partName) => '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="${partName.replaceFirst('xl/', '')}"/>
<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>''';

  static String _contentTypes(String partName) => '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
<Override PartName="/$partName" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
</Types>''';

  static const String _rootRels = '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>''';
}

/// One cell, written with its style and its column.
class _Cell {
  final int col;
  final String text;
  final int style;
  final bool blankCell;

  const _Cell.text(this.col, this.text, {this.style = 0}) : blankCell = false;
  const _Cell.blank(this.col)
      : text = '',
        style = 0,
        blankCell = true;

  String xml(int row) {
    final ref = '${_letters(col)}$row';
    if (blankCell) return '<c r="$ref"/>';
    if (text.isEmpty) return '<c r="$ref" s="$style"/>';
    return '<c r="$ref" s="$style" t="inlineStr"><is>'
        '<t xml:space="preserve">${XlsxWriter._esc(text)}</t></is></c>';
  }

  static String _letters(int col) {
    var n = col;
    final buf = StringBuffer();
    while (true) {
      buf.write(String.fromCharCode(65 + (n % 26)));
      n = n ~/ 26 - 1;
      if (n < 0) break;
    }
    return String.fromCharCodes(buf.toString().codeUnits.reversed);
  }
}
