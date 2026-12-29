// Rule 49, in its own words:
//
//   "A table of every doctor against every shift code with the count he has of
//   each, each cell a number starting from zero."
//
// Four assertions, and the fourth is the one that matters. The first three
// (a count, an empty month, a doctor who holds none of a code) are all passed
// by a table filled from the year's running total as easily as by a table
// filled from the month - `DoctorLedger.byCode` is written by `plus()` and
// merged month after month, so in December it already holds the whole year and
// a December cell read from it looks plausible. The fourth test is the only one
// that can tell them apart: a doctor who holds a code in another month shows
// only the count in the month on screen.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/ledger.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/ui/analysis_table.dart';

DepartmentConfig _department({List<Doctor>? doctors}) => DepartmentConfig(
      id: 'dept-analysis',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: const {
        1: ['A', 'B'],
        2: ['A', 'B'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, label: 'Day'),
        ShiftCode(
            code: 'B', startMin: 19 * 60, endMin: 3 * 60, label: 'Night'),
      ],
      doctors: doctors ??
          const [
            Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 28),
            Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 28),
          ],
    );

/// A December with three A's for Dr One, one B for Dr One, and nothing for
/// Dr Two.
MonthSchedule _december() => MonthSchedule(
      year: 2026,
      month: 12,
      days: {
        '2026-12-01': [Slot(code: 'A', doctorId: 'doc-one')],
        '2026-12-02': [
          Slot(code: 'A', doctorId: 'doc-one'),
          Slot(code: 'B', doctorId: 'doc-one')
        ],
        '2026-12-03': [Slot(code: 'A', doctorId: 'doc-one')],
      },
      report: const GenerationReport(required: 6, filled: 4),
    );

/// The same doctor holding the same code three times in November.
MonthSchedule _november() => MonthSchedule(
      year: 2026,
      month: 11,
      days: {
        '2026-11-10': [Slot(code: 'A', doctorId: 'doc-one')],
        '2026-11-11': [Slot(code: 'A', doctorId: 'doc-one')],
        '2026-11-12': [Slot(code: 'A', doctorId: 'doc-one')],
      },
      report: const GenerationReport(required: 3, filled: 3),
    );

Future<void> _pump(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(body: SingleChildScrollView(child: child)),
  ));
  await tester.pumpAndSettle();
}

/// The row for one doctor, as the numbers left to right under the code
/// columns. Read off the rendered cells, not from the widget's inputs: a test
/// that asks the map what it holds cannot see a cell that was never drawn.
List<String> _row(WidgetTester tester, String doctorName) {
  final row = find.ancestor(
    of: find.text(doctorName),
    matching: find.byType(Row),
  );
  final cells = <String>[];
  for (final element in find.descendant(of: row.first, matching: find.byType(Text)).evaluate()) {
    final text = (element.widget as Text).data;
    if (text != null) cells.add(text);
  }
  return cells;
}

void main() {
  testWidgets('a doctor shows the count he has of each code', (tester) async {
    final config = _department();
    final month = _december();
    await _pump(tester, AnalysisTable(config: config, schedule: month));

    // Dr One: three A's and one B. The name is the first cell of the row.
    expect(_row(tester, 'Dr One'), ['Dr One', '3', '1']);
    // And the table's own arithmetic, code by code: A 3, B 1.
    expect(find.text('3'), findsWidgets);
    expect(find.text('1'), findsWidgets);
  });

  testWidgets('a month with no days is a table of zeros, not an empty table',
      (tester) async {
    final config = _department();
    final empty = MonthSchedule(
      year: 2026,
      month: 12,
      days: {},
      report: const GenerationReport(required: 0, filled: 0),
    );
    await _pump(tester, AnalysisTable(config: config, schedule: empty));

    // Both doctors are rows, every cell is a number, and every number is zero.
    expect(_row(tester, 'Dr One'), ['Dr One', '0', '0']);
    expect(_row(tester, 'Dr Two'), ['Dr Two', '0', '0']);
    // The header row carries the department's codes in its order.
    expect(find.text('A'), findsOneWidget);
    expect(find.text('B'), findsOneWidget);
  });

  testWidgets('a doctor with no days of a code shows 0 in that column',
      (tester) async {
    final config = _department();
    final month = _december();
    await _pump(tester, AnalysisTable(config: config, schedule: month));

    // Dr Two holds nothing at all in this month: a row, not a gap.
    expect(_row(tester, 'Dr Two'), ['Dr Two', '0', '0']);

    // And a doctor who holds one code and none of the other shows the one and
    // a zero, rather than a dash or a blank.
    final onlyDay = _department(doctors: const [
      Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 28),
    ]);
    await _pump(tester, AnalysisTable(config: onlyDay, schedule: month));
    expect(_row(tester, 'Dr One'), ['Dr One', '3', '1']);
  });

  testWidgets(
      'a doctor holding the code in another month shows only this month\'s count',
      (tester) async {
    final config = _department();
    final november = _november();
    final december = _december();

    // The year's running total really is a year: three in November plus three
    // in December is six for Dr One under code A. This is the number a table
    // filled from `byCode` would put in December's cell.
    final year = YearLedger(year: 2026)
        .add(config, november, asRecord: true)
        .add(config, december, asRecord: true);
    expect(year.of('doc-one').byCode['A'], 6,
        reason: 'the ledger is a year total, and this is what makes the next '
            'assertion mean something');

    // The month's own table shows December's three, not the year's six.
    await _pump(tester, AnalysisTable(config: config, schedule: december));
    expect(_row(tester, 'Dr One'), ['Dr One', '3', '1'],
        reason: 'rule 49 asks for the count he has in the month on screen; a '
            'cell reading 6 would be the year wearing December\'s name');
  });
  _rule49ThreeByFour();

}

