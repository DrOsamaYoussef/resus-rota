import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/number_checks.dart';

/// A number the calendar cannot hold, said before the build instead of after.
///
/// Measured 28 December 2026 on the head's own month: a doctor with a number of
/// 8 who left on 8 January, whose month ended 7/8 with a breach beside it. The
/// board takes a written number literally - that is his decision - but it must
/// say, before a single shift is placed, that the days cannot reach it.
DepartmentConfig department({Doctor? extra, bool prorate = true}) =>
    DepartmentConfig(
      id: 'dept-numbers',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [5, 6],
      prorateTarget: prorate,
      coverage: const {
        1: ['A'],
        2: ['A'],
        3: ['A'],
        4: ['A'],
        5: ['A'],
        6: ['A'],
        7: ['A'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
      ],
      doctors: [
        const Doctor(id: 'doc-full', name: 'Dr Full', targetShifts: 26),
        if (extra != null) extra,
      ],
    );

void main() {
  test('a number larger than the days a leaving doctor can work is named',
      () {
    // Left on 8 January 2027. January 2027: 1 Jan is a Friday, and the weekend
    // here is Friday and Saturday, so the days he can work are 3,4,5,6,7 and
    // 8 January - six days.
    final doctor = Doctor(
      id: 'doc-left',
      name: 'Dr Left',
      targetShifts: 18,
      leftDate: '2027-01-08',
      // His row does not work weekends, so the days he can be given a shift on
      // are the weekdays inside his contract.
      worksWeekends: false,
    );
    final check = numberCheck(department(extra: doctor), 2027, 1,
        terms: const MonthTerms(numbers: {'doc-left': 8}));
    expect(check.doctors.length, 1);
    final warning = check.doctors.single;
    expect(warning.doctorName, 'Dr Left');
    expect(warning.number, 8);
    expect(warning.availableDays, 5,
        reason: 'inside the contract, inside the month, not on a weekend');
    expect(warning.maxPossible, 5);
    expect(warning.beyond, 3);
  });

  test('a number the days can hold is not a warning', () {
    final doctor = Doctor(
      id: 'doc-left',
      name: 'Dr Left',
      targetShifts: 18,
      leftDate: '2027-01-08',
      worksWeekends: false,
    );
    final check = numberCheck(department(extra: doctor), 2027, 1,
        terms: const MonthTerms(numbers: {'doc-left': 5}));
    expect(check.doctors, isEmpty);
  });

  test('leave days are not days the number can be reached on', () {
    final doctor = Doctor(
      id: 'doc-away',
      name: 'Dr Away',
      targetShifts: 18,
      worksWeekends: false,
      leave: const [
        LeaveRange(from: '2027-01-01', to: '2027-01-24', type: 'annual'),
      ],
    );
    final check = numberCheck(department(extra: doctor), 2027, 1,
        terms: const MonthTerms(numbers: {'doc-away': 18}));
    final warning = check.doctors.single;
    // 25 to 31 January, minus the Friday and Saturday in it: 25,26,27,28,31.
    expect(warning.availableDays, 5);
    expect(warning.number, 18);
    expect(warning.beyond, 13);
  });

  test('the department total is read against the days it has', () {
    final doctor = Doctor(
      id: 'doc-left',
      name: 'Dr Left',
      targetShifts: 18,
      leftDate: '2027-01-08',
      worksWeekends: false,
    );
    final check = numberCheck(department(extra: doctor), 2027, 1,
        terms: const MonthTerms(numbers: {'doc-full': 26, 'doc-left': 8}));
    expect(check.numbersTotal, 34);
    expect(check.isEmpty, isFalse,
        reason: 'a doctor whose number the days cannot hold is never silent');
  });
}
