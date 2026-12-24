import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/ui/rota.dart';

/// Map line 43: the approved grid, shown in five states.
///
/// The Doctor view is one of the five. A month that still holds a doctor who
/// left the department keeps his shifts - an approved month is a signed record,
/// and MonthSchedule.departedNames carries the name he was known by - so the
/// Doctor view has to be able to open him. Before this test's change the view
/// walked the department's live doctor list only, so that doctor's part of the
/// approved grid was unreachable in one of the five views while the Grid, Day
/// and Code views all still drew him.
DepartmentConfig _department() => DepartmentConfig(
      id: 'dept-ed',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Alpha',
      headTitle: 'Consultant',
      weekendDays: const [5, 6],
      coverage: const {
        1: ['A', 'B*'],
        2: ['A', 'B*'],
        3: ['A', 'B*'],
        4: ['A', 'B*'],
        5: ['A', 'B*'],
        6: ['A', 'B*'],
        7: ['A', 'B*'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, night: true),
      ],
      doctors: const [
        Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 10),
      ],
      settingsVersion: 1,
    );

/// February 2027: the live doctor works the first days, the doctor who has
/// left the department works the last ones.
MonthSchedule _month() {
  final days = <String, List<Slot>>{};
  for (var d = 1; d <= 28; d++) {
    final date = DateTime(2027, 2, d);
    days[dateKey(date)] = [
      Slot(code: 'A', doctorId: d <= 14 ? 'doc-alpha' : 'doc-gone'),
      Slot(code: 'B*', doctorId: 'doc-alpha'),
    ];
  }
  return MonthSchedule(
    year: 2027,
    month: 2,
    days: days,
    report: const GenerationReport(required: 0, filled: 0),
    state: MonthState.approved,
    departedNames: const {'doc-gone': 'Dr Gone'},
  );
}

void main() {
  testWidgets('the Doctor view can open a doctor the month still holds',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(673, 841));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RotaTab(
          config: _department(),
          approved: _month(),
          label: 'February 2027',
          onShiftMonth: (_) {},
        ),
      ),
    ));
    await tester.pump();

    // Into the Doctor view, the fourth of the five.
    await tester.tap(find.text('Doctor'));
    await tester.pump();
    expect(find.textContaining('Alpha'), findsWidgets,
        reason: 'the view opens on the first doctor');

    // One swipe forward: the next doctor in the month is the one who left.
    await tester.fling(find.byType(RotaTab), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();

    expect(find.textContaining('Gone'), findsWidgets,
        reason: 'a doctor the approved month still holds is reachable in the '
            'Doctor view, not only in the Grid, Day and Code views');
  });
}

