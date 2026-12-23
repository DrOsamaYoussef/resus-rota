// Rule 42: the night definition, and what it governs. The department sets when
// night starts and when it ends; that definition is what counts a night shift,
// in the ledger and in the family the placement gathers by.
//
// The assertions: with the definition at 18:00 to 05:00 a code starting at 19:00
// is a night, and with the department's own definition at 21:00 the same code is
// not - the setting decides, not the clock the program was written with. And the
// year ledger, which is what the next month's fairness is judged on, counts
// nights by the department's definition rather than by a fixed hour.
//
// Until 22 December 2026 the tree carried two night definitions: this one, and
// ShiftCode.isNight, which was `night || startMin >= 18:00 || startMin < 05:00`
// hardcoded, used by the generator's consecutive-nights check and by four
// screens. A department that set night to start at 21:00 got two answers to the
// same question, and one of them enforced a rest rule. The getter is gone: every
// call site now reads the department's definition - the generator's rest check,
// the code list in setup, the day row and the code view in the rota, and the
// colour a code is drawn in - so the two answers cannot come apart again.
//
// Written 22 December 2026 by the rules warden on branch warden/import-screens.
// NOT RUN: no Dart or Flutter toolchain in that lane; the probe runs it.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/ledger.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department({required int nightStart}) => DepartmentConfig(
      id: 'dept-night',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: const {
        1: ['E', 'L'],
        2: ['E', 'L'],
        3: ['E', 'L'],
        4: ['E', 'L'],
        5: ['E', 'L'],
        6: ['E', 'L'],
        7: ['E', 'L'],
      },
      shiftCodes: const [
        // 19:00 to 03:00: a night at 18:00, an evening at 21:00.
        ShiftCode(code: 'E', startMin: 19 * 60, endMin: 3 * 60, label: 'Late'),
        // 22:00 to 06:00: a night under either definition.
        ShiftCode(code: 'L', startMin: 22 * 60, endMin: 6 * 60, label: 'Night'),
      ],
      rules: DeptRules(nightStartMin: nightStart, nightEndMin: 5 * 60),
      doctors: const [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
      ],
    );

/// A February the test writes by hand: Dr One takes every 19:00 shift, Dr Two
/// every 22:00 shift, so the ledger's night count is the definition's answer and
/// nothing else.
MonthSchedule _handMonth(DepartmentConfig config) {
  final days = <String, List<Slot>>{};
  for (var d = 1; d <= 28; d++) {
    final key = '2027-02-${d.toString().padLeft(2, '0')}';
    days[key] = [
      Slot(code: 'E', doctorId: 'doc-one'),
      Slot(code: 'L', doctorId: 'doc-two'),
    ];
  }
  return MonthSchedule(
    year: 2027,
    month: 2,
    days: days,
    report: const GenerationReport(required: 56, filled: 56),
    // The ledger counts a month because it is the department's record, and a
    // record is approved. This fixture is a hand-written record, so it says so;
    // the assertions below are unchanged and still measure the night definition.
    state: MonthState.approved,
  );
}

void main() {
  test('the department\'s own definition decides what a night is', () {
    final atSix = _department(nightStart: 18 * 60);
    final atNine = _department(nightStart: 21 * 60);

    expect(atSix.isNightShift('E'), isTrue,
        reason: '19:00 is after a night that starts at 18:00');
    expect(atNine.isNightShift('E'), isFalse,
        reason: 'the department says night starts at 21:00, so a 19:00 shift is '
            'an evening shift, whatever hour the program was written with');
    expect(atNine.isNightShift('L'), isTrue,
        reason: '22:00 is a night under either definition');
  });

  test('the ledger counts nights by that definition, not by a fixed hour', () {
    final atSix = _department(nightStart: 18 * 60);
    final atNine = _department(nightStart: 21 * 60);

    final six = const YearLedger(year: 2027).add(atSix, _handMonth(atSix));
    final nine = const YearLedger(year: 2027).add(atNine, _handMonth(atNine));

    expect(six.of('doc-one').nights, 28,
        reason: 'every 19:00 shift is a night when night starts at 18:00');
    expect(nine.of('doc-one').nights, 0,
        reason: 'and none of them is when the department starts night at 21:00');
    expect(nine.of('doc-two').nights, 28,
        reason: 'the 22:00 shifts are nights under both definitions, so the '
            'difference above is the definition and not the counting');
    expect(six.of('doc-two').nights, 28);
  });
}