/// Three doctors and four codes: the shape rule 49's table has to hold, and
/// the one the warden asked for by number - 3 x 4 = 12 cells, each of them a
/// count, none of them a blank and none of them a dash.
DepartmentConfig _department3x4() => DepartmentConfig(
      id: 'dept-49',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: const {
        1: ['A', 'B', 'C', 'D'],
        2: ['A', 'B', 'C', 'D'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, label: 'Day'),
        ShiftCode(
            code: 'B', startMin: 15 * 60, endMin: 23 * 60, label: 'Evening'),
        ShiftCode(
            code: 'C', startMin: 23 * 60, endMin: 7 * 60, label: 'Night'),
        ShiftCode(code: 'D', startMin: 9 * 60, endMin: 17 * 60, label: 'Late'),
      ],
      doctors: const [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 28),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 28),
        Doctor(id: 'doc-three', name: 'Dr Three', targetShifts: 28),
      ],
    );

/// A December with a known count per doctor per code, and holes in it: Dr Two
/// holds nothing of A or C, Dr Three holds nothing of A or B, and one slot on
/// the second is open (no doctor), which is not a shift anybody holds.
MonthSchedule _month3x4() => MonthSchedule(
      year: 2026,
      month: 12,
      days: {
        '2026-12-01': [
          Slot(code: 'A', doctorId: 'doc-one'),
          Slot(code: 'A', doctorId: 'doc-one'),
          Slot(code: 'B', doctorId: 'doc-two'),
          Slot(code: 'D', doctorId: 'doc-two'),
          Slot(code: 'C', doctorId: 'doc-three'),
        ],
        '2026-12-02': [
          Slot(code: 'B', doctorId: 'doc-one'),
          Slot(code: 'B', doctorId: 'doc-two'),
          Slot(code: 'D', doctorId: 'doc-three'),
          Slot(code: 'C'),
        ],
        '2026-12-03': [
          Slot(code: 'A', doctorId: 'doc-one'),
          Slot(code: 'C', doctorId: 'doc-three'),
          Slot(code: 'D', doctorId: 'doc-three'),
        ],
      },
      report: const GenerationReport(required: 12, filled: 11),
    );

void _rule49ThreeByFour() {
  testWidgets('three doctors against four codes is twelve cells, each a number '
      'counted from the month it draws', (tester) async {
    final config = _department3x4();
    final month = _month3x4();
    await _pump(tester, AnalysisTable(config: config, schedule: month));

    final doctors = analysisDoctors(config, month);
    final codes = analysisCodes(config, month);
    expect(doctors.length, 3, reason: 'three doctors are three rows');
    expect(codes.length, 4, reason: 'four codes are four columns');

    // 1. Twelve cells, drawn: counted off the rendered rows, not the map.
    var cells = 0;
    for (final doctor in doctors) {
      final row = _row(tester, doctor.name);
      expect(row.length, 1 + codes.length,
          reason: '${doctor.name} is a name and four numbers, nothing else');
      for (final cell in row.skip(1)) {
        // 2. Every cell is a number. A blank cell, a dash or an empty string
        //    fails here, which is the half of rule 49 that says "starting from
        //    zero".
        expect(RegExp(r'^\d+$').hasMatch(cell), isTrue,
            reason: 'a cell is a number and nothing else, and this one is '
                '"$cell" in the ${doctor.name} row');
        cells++;
      }
    }
    expect(cells, 12, reason: '3 doctors x 4 codes is 12 cells');

    // 3. The number in a cell is that doctor's count of that code in this
    //    month, counted here from the same slots the month loads - never from
    //    a year total and never from the table's own answer.
    for (final doctor in doctors) {
      final row = _row(tester, doctor.name);
      for (var i = 0; i < codes.length; i++) {
        var n = 0;
        for (final slots in month.days.values) {
          for (final slot in slots) {
            if (slot.doctorId == doctor.id && slot.code == codes[i]) n++;
          }
        }
        expect(row[1 + i], '$n',
            reason: '${doctor.name} holds ${codes[i]} $n times in December, '
                'and the cell says "${row[1 + i]}"');
      }
    }

    // The zeros are written, not left out: Dr Two holds none of A or C, and
    // the open slot on the second is nobody's shift.
    expect(_row(tester, 'Dr Two'), ['Dr Two', '0', '2', '0', '1']);
    expect(_row(tester, 'Dr Three'), ['Dr Three', '0', '0', '2', '2']);
  });
}
