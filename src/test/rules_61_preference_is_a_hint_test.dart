// Rule 61: a doctor's job title and his preferences are properties of his row,
// as rule 24 sets out for his codes and weekdays, not rules of the department. A
// preference is a hint and never a rule: it moves a placement only where no rule
// decides, and it never overrides a rule, a limit or a number.
//
// The sharp edge is the second sentence, so that is what is asserted. A doctor
// who prefers a code he is not allowed does not get it, however much the engine
// scores preferences - the score is a hint and the allowed list is a rule. And a
// preference does not change the number he must achieve, because a hint cannot
// move a number.
//
// What is not asserted, and why: that a preference moves a placement where no
// rule decides is a property of the scorer's arithmetic, and asserting it would
// mean reproducing the scoring in the test. The negative - that the hint loses to
// the rule - is the half that can fail for a reason worth knowing.
//
// Written 22 December 2026 by the rules warden on branch warden/import-screens.
// NOT RUN: no Dart or Flutter toolchain in that lane; the probe runs it.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-preference',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {
        1: ['D', 'N'],
        2: ['D', 'N'],
        3: ['D', 'N'],
        4: ['D', 'N'],
        5: ['D', 'N'],
        6: ['D', 'N'],
        7: ['D', 'N'],
      },
      shiftCodes: [
        ShiftCode(code: 'D', startMin: 8 * 60, endMin: 20 * 60, label: 'Day'),
        ShiftCode(
            code: 'N',
            label: 'Night',
            startMin: 20 * 60,
            endMin: 8 * 60,
            night: true),
      ],
      doctors: [
        // He would rather work nights, and his row does not allow them.
        Doctor(
          id: 'doc-one',
          name: 'Dr One',
          role: 'Registrar',
          targetShifts: 14,
          allowedCodes: ['D'],
          preferredCodes: ['N'],
        ),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
      ],
    );

void main() {
  test('a preference never overrides a rule', () {
    final schedule = RosterEngine(_department(), seed: 202702).generate(2027, 2);

    final his = [
      for (final entry in schedule.days.entries)
        for (final slot in entry.value)
          if (slot.doctorId == 'doc-one') MapEntry(entry.key, slot.code),
    ];

    expect(his, isNotEmpty, reason: 'he is working this month');
    expect(his.every((s) => s.value == 'D'), isTrue,
        reason: 'he prefers nights and is allowed days only: the preference is '
            'a hint and the allowed list is a rule, so the hint loses');
  });

  test('a preference does not move a number', () {
    final schedule = RosterEngine(_department(), seed: 202702).generate(2027, 2);
    expect(schedule.report.targets['doc-one'], 14,
        reason: 'he must achieve the number on his row; what he would rather '
            'work changes nothing about how much he works');
  });

  test('his title and his preferences are his row, not the department', () {
    final config = _department();
    final him = config.doctorById('doc-one')!;
    final other = config.doctorById('doc-two')!;

    expect(him.role, 'Registrar');
    expect(other.role, '', reason: 'the other doctor has no title of his own');
    expect(him.preferredCodes, ['N']);
    expect(other.preferredCodes, isEmpty,
        reason: 'the department has no preference: it belongs to the row');
  });
}
