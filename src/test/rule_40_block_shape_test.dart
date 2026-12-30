// Rule 40: the shape of the month. A block is consecutive days on the same
// code, and the department sets how long one should be. The rule's title was in
// the validator and the measure was not, so a month built out of one-day blocks
// came back clean - his January 2027 read as sound at 1.2 to 1.5 shifts a block.
//
// The test is one month apart: the same doctors, the same cover, and only the
// block shape changed. The one-day month must be named, the four-day month must
// not be. Run against the tree before the check existed, the first test fails:
// rule 40 reported nothing at all.
//
// Written 30 December 2026, build lane, against f0ef188.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/validation/validator.dart';

DepartmentConfig _department() => DepartmentConfig(
      id: 'dept-blocks',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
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
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, label: 'Day'),
      ],
      rules: const DeptRules(blockTarget: 3),
      doctors: const [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
      ],
    );

MonthSchedule _month(Map<String, List<Slot>> days) => MonthSchedule(
      year: 2027,
      month: 1,
      days: days,
      report: const GenerationReport(required: 28, filled: 28),
    );

String _key(int day) => '2027-01-${day.toString().padLeft(2, '0')}';

void main() {
  test('a month of one-day blocks is named by rule 40', () {
    final days = <String, List<Slot>>{};
    for (var d = 1; d <= 28; d++) {
      days[_key(d)] = [Slot(code: 'A', doctorId: d.isOdd ? 'doc-one' : 'doc-two')];
    }
    final report = Validator(_department()).run(_month(days));
    final rule40 = report.rules.firstWhere((r) => r.rule == 40);
    expect(rule40.breaches, isNotEmpty,
        reason: '14 shifts in 14 one-day blocks is an average of 1.00 and must '
            'be named, not shown as sound');
  });

  test('a month of four-day blocks passes rule 40', () {
    final days = <String, List<Slot>>{};
    var day = 1;
    while (day <= 28) {
      final block = day ~/ 5; // 0,0,0,0,1,1,1,1,...
      final doctor = block.isEven ? 'doc-one' : 'doc-two';
      for (var k = 0; k < 4 && day <= 28; k++) {
        days[_key(day)] = [Slot(code: 'A', doctorId: doctor)];
        day++;
      }
      day++; // a day off between blocks
    }
    final report = Validator(_department()).run(_month(days));
    final rule40 = report.rules.firstWhere((r) => r.rule == 40);
    expect(rule40.breaches, isEmpty,
        reason: 'four-day blocks average 4.00 and must not be named');
  });
}
