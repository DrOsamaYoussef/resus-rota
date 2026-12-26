import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/import/roster_import.dart';
import 'package:resus_rota/src/import/sheet_grid.dart';
import 'package:resus_rota/src/import/xlsx_archive.dart';
import 'package:resus_rota/src/model/model.dart';

/// A workbook the repository owns: the department's own layout, twelve months,
/// invented names. It is here so the reader is tested on every machine and on
/// CI; the department's real workbooks stay his, and the test that reads them
/// skips with a printed reason wherever they are not.
///
/// The numbers below are the fixture's, not the department's: nine doctors, one
/// row each, a code or a blank in every day column. `gen_synthetic.py` beside
/// the file builds it, and the counts here are what that script writes.
const _file = 'test/fixtures/excel_import/synthetic-department-2026.xlsx';

const _months = {
  'JANUARY': 1, 'FEBRUARY': 2, 'MARCH': 3, 'APRIL': 4, 'MAY': 5, 'JUNE': 6,
  'JULY': 7, 'AUGUST': 8, 'SEPTEMBER': 9, 'OCTOBER': 10, 'NOVEMBER': 11,
  'DECEMBER': 12,
};

/// What the fixture holds, month by month: the days the sheet spans and the
/// codes it writes.
const _expected = {
  'JANUARY': (31, 223), 'FEBRUARY': (28, 202), 'MARCH': (31, 223),
  'APRIL': (30, 216), 'MAY': (31, 223), 'JUNE': (30, 216),
  'JULY': (31, 223), 'AUGUST': (31, 223), 'SEPTEMBER': (30, 216),
  'OCTOBER': (31, 223), 'NOVEMBER': (30, 216), 'DECEMBER': (31, 223),
};

DepartmentConfig _dept() => DepartmentConfig(
      id: 'ed',
      name: 'ED',
      hospital: 'A Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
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
      ],
      rules: const DeptRules(),
      doctors: const [],
    );

RosterImport _read(XlsxArchive book, SheetPart part, int month) {
  final grid = SheetGrid.parse(book.sheetXml(part)!,
      sharedStrings: book.sharedStrings, fillByStyle: book.fillByStyle);
  return RosterReader.read(
      grid: grid, config: _dept(), year: 2026, month: month);
}

void main() {
  final book = XlsxArchive.open(File(_file).readAsBytesSync());

  test('the fixture is twelve months, and every month reads without a problem',
      () {
    expect(book.sheets.length, 12);
    for (final part in book.sheets) {
      final month = _months[part.name.trim().toUpperCase()];
      expect(month, isNotNull, reason: 'the tab "${part.name}" is not a month');
      final read = _read(book, part, month!);
      expect(read.problems.map((p) => p.key), isEmpty,
          reason: '"${part.name}" was refused');
    }
  });

  test('every month holds nine doctors and one column per day', () {
    for (final part in book.sheets) {
      final month = _months[part.name.trim().toUpperCase()]!;
      final (days, _) = _expected[part.name.trim().toUpperCase()]!;
      final read = _read(book, part, month);
      expect(read.rows.length, 9, reason: '"${part.name}" doctors');
      expect(read.dayColumns.length, days, reason: '"${part.name}" columns');
      expect(read.daysInMonth, days, reason: '"${part.name}" days');
    }
  });

  test('the shifts the sheet writes are the shifts the reader counts', () {
    for (final part in book.sheets) {
      final name = part.name.trim().toUpperCase();
      final month = _months[name]!;
      final (_, placed) = _expected[name]!;
      final read = _read(book, part, month);
      expect(read.placed, placed, reason: '"$name" placed');
    }
  });

  test('a code in a cell comes back on its own day, and a blank stays blank',
      () {
    final january = book.sheets
        .firstWhere((p) => p.name.trim().toUpperCase() == 'JANUARY');
    final read = _read(book, january, 1);
    final alpha = read.rows.firstWhere((r) => r.rawName.contains('Alpha'));
    final bravo = read.rows.firstWhere((r) => r.rawName.contains('Bravo'));
    // The fixture's own pattern: doctor d, day n carries CODES[(n + 3d) % 5]
    // while that is below four, and nothing on the fifth.
    expect(alpha.shiftsByDay[1], 'A*');
    expect(alpha.shiftsByDay[2], 'B');
    expect(alpha.shiftsByDay[3], 'B*');
    expect(alpha.shiftsByDay.containsKey(4), isFalse);
    expect(alpha.shiftsByDay[5], 'A');
    expect(bravo.shiftsByDay.containsKey(1), isFalse);
    expect(bravo.shiftsByDay[2], 'A');
  });
}
