// Rule 6: no future month is computed in advance.
//
// The assertion: a store with a department and no months has no month for any
// date, and building one month does not produce the next. A program that
// pre-computed ahead would answer for a month nobody asked for, and the answer
// would then be stale the moment a doctor's leave changed.
//
// This is the first test in this set that needs the store rather than the engine,
// so it mocks SharedPreferences the way the shipping tree's own backup test does.
// If the probe reports a platform-channel failure rather than an assertion
// failure, the harness is what is wrong, not the rule.
//
// Written 22 December 2026 by the rules warden, against the tree at b8a7d91.
// NOT RUN: no Dart or Flutter toolchain in this lane; the probe runs it.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-ahead',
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
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, label: 'Day'),
      ],
      doctors: [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
      ],
    );

/// A February with nothing placed: this test is about which months exist, not
/// about what is in them.
MonthSchedule _month(int year, int month) => MonthSchedule(
      year: year,
      month: month,
      days: {
        for (var d = 1; d <= 28; d++)
          '$year-${month.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}':
              [Slot(code: 'A')],
      },
      report: const GenerationReport(required: 28, filled: 0),
    );

void main() {
  test('a month nobody asked for does not exist', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = AppStore();
    await store.saveDepartment(_department());

    expect(store.monthFor(2027, 2), isNull,
        reason: 'no month has been built, so there is nothing to answer with');
    expect(store.monthFor(2027, 3), isNull);
    expect(store.monthFor(2027, 4), isNull);
  });

  test('building one month does not compute the next', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = AppStore();
    await store.saveDepartment(_department());
    await store.saveMonth('dept-ahead', _month(2027, 2));

    expect(store.monthFor(2027, 2), isNotNull,
        reason: 'the month that was built is there');
    expect(store.monthFor(2027, 3), isNull,
        reason: 'and the one after it is not: a month is computed when it is '
            'asked for, not in advance of it');
  });
}
