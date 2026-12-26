// The month's own table hands a tap back to the screen that can edit it.
//
// His decision of 21 December 2026, on the record: «الرئيس يعدّل بإيده وياخذ
// تحذير» - the head edits by hand and takes a warning. Until this test there was
// no cell in the month that answered a tap: WeekGrid held the only editing in
// the app and no screen used it, so the app could generate and show a month but
// not change one.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/month_table.dart';

void main() {
  Future<AppStore> freshStore() async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    return store;
  }

  DepartmentConfig department() => const DepartmentConfig(
        id: 'dept-edit',
        name: 'Emergency Department',
        hospital: 'Example Hospital',
        headName: 'Dr Head',
        weekendDays: [6, 7],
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
          ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
        ],
        doctors: [
          Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
          Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
        ],
      );

  /// One shift in the whole month: day 1, Dr One on A. Everything else is empty,
  /// so a tap can land on one cell only and the answer cannot be a coincidence.
  MonthSchedule month() {
    final days = <String, List<Slot>>{};
    for (var d = 1; d <= 31; d++) {
      final key = '2026-12-${d.toString().padLeft(2, '0')}';
      days[key] = d == 1
          ? <Slot>[Slot(code: 'A', doctorId: 'doc-one')]
          : const <Slot>[];
    }
    return MonthSchedule(
      year: 2026,
      month: 12,
      days: days,
      report: const GenerationReport(required: 31, filled: 1),
      terms: const MonthTerms(numbers: {'doc-one': 14, 'doc-two': 14}),
      solverVersion: 'test',
    );
  }

  Widget host(AppStore store,
          {void Function(String doctorId, String dateKey)? onEditCell}) =>
      AppScope(
        store: store,
        child: MaterialApp(
          home: Scaffold(
            body: MonthTable(
              schedule: month(),
              config: department(),
              dates: [
                for (final key in month().orderedDates) parseDateKey(key),
              ],
              // Open on the day the shift is on. Without it the table opens on
              // today, which in this month is the twenty-sixth, and the first
              // of December is scrolled off the left edge.
              focusDay: DateTime(2026, 12, 1),
              onEditCell: onEditCell,
            ),
          ),
        ),
      );

  testWidgets(
      'a tap on a cell that holds a shift hands back its doctor and its day',
      (tester) async {
    final store = await freshStore();
    String? doctor;
    String? day;
    await tester.pumpWidget(host(store, onEditCell: (id, key) {
      doctor = id;
      day = key;
    }));
    await tester.pump();

    // One shift in the whole month, so one answer. The 'A' the tap lands on is
    // the body cell, not the first 'A' on the sheet: the CORE row names the
    // other thirty days as missing A posts, and those are text too.
    final cell = find
        .descendant(of: find.byType(MonthTable), matching: find.text('A'))
        .first;
    await tester.tap(cell);
    await tester.pump();

    expect(doctor, 'doc-one',
        reason: 'the tap names the doctor whose row it landed on');
    expect(day, '2026-12-01',
        reason: 'and the day of the column it landed in');
  });

  testWidgets('a table given no editor takes the tap quietly', (tester) async {
    final store = await freshStore();
    await tester.pumpWidget(host(store));
    await tester.pump();

    final cell = find
        .descendant(of: find.byType(MonthTable), matching: find.text('A'))
        .first;
    await tester.tap(cell);
    await tester.pump();

    expect(tester.takeException(), isNull,
        reason: 'a reading screen has no editor, and a tap on it must not '
            'throw or open anything');
  });
}
