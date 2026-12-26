import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/ui/month_table.dart';

/// The grid is a month, and seven whole days are what fits at the folded
/// width. The rest of the month is a drag away - and the drag has to work with
/// the pointer the reader actually has.
///
/// Flutter's default scroll behaviour leaves the mouse out of its drag devices
/// on the web and on desktop: the table answers a finger and ignores a mouse,
/// so on the served build a month cut off at the seventh day reads as a month
/// of seven days. Measured on the served build at 344x882 and at 673x841: a
/// real 800 ms pointer drag moved nothing.
DepartmentConfig _dept() => DepartmentConfig(
      id: 'dept-grid',
      name: 'Emergency Department',
      hospital: 'Northwind Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
      weekendDays: const [5, 6],
      coverage: const {
        1: ['A'],
        2: ['A'],
        3: ['A'],
        4: ['A'],
        5: ['A'],
        6: ['A'],
        7: ['A'],
      },
      shiftCodes: const [ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60)],
      doctors: const [
        Doctor(id: 'doc-1', name: 'Dr One', targetShifts: 20),
        Doctor(id: 'doc-2', name: 'Dr Two', targetShifts: 20),
      ],
    );

MonthSchedule _month() {
  final days = <String, List<Slot>>{};
  for (var d = 1; d <= 31; d++) {
    final key = '2027-01-${d.toString().padLeft(2, '0')}';
    days[key] = [
      Slot(code: 'A', doctorId: d.isEven ? 'doc-1' : 'doc-2'),
    ];
  }
  return MonthSchedule(
    year: 2027,
    month: 1,
    days: days,
    report: const GenerationReport(required: 31, filled: 31),
    state: MonthState.approved,
  );
}

Future<void> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(344, 700);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final config = _dept();
  final schedule = _month();
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: MonthTable(
        schedule: schedule,
        config: config,
        dates: [for (final k in schedule.orderedDates) parseDateKey(k)],
      ),
    ),
  ));
  await tester.pump();
}

void main() {
  testWidgets('a mouse drag moves the grid to the rest of the month',
      (tester) async {
    await _pump(tester);

    final day14 =
        find.descendant(of: find.byType(MonthTable), matching: find.text('14'));
    final before = tester.getTopLeft(day14.first).dx;
    expect(before, greaterThan(344),
        reason: 'day 14 starts outside the folded width');

    // A mouse, not a finger: the pointer the served build is dragged with.
    final centre = tester.getCenter(find.byType(MonthTable));
    final gesture =
        await tester.startGesture(centre, kind: PointerDeviceKind.mouse);
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(-26, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    final after = tester.getTopLeft(day14.first).dx;
    expect(after, lessThan(before), reason: 'the mouse drag moved nothing');
    expect(after, lessThan(344),
        reason: 'the rest of the month is reachable with the mouse');
  });

  testWidgets('a finger still drags it', (tester) async {
    await _pump(tester);
    final day14 =
        find.descendant(of: find.byType(MonthTable), matching: find.text('14'));
    final before = tester.getTopLeft(day14.first).dx;
    await tester.drag(find.byType(MonthTable), const Offset(-260, 0));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(day14.first).dx, lessThan(before));
  });
}
