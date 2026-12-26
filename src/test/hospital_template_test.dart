// The hospital's own workbook, filled from a stored month.
//
// The plan's approved feature 5 (section 3, item 14) asks for one department's
// workbook template filled from a stored month, with every placeholder named in
// the file. These tests hold the three things that make that safe:
//   * the cells that carry a placeholder are the only ones written, and the
//     rest of the workbook - styles, other cells, other parts - comes out as it
//     went in;
//   * a key the app does not fill is refused, not left in a document that gets
//     signed;
//   * a draft month does not fill at all, because rule 13 says a draft does not
//     print and does not export.

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/export/exporter.dart';
import 'package:resus_rota/src/export/hospital_template.dart';
import 'package:resus_rota/src/import/xlsx_archive.dart';
import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/ui/month.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-ed',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
      directorName: 'Dr Director',
      weekendDays: [5, 6],
      coverage: {
        1: ['A'],
        2: ['A'],
        3: ['A'],
        4: ['A'],
        5: ['A'],
        6: ['A'],
        7: ['A'],
      },
      shiftCodes: [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'S', startMin: 0, endMin: 0, noHours: true),
      ],
      doctors: [
        Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 14),
        Doctor(id: 'doc-beta', name: 'Dr Beta', targetShifts: 14),
      ],
    );

MonthSchedule _month({MonthState state = MonthState.approved}) {
  final days = <String, List<Slot>>{};
  for (var d = 1; d <= 31; d++) {
    final date = '2026-12-${d.toString().padLeft(2, '0')}';
    days[date] = [
      Slot(code: 'A', doctorId: d.isEven ? 'doc-alpha' : 'doc-beta'),
      Slot(code: 'S', doctorId: d == 1 ? 'doc-beta' : null),
    ];
  }
  return MonthSchedule(
    year: 2026,
    month: 12,
    days: days,
    state: state,
    report: const GenerationReport(required: 31, filled: 31),
    terms: const MonthTerms(numbers: {'doc-alpha': 14, 'doc-beta': 14}),
    solverVersion: 'test',
  );
}

ExportLabels _labels() =>
    exportLabelsFor(const L10n(Locale('en'), {}), _department());

