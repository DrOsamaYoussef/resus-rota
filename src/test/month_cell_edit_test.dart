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
        // Two codes, and the month's one shift sits on B while every day asks
        // for A. The table's two letters have to stay apart: the core row prints
        // the letter of a missing code under every short day, so the cell's own
        // letter must be one the core row never prints. (The build lane caught
        // this: the first version tapped find.text('A') and the core row held
        // thirty more of them, so the finder was never unique.)
        shiftCodes: [
          ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
          ShiftCode(
              code: 'B', startMin: 15 * 60, endMin: 23 * 60, label: 'Evening'),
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
          ? <Slot>[Slot(code: 'B', doctorId: 'doc-one')]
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
              // The table opens on today, so day 1 is scrolled out of reach and
              // a tap on it derives a negative offset. The month in this fixture
              // is December 2026 and its one shift is on the first day, so the
              // host opens on that day. (The build lane's failure: Offset
              // (-292.5, 50.5) would not hit test.)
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

    // One shift in the whole month, so one tap target and one answer. B, not A:
    // the core row prints A under all thirty short days, so only B names the one
    // cell that holds a shift.
    expect(find.text('B'), findsOneWidget);
    await tester.tap(find.text('B'));
    await tester.pump();

    expect(doctor, 'doc-one',
        reason: 'the tap names the doctor whose row it landed on');
    expect(day, '2026-12-01',
        reason: 'and the day of the column it landed in');
  });

  testWidgets(
      'a tap on an empty cell hands back its doctor and its day',
      (tester) async {
    // Measured on the published build of 28 December 2026 (`498f385`) at 17:09:
    // an empty cell answered nothing. The table drew the tap only on a cell that
    // held a code, on the reading that "adding one is another operation" - and
    // no other operation existed, so a day the generator left empty could only
    // be filled by importing a sheet. Every cell answers now.
    final store = await freshStore();
    String? doctor;
    String? day;
    await tester.pumpWidget(host(store, onEditCell: (id, key) {
      doctor = id;
      day = key;
    }));
    await tester.pump();

    // Day 2 holds nothing: its column header gives the x, the one filled cell
    // gives the doctor row's y.
    final rowY = tester.getCenter(find.text('B')).dy;
    final columnX = tester.getCenter(find.text('2')).dx;
    await tester.tapAt(Offset(columnX, rowY));
    await tester.pump();

    expect(doctor, 'doc-one',
        reason: 'the empty cell names the doctor whose row it sits on');
    expect(day, '2026-12-02',
        reason: 'and the day of its own column, which held no shift');
  });

  testWidgets('a table given no editor takes the tap quietly', (tester) async {
    final store = await freshStore();
    await tester.pumpWidget(host(store));
    await tester.pump();

    expect(find.text('B'), findsOneWidget);
    await tester.tap(find.text('B'));
    await tester.pump();

    expect(tester.takeException(), isNull,
        reason: 'a reading screen has no editor, and a tap on it must not '
            'throw or open anything');
  });
}
