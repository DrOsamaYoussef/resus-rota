import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/import/roster_import.dart';
import 'package:resus_rota/src/import/sheet_grid.dart';
import 'package:resus_rota/src/import/xlsx_archive.dart';
import 'package:resus_rota/src/model/model.dart';

/// The department's own two workbooks, when they are on this machine.
///
/// They are not in the repository: they are his data, and a test that carried
/// his doctors' names would put them in every copy of the source. So the test
/// runs where the files are and skips where they are not, and it asserts on
/// counts by row rather than on names, which keeps the names out of the code
/// while still proving the numbers.
const _months = {
  'JANUARY': 1, 'FEBRUARY': 2, 'JANURARY': 1, 'FEB': 2, 'MARCH': 3,
  'APRIL': 4, 'MAY': 5, 'JUNE': 6, 'JULY': 7, 'AUGUST': 8, 'SEPTEMBER': 9,
  'OCTOBER': 10, 'NOVEMBER': 11, 'DECEMBER': 12,
};

DepartmentConfig _dept() => DepartmentConfig(
      id: 'ed',
      name: 'ED',
      hospital: 'A Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
      // The department's rule as the two files show it: four posts on an
      // ordinary day, five on a Sunday, where the second A and a B replace A*.
      coverage: {
        for (var w = 1; w <= 6; w++) w: ['A', 'A*', 'B*', 'C'],
        7: ['A', 'A', 'B', 'B*', 'C'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'A*', startMin: 11 * 60, endMin: 19 * 60),
        ShiftCode(code: 'B', startMin: 15 * 60, endMin: 23 * 60),
        ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, night: true),
        ShiftCode(code: 'C', startMin: 23 * 60, endMin: 7 * 60, night: true),
        ShiftCode(
            code: 'S',
            startMin: 7 * 60,
            endMin: 15 * 60,
            noHours: true,
            kind: 'supervision'),
      ],
      rules: const DeptRules(),
      doctors: const [],
    );

File? _find(String needle) {
  final dir = Directory('/downloads');
  if (!dir.existsSync()) return null;
  for (final entry in dir.listSync()) {
    final name = entry.path.split('/').last;
    if (!name.endsWith('.xlsx')) continue;
    if (!name.toUpperCase().contains(needle)) continue;
    return File(entry.path);
  }
  return null;
}

/// One sheet, read for the month its tab names.
RosterImport _read(File file, String year) {
  final book = XlsxArchive.open(file.readAsBytesSync());
  final y = int.parse(year);
  for (final part in book.sheets) {
    if (_months[part.name.trim().toUpperCase()] == null) continue;
    final month = _months[part.name.trim().toUpperCase()]!;
    final xml = book.sheetXml(part);
    if (xml == null) continue;
    final grid = SheetGrid.parse(xml,
        sharedStrings: book.sharedStrings, fillByStyle: book.fillByStyle);
    final read = RosterReader.read(
        grid: grid, config: _dept(), year: y, month: month);
    if (part.name.trim().toUpperCase() == 'JANUARY' ||
        part.name.trim().toUpperCase() == 'JANURARY') {
      return read;
    }
  }
  throw StateError('no January sheet');
}

void main() {
  final y2027 = _find('ED-ROSTER-2027');
  final y2026 = _find('ED-ROSTER-2026');

  test('January 2027 holds the 129 shifts the department expects', () {
    if (y2027 == null) {
      markTestSkipped('the 2027 workbook is not on this machine');
      return;
    }
    final read = _read(y2027, '2027');
    expect(read.problems, isEmpty);
    expect(read.rows.length, 9);
    expect(read.dayColumns.length, 31);
    final counts = [for (final r in read.rows) r.countedShifts]..sort();
    // Nine doctors, counted by row rather than by name: 18, 18, 18, 18, 17,
    // 17, 17, 6, 0.
    expect(counts, [0, 6, 17, 17, 17, 18, 18, 18, 18]);
    expect(read.placed, 129);
    expect(read.requirement, 129);
  }, skip: y2027 == null ? 'the 2027 workbook is not on this machine' : false);

  test('every sheet of 2026 reads, and the months hold what they hold', () {
    if (y2026 == null) {
      markTestSkipped('the 2026 workbook is not on this machine');
      return;
    }
    final book = XlsxArchive.open(y2026.readAsBytesSync());
    expect(book.sheets.length, 12);
    final placed = <int>[];
    for (final part in book.sheets) {
      final month = _months[part.name.trim().toUpperCase()];
      expect(month, isNotNull, reason: 'the tab name "${part.name}" is not a month');
      final xml = book.sheetXml(part);
      final grid = SheetGrid.parse(xml!,
          sharedStrings: book.sharedStrings, fillByStyle: book.fillByStyle);
      final read = RosterReader.read(
          grid: grid, config: _dept(), year: 2026, month: month!);
      expect(read.problems, isEmpty, reason: '"${part.name}" was refused');
      placed.add(read.placed);
    }
    // What his year looked like, off his own file, month by month.
    expect(placed, [125, 112, 127, 150, 134, 159, 146, 124, 117, 126, 124, 129]);
  }, skip: y2026 == null ? 'the 2026 workbook is not on this machine' : false);
}

