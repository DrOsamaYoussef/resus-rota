// Map lines 4 and 5: the Fold's two cell sizes, 27 and 34, and the square cell.
//
// His rule, 22 December 2026, quoted in month_table.dart: "حجم الخلايا ثابت
// والمساحة لو زادة عدد الخلايا المعروضة يزيد" - the cell is fixed and more
// width means more columns, never a bigger cell. The two sizes are the rule's
// numbers: 27 on a folded phone where seven whole days must fit beside the name
// and total columns, 34 anywhere wider.
//
// Measured on the rendered day head, which is drawn with `width: cell` and
// `height: _headH` where `_headH => cell`: the same number twice is what makes
// the cell square, and measuring the drawn box is the only way to hold it.
//
// Written 29 December 2026 by the build lane on 795b01c.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/month_table.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-geometry',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {
        1: ['A'], 2: ['A'], 3: ['A'], 4: ['A'], 5: ['A'], 6: ['A'], 7: ['A'],
      },
      shiftCodes: [
        ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
      ],
      doctors: [Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14)],
    );

MonthSchedule _month() {
  final days = <String, List<Slot>>{};
  for (var d = 1; d <= 31; d++) {
    days['2026-12-${d.toString().padLeft(2, '0')}'] = const <Slot>[];
  }
  return MonthSchedule(
    year: 2026,
    month: 12,
    days: days,
    report: const GenerationReport(required: 31, filled: 0),
    terms: const MonthTerms(numbers: {'doc-one': 14}),
  );
}

Future<void> _pump(WidgetTester tester, double width) async {
  SharedPreferences.setMockInitialValues({});
  final store = AppStore();
  await store.load();
  await store.saveDepartment(_department());
  final month = _month();
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AppScope(
    store: store,
    child: MaterialApp(
      home: Scaffold(
        body: MonthTable(
          schedule: month,
          config: _department(),
          dates: [for (final key in month.orderedDates) parseDateKey(key)],
          focusDay: DateTime(2026, 12, 1),
        ),
      ),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  // The two sizes are read off the drawn cell rather than off a constant: the
  // constants are private to the table's state, and a test that read them would
  // be asserting that a number equals itself.

  testWidgets('a day cell is square, 27 on a phone', (tester) async {
    await _pump(tester, 390);
    final size = tester.getSize(find.byKey(const ValueKey('focused-day-head')));
    expect(size.width, 27, reason: 'the folded size, on a 390 phone');
    expect(size.height, size.width,
        reason: 'a square cell: the drawn box is the same number twice');
  });

  testWidgets('a day cell is square, 34 on a wide screen', (tester) async {
    await _pump(tester, 900);
    final size = tester.getSize(find.byKey(const ValueKey('focused-day-head')));
    expect(size.width, 34, reason: 'the open size, on a wide table');
    expect(size.height, size.width, reason: 'and still a square');
  });

  testWidgets('more width shows more days, never a bigger cell',
      (tester) async {
    await _pump(tester, 1400);
    final size = tester.getSize(find.byKey(const ValueKey('focused-day-head')));
    expect(size.width, 34,
        reason: 'his rule: the cell is fixed and the extra width shows more '
            'columns, so 1400 must not give a 40-pixel cell');
    expect(size.height, 34);
  });
}
