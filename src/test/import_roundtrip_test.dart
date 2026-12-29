import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/export/exporter.dart';
import 'package:resus_rota/src/export/xlsx_writer.dart';
import 'package:resus_rota/src/import/sheet_grid.dart';
import 'package:resus_rota/src/import/xlsx_archive.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig exampleDepartment() => DepartmentConfig.fromJson(jsonDecode(
        File('assets/fixtures/example_department.json').readAsStringSync())
    as Map<String, dynamic>);

void main() {
  // One generation for the file, not one per test. The engine takes ~53 s to
  // build this department's month (measured 29 December 2026: `dart run
  // tool/seed.dart`, same fixture, 53 s), and both tests below generated the
  // same month with the same seed before reading anything. Neither test is
  // about the generation - one reads the workbook back, the other reads three
  // cell fills - so sharing it changes how long the file takes and nothing
  // about what it proves.
  late final DepartmentConfig config;
  late final MonthSchedule month;
  setUpAll(() {
    config = exampleDepartment();
    month = RosterEngine(config, seed: 7).generate(2026, 12);
  });

  test('a month we write is a month we can read back', () {
    final bytes = XlsxWriter.month(config, month);

    final book = XlsxArchive.open(bytes);
    expect(book.sheets.length, 1);
    expect(book.sheets.single.name, 'DECEMBER 2026');
    expect(book.sheets.single.path, 'xl/worksheets/DECEMBER-2026.xml');

    final grid = SheetGrid.parse(
      book.sheetXml(book.sheets.single)!,
      sharedStrings: book.sharedStrings,
      fillByStyle: book.fillByStyle,
    );

    final texts = grid.filled.map((c) => c.text).toList();
    expect(texts, contains(config.hospital));
    expect(texts, contains(config.name));
    expect(texts, contains('DUTY ROTA FOR DECEMBER 2026'));

    for (final doctor in config.doctors) {
      expect(texts, contains(doctor.name), reason: doctor.name);
    }
    final written = <String>[];
    for (var row = 0; row < grid.rowCount; row++) {
      for (var col = 0; col < grid.colCount; col++) {
        final cell = grid.at(row, col);
        if (cell == null) continue;
        if (config.shiftCodes.any((c) => c.code == cell.text)) {
          written.add('${cell.text}@${SheetGrid.columnLetter(col)}$row');
        }
      }
    }
    // What a round trip can prove, and what it cannot. `written` counts the
    // cells whose text is a shift code, and the writer emits one cell per
    // doctor-day, so `written` is the number of posts the month GAVE a doctor.
    // The earlier form compared it against every post the month HOLDS, so it
    // went red whenever the engine left a post open - a fact about cover, with
    // nothing to do with the workbook - and it flapped with every placement
    // change while being unfixable from this file. The cover assertion now
    // lives in test/cover_fill_test.dart, named for what it measures. Nothing
    // was deleted: the assertion moved.
    var filled = 0;
    var open = 0;
    for (final slots in month.days.values) {
      for (final slot in slots) {
        if (slot.doctorId == null) {
          open++;
        } else {
          filled++;
        }
      }
    }
    expect(written.length, filled,
        reason: 'one coded cell for every post the month gave a doctor '
            '($filled), and no code letter where it holds none. Coded cells: '
            '${written.length}, open posts: $open. A shortfall means a code '
            'letter was written outside a duty cell, or one doctor holds two '
            'posts on one day and the sheet shows only one of them.');
  });

  // EXPORT BEHAVIOUR RECORD - not a rule test. What it holds is that the sheet
  // the app writes carries a fill for every shift code, and that the workbook's
  // style table parses at all: the defect it was written for was a code cell
  // reading its fill as null, which can only mean the style lookup had nothing
  // to index. Its failure means the export changed, not that a roster rule
  // broke.
  //
  // The month it reads is the one setUpAll built, so what is left here is
  // writing the workbook and parsing it: seconds, not minutes. The timeout is
  // 60 s against a measured cost of a few seconds, which leaves room for a
  // slow machine without hiding a real stall behind three minutes.
  test('a code cell carries its own fill', timeout: const Timeout(Duration(seconds: 60)), () {
    final book = XlsxArchive.open(XlsxWriter.month(config, month));
    // Diagnostic, 23 December 2026. A run on an older tree reported the code
    // cell's fill as null rather than the neighbour's colour, and a null can
    // only mean the style lookup had nothing to index: either `xl/styles.xml`
    // was not in the archive or `<cellXfs>` did not parse. This says which,
    // instead of leaving the next reader to guess.
    expect(book.fillByStyle.length, greaterThan(0),
        reason: 'the workbook declares at least one cell style with a fill, so '
            'a null fill below is a lookup fault and not an empty style table');
    final grid = SheetGrid.parse(
      book.sheetXml(book.sheets.single)!,
      sharedStrings: book.sharedStrings,
      fillByStyle: book.fillByStyle,
    );
    var checked = 0;
    for (var row = 0; row < grid.rowCount && checked < 3; row++) {
      for (var col = 0; col < grid.colCount && checked < 3; col++) {
        final cell = grid.at(row, col);
        if (cell == null) continue;
        final at = config.shiftCodes.indexWhere((c) => c.code == cell.text);
        if (at < 0) continue;
        expect(cell.fill, Exporter.codeFills[at].substring(1),
            reason: 'code ${cell.text} keeps its fill in the workbook');
        checked++;
      }
    }
    expect(checked, greaterThan(0), reason: 'the sheet has coded cells');
  });
}
