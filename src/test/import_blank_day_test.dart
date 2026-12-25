// A blank cell inside a doctor's row is not "nothing happened".
//
// The reader skipped it in silence: `if (text.isEmpty) continue`. A merged cell
// arrives exactly like that - one code on the first day and blanks after it -
// so a merged week built a month that was quietly short, and nothing on screen
// said a day had never been described. These tests assert that the row keeps
// the days and that the import stops on them.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/import/code_mapper.dart';
import 'package:resus_rota/src/import/roster_import.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-test',
      name: 'Test Department',
      hospital: 'Test Hospital',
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
        ShiftCode(code: 'A', label: 'Morning', startMin: 420, endMin: 900),
      ],
      doctors: [Doctor(id: 'd1', name: 'Dr One', targetShifts: 8)],
    );

RosterImport _month(List<ImportRow> rows) => RosterImport(
      config: _department(),
      year: 2027,
      month: 1,
      daysInMonth: 31,
      dayColumns: const [],
      rows: rows,
      coverDiffs: const [],
      headerLines: const [],
      legend: const {},
      codes: CodeMap.empty(),
      problems: const [],
    );

void main() {
  test('a row with two blank days is not ready', () {
    final read = _month(const [
      ImportRow(
        row: 1,
        rawName: 'Dr One',
        doctorId: 'd1',
        shiftsByDay: {1: 'A'},
        blankDays: [2, 3],
      ),
    ]);
    expect(read.ready, isFalse);
    expect(read.withBlanks.length, 1);
    expect(read.withBlanks.first.blankDays, [2, 3]);
  });

  test('a row with no blank day is ready', () {
    final read = _month(const [
      ImportRow(
        row: 1,
        rawName: 'Dr One',
        doctorId: 'd1',
        shiftsByDay: {1: 'A', 2: 'A'},
      ),
    ]);
    expect(read.ready, isTrue);
    expect(read.withBlanks, isEmpty);
  });
}
