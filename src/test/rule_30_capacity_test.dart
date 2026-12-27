// Rule 30: capacity is the sum of the numbers each doctor must achieve.
//
// What is asserted here: capacity is the sum of the doctors' target numbers, and
// a shift counts towards it whatever its kind - an administrative shift is still
// a shift in the number. What is not asserted: that the number was read from the
// panel rather than a constant; the panel is the config, and the config in this
// test is written by hand.
//
// Written 27 December 2026 on branch rule36-share, for the rule-numbered suite.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department({int secondTarget = 3, String secondCode = 'ADM'}) =>
    DepartmentConfig(
      id: 'dept-capacity',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: {
        for (var weekday = 1; weekday <= 7; weekday++)
          weekday: ['D', secondCode],
      },
      shiftCodes: [
        const ShiftCode(
            code: 'D', startMin: 8 * 60, endMin: 20 * 60, label: 'Day', distributable: true),
        const ShiftCode(
            code: 'ADM',
            startMin: 8 * 60,
            endMin: 14 * 60,
            label: 'Administrative',
            distributable: true),
      ],
      doctors: [
        const Doctor(id: 'doc-clinical', name: 'Dr Clinical', targetShifts: 15),
        Doctor(id: 'doc-admin', name: 'Dr Admin', targetShifts: secondTarget),
      ],
    );

void main() {
  test('rule 30: capacity is the sum of the doctors\' numbers', () {
    final month = RosterEngine(_department(), seed: 30).generate(2027, 3);
    final targets = _department().doctors.fold<int>(0, (a, d) => a + d.targetShifts);
    expect(targets, 18);
    expect(month.report.capacity, targets);
  });

  test('rule 30: an administrative shift still counts in the number', () {
    final clinical = RosterEngine(_department(secondTarget: 3, secondCode: 'ADM'), seed: 30)
        .generate(2027, 3);
    final dayOnly = RosterEngine(_department(secondTarget: 3, secondCode: 'D'), seed: 30)
        .generate(2027, 3);
    expect(clinical.report.capacity, dayOnly.report.capacity,
        reason: 'the kind of the shift must not take a shift out of the number');
  });
}
