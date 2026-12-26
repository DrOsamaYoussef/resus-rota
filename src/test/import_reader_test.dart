import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/import/sheet_grid.dart';
import 'package:resus_rota/src/import/xlsx_archive.dart';

/// Builds a workbook in memory: two sheets, one stored under a name of ours
/// (JANUARY-2027.xml) and one under the name a real department's file uses
/// (sheet2.xml), with a shared string table, a merged header and a fill.
Uint8List buildWorkbook() {
  final archive = Archive();

  void add(String path, String content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(path, bytes.length, bytes));
  }

  add('xl/workbook.xml', '''
<?xml version="1.0"?>
<workbook xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets>
    <sheet name="JANUARY 2027" sheetId="1" r:id="rId1"/>
    <sheet name="NOVEMBER " sheetId="2" r:id="rId2"/>
  </sheets>
</workbook>''');

  add('xl/_rels/workbook.xml.rels', '''
<?xml version="1.0"?>
<Relationships>
  <Relationship Id="rId1" Type="worksheet" Target="worksheets/JANUARY-2027.xml"/>
  <Relationship Id="rId2" Type="worksheet" Target="/xl/worksheets/sheet2.xml"/>
</Relationships>''');

  add('xl/sharedStrings.xml', '''
<?xml version="1.0"?>
<sst>
  <si><t>Dr. Layla Haddad</t></si>
  <si><t>Dr. Omar Farouk</t></si>
  <si><t>A</t></si>
  <si><t>B*</t></si>
  <si><t>22</t></si>
</sst>''');

  // Two fills (index 1 is the weekend shade), and one style that uses it.
  add('xl/styles.xml', '''
<?xml version="1.0"?>
<styleSheet>
  <fills count="2">
    <fill><patternFill patternType="none"/></fill>
    <fill><patternFill patternType="solid"><fgColor rgb="FFEDEDED"/></patternFill></fill>
  </fills>
  <cellXfs count="2">
    <xf numFmtId="0" fillId="0"/>
    <xf numFmtId="0" fillId="1"/>
  </cellXfs>
</styleSheet>''');

  add('xl/worksheets/JANUARY-2027.xml', '''
<?xml version="1.0"?>
<worksheet>
  <sheetData>
    <row r="1">
      <c r="A1" t="s"><v>0</v></c>
      <c r="B1" t="s"><v>1</v></c>
      <c r="C1" t="inlineStr"><is><t>Fri</t></is></c>
      <c r="D1" s="1" t="inlineStr"><is><t>Sat</t></is></c>
    </row>
    <row r="2">
      <c r="C2" t="s"><v>2</v></c>
      <c r="D2" t="s"><v>3</v></c>
    </row>
    <row r="3">
      <c r="C3"><v>7</v></c>
      <c r="D3" t="s"><v>4</v></c>
    </row>
  </sheetData>
  <mergeCells count="1"><mergeCell ref="A1:B1"/></mergeCells>
</worksheet>''');

  add('xl/worksheets/sheet2.xml', '''
<?xml version="1.0"?>
<worksheet><sheetData><row r="1"><c r="A1" t="s"><v>2</v></c></row></sheetData></worksheet>''');

  final bytes = ZipEncoder().encode(archive);
  return Uint8List.fromList(bytes);
}

void main() {
  test('sheets are found by relationship, not by file name', () {
    final book = XlsxArchive.open(buildWorkbook());
    expect(book.sheets.length, 2);
    expect(book.sheets[0].name, 'JANUARY 2027');
    expect(book.sheets[0].path, 'xl/worksheets/JANUARY-2027.xml');
    // A target written with a leading slash still lands on the right part.
    expect(book.sheets[1].path, 'xl/worksheets/sheet2.xml');
    expect(book.sheetXml(book.sheets[1]), contains('<sheetData>'));
  });

  test('a sheet name keeps the space the file carries', () {
    final book = XlsxArchive.open(buildWorkbook());
    expect(book.sheets[1].name, 'NOVEMBER ');
  });

  test('cells read shared strings, inline strings, numbers and merges', () {
    final book = XlsxArchive.open(buildWorkbook());
    final grid = SheetGrid.parse(
      book.sheetXml(book.sheets[0])!,
      sharedStrings: book.sharedStrings,
      fillByStyle: book.fillByStyle,
    );
    expect(grid.textAt(0, 0), 'Dr. Layla Haddad');
    expect(grid.textAt(0, 1), 'Dr. Omar Farouk');
    expect(grid.textAt(0, 2), 'Fri');
    expect(grid.textAt(1, 2), 'A');
    expect(grid.textAt(1, 3), 'B*');
    expect(grid.textAt(2, 2), '7');
    expect(grid.textAt(2, 3), '22');
    // The merged anchor says how far it spreads.
    expect(grid.at(0, 0)!.mergedCols, 2);
  });

  test('a fill is read from the style, so shading can be seen', () {
    final book = XlsxArchive.open(buildWorkbook());
    final grid = SheetGrid.parse(
      book.sheetXml(book.sheets[0])!,
      sharedStrings: book.sharedStrings,
      fillByStyle: book.fillByStyle,
    );
    expect(grid.fillAt(0, 3), 'EDEDED');
    expect(grid.fillAt(0, 2), isNull);
  });

  test('column letters round trip', () {
    for (var i = 0; i < 30; i++) {
      expect(SheetGrid.columnIndex(SheetGrid.columnLetter(i)), i);
    }
  });

  test('a file that is not a workbook says so', () {
    expect(
      () => XlsxArchive.open(Uint8List.fromList(utf8.encode('not a zip'))),
      throwsA(isA<XlsxFormatException>()),
    );
  });
}
