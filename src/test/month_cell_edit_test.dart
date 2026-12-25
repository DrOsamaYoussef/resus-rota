import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/month.dart';
import 'package:resus_rota/src/ui/month_table.dart';

DepartmentConfig _dept() => DepartmentConfig(
      id: 'dept-edit',
      name: 'ED',
      hospital: 'A Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
      weekendDays: [5, 6],
      coverage: {
        for (var w = 1; w <= 6; w++) w: ['A', 'B'],
        7: ['A', 'A', 'B'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'B', startMin: 15 * 60, endMin: 23 * 60),
        ShiftCode(code: 'C', startMin: 23 * 60, endMin: 7 * 60, night: true),
      ],
      rules: const DeptRules(),
      doctors: const [
        Doctor(id: 'doc-a', name: 'Dr Alpha', targetShifts: 8),
        Doctor(id: 'doc-b', name: 'Dr Beta', targetShifts: 8),
      ],
    );

/// A month far enough ahead that no day is in the past: `editSlot` refuses a
/// day that has been worked, and a test that ran on the last days of a month
/// would fail for the calendar rather than for the code.
MonthSchedule _month() {
  final days = <String, List<Slot>>{};
  for (var d = 1; d <= 31; d++) {
    final key = '2027-03-${d.toString().padLeft(2, '0')}';
    days[key] = [
      Slot(code: 'A', doctorId: 'doc-a'),
      Slot(code: 'B', doctorId: 'doc-b'),
    ];
  }
  return MonthSchedule(
    year: 2027,
    month: 3,
    days: days,
    report: const GenerationReport(required: 62, filled: 62),
    state: MonthState.draft,
  );
}

void main() {
  testWidgets('a cell changes by hand, says what it costs first, and is taken back',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveDepartment(_dept());
    await store.saveMonth('dept-edit', _month());
    final month = store.monthFor(2027, 3)!;

    await tester.pumpWidget(AppScope(
      store: store,
      child: MaterialApp(
        home: Scaffold(
          body: MonthPage(schedule: month, embedded: true),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // Tap the first A in the grid: the cell the hand may change.
    final cell = find
        .descendant(of: find.byType(MonthTable), matching: find.text('A'))
        .first;
    await tester.tap(cell);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cell-save')), findsOneWidget,
        reason: 'a cell with a shift opens the editor');

    // The warning is on screen before anything is written.
    expect(find.byKey(const Key('cell-warning')), findsOneWidget,
        reason: 'the cost is named before the save, not after it');

    // Change the code to one that costs the department cover.
    await tester.tap(find.byKey(const Key('cell-code-C')));
    await tester.pumpAndSettle();
    final warned = tester
        .widget<Text>(find.byKey(const Key('cell-warning')))
        .data;
    expect(warned, isNotNull);

    await tester.tap(find.byKey(const Key('cell-save')));
    await tester.pumpAndSettle();

    final after = store.monthFor(2027, 3)!;
    expect(after.audit.length, 1, reason: 'the change is written once');
    expect(after.days['2027-03-01']!.first.code, 'C');
    expect(after.revision, greaterThan(month.revision));

    // Undo takes it back, and leaves its own line.
    await tester.tap(find.byKey(const Key('month-undo')));
    await tester.pumpAndSettle();
    final undone = store.monthFor(2027, 3)!;
    expect(undone.days['2027-03-01']!.first.code, 'A',
        reason: 'undo restores the code the cell carried');
    expect(undone.audit.length, 2,
        reason: 'the reversal is recorded like any other hand change');
  });

  testWidgets('an approved month offers no cell editor and no undo',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveDepartment(_dept());
    final month0 = _month();
    final approved = month0.copyWith(
      state: MonthState.approved,
      approvedBy: 'Dr Head',
      approvedAt: '2026-12-25T20:00:00.000Z',
    );
    // The month is handed to the screen rather than saved: `saveMonth` marks a
    // month `saved`, and the approved state is what this test is about.
    final month = approved;
    expect(month.isApproved, isTrue, reason: 'the month is a record first');

    await tester.pumpWidget(AppScope(
      store: store,
      child: MaterialApp(
        home: Scaffold(
          body: MonthPage(schedule: month, embedded: true),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final cell = find
        .descendant(of: find.byType(MonthTable), matching: find.text('A'))
        .first;
    await tester.tap(cell);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cell-save')), findsNothing,
        reason: 'an approved month does not move by hand');
    expect(find.byKey(const Key('month-undo')), findsNothing);
  });
}