/// A workbook built the way a department's own file is: a few cells carrying
/// placeholders, one cell carrying ordinary text, and a style on every cell.
Uint8List _workbook(List<(String, String)> cells) {
  final byRow = <int, List<(int, String, String)>>{};
  for (final (ref, text) in cells) {
    final m = RegExp(r'^([A-Z]+)(\d+)$').firstMatch(ref)!;
    final column = columnOf(m.group(1)!);
    final row = int.parse(m.group(2)!);
    byRow.putIfAbsent(row, () => []).add((column, ref, text));
  }
  final buffer = StringBuffer('<sheetData>');
  for (final row in byRow.keys.toList()..sort()) {
    buffer.write('<row r="$row">');
    for (final (_, ref, text) in byRow[row]!..sort((a, b) => a.$1 - b.$1)) {
      buffer.write('<c r="$ref" s="1" t="inlineStr"><is>'
          '<t xml:space="preserve">${text.replaceAll('&', '&amp;').replaceAll('<', '&lt;')}</t>'
          '</is></c>');
    }
    buffer.write('</row>');
  }
  buffer.write('</sheetData>');

  final archive = Archive();
  void add(String path, String content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(path, bytes.length, bytes));
  }

  add('[Content_Types].xml', '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
</Types>''');
  add('_rels/.rels', '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
</Relationships>''');
  add('xl/workbook.xml', '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"
          xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
<sheets><sheet name="ROTA" sheetId="1" r:id="rId1"/></sheets>
</workbook>''');
  add('xl/_rels/workbook.xml.rels', '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>''');
  add('xl/styles.xml', '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<fonts count="1"><font><sz val="11"/><name val="Calibri"/></font></fonts>
<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>
<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>
<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
<cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/></cellXfs>
</styleSheet>''');
  add('xl/worksheets/sheet1.xml', '''
<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<sheetPr><pageSetUpPr fitToPage="1"/></sheetPr>
<cols><col min="1" max="1" width="24" customWidth="1"/></cols>
$buffer
<pageSetup orientation="landscape" paperSize="9"/>
</worksheet>''');

  return Uint8List.fromList(ZipEncoder().encode(archive));
}

/// The text of one cell, read back through the app's own workbook reader.
String _textAt(Uint8List bytes, String ref) {
  final book = XlsxArchive.open(bytes);
  final sheet = book.sheets.first;
  for (final cell in foundCells(book.parts[sheet.path]!, book.sharedStrings)) {
    if (cell.ref == ref) return cell.text;
  }
  return '';
}

void main() {
  test('a workbook is read as the placeholders it carries, in order', () {
    final template = HospitalTemplate.read('rota.xlsx', _workbook([
      ('A1', '{{hospital}}'),
      ('A2', '{{department}}'),
      ('A3', '{{month}}'),
      ('B5', '{{grid}}'),
      ('A40', '{{signatures}}'),
      ('D1', 'Prepared by the department'),
    ]));
    expect(template.problems, isEmpty);
    expect(template.canFill, isTrue);
    expect(template.keys,
        ['hospital', 'department', 'month', 'grid', 'signatures']);
    expect(template.placeholders.first.cell, 'A1');
  });

  test('an approved month fills its cells and leaves the rest of the file alone',
      () {
    final bytes = _workbook([
      ('A1', '{{hospital}}'),
      ('A2', '{{month}}'),
      ('A3', '{{doctors}}'),
      ('A5', '{{legend}}'),
      ('A12', '{{grid}}'),
      ('A60', '{{cover}}'),
      ('A70', '{{leave}}'),
      ('A80', '{{totals}}'),
      ('A90', '{{signatures}}'),
      ('D1', 'Prepared by the department'),
    ]);
    final before = XlsxArchive.open(bytes);
    final template = HospitalTemplate.read('rota.xlsx', bytes);
    final filled = template.fill(_department(), _month(), labels: _labels());
    final after = XlsxArchive.open(filled);

    // The scalars are the month's own values.
    expect(_textAt(filled, 'A1'), 'Example Hospital');
    expect(_textAt(filled, 'A2'), 'December 2026');
    expect(_textAt(filled, 'A3'), '2');

    // The legend lists every code, and a code with no hours says so.
    expect(_textAt(filled, 'A5'), 'A');
    expect(_textAt(filled, 'B5'), '07:00-15:00');
    expect(_textAt(filled, 'A6'), 'S');
    expect(_textAt(filled, 'B6'), 'no hours');

    // The grid writes the header row and then a row per doctor, with his count
    // at the end of it: 31 days, one code each.
    expect(_textAt(filled, 'A12'), 'Doctor');
    expect(_textAt(filled, 'B12'), '1');
    expect(_textAt(filled, 'AF12'), '31');
    expect(_textAt(filled, 'AG12'), 'Shifts');
    expect(_textAt(filled, 'A13'), 'Dr Alpha');
    expect(_textAt(filled, 'B13'), '');
    expect(_textAt(filled, 'AG13'), '15');
    expect(_textAt(filled, 'A14'), 'Dr Beta');
    // Two shifts on one day are shown together, as the printed sheet shows
    // them, so they cannot pass as one.
    expect(_textAt(filled, 'B14'), 'A S');
    expect(_textAt(filled, 'AG14'), '17');

    // The cover counts doctors, and a code with no hours is not a doctor on
    // duty: day one carries one doctor, not two.
    expect(_textAt(filled, 'A60'), '1');

    // The signature block carries the two lines and the two names.
    expect(_textAt(filled, 'A90'), 'Chief, A & E Dept');
    expect(_textAt(filled, 'B90'), 'Dr Head');

    // Everything the fill did not write is exactly as it was: the ordinary
    // cell, the styles part, the column widths and the print setup.
    expect(_textAt(filled, 'D1'), 'Prepared by the department');
    expect(after.parts['xl/styles.xml'], before.parts['xl/styles.xml']);
    final sheetAfter = after.parts['xl/worksheets/sheet1.xml']!;
    expect(sheetAfter.contains('width="24"'), isTrue);
    expect(sheetAfter.contains('orientation="landscape"'), isTrue);
    expect(sheetAfter.contains('<pageSetUpPr fitToPage="1"/>'), isTrue);
  });

  test('a draft month is refused: rule 13 holds inside the engine too', () {
    final template = HospitalTemplate.read(
        'rota.xlsx', _workbook([('A1', '{{hospital}}')]));
    expect(
      () => template.fill(_department(), _month(state: MonthState.draft)),
      throwsA(isA<TemplateFillError>().having(
          (e) => e.problem.kind, 'kind', TemplateProblemKind.notApproved)),
    );
  });

  test('an unknown placeholder is refused, not left in a signed document', () {
    final template = HospitalTemplate.read('rota.xlsx', _workbook([
      ('A1', '{{hospital}}'),
      ('A2', '{{logo_here}}'),
    ]));
    expect(template.canFill, isFalse);
    expect(template.problems.single.kind, TemplateProblemKind.unknownKey);
    expect(template.problems.single.key, 'logo_here');
    expect(
      () => template.fill(_department(), _month()),
      throwsA(isA<TemplateFillError>()),
    );
  });

  test('a workbook with no placeholder is refused', () {
    final template = HospitalTemplate.read(
        'rota.xlsx', _workbook([('A1', 'Duty rota')]));
    expect(template.canFill, isFalse);
    expect(template.problems.single.kind, TemplateProblemKind.noPlaceholders);
  });

  test('two cells claiming one value are refused', () {
    final template = HospitalTemplate.read('rota.xlsx', _workbook([
      ('A1', '{{month}}'),
      ('C9', '{{month}}'),
    ]));
    expect(template.canFill, isFalse);
    expect(template.problems.single.kind, TemplateProblemKind.duplicateKey);
    expect(template.problems.single.cell, 'ROTA!C9');
  });

  test('a file that is not a workbook is refused, not thrown', () {
    final template = HospitalTemplate.read(
        'rota.xlsx', Uint8List.fromList(utf8.encode('not a zip at all')));
    expect(template.canFill, isFalse);
    expect(template.problems.single.kind, TemplateProblemKind.notAWorkbook);
  });
}
