// Rule 56: the same month, the same version, the same rota.
//
// What is asserted: two builds from the same config with the same seed produce
// the same grid, cell for cell, compared as a fingerprint string. What is not
// asserted: that a different seed produces a different month - the engine is
// allowed to converge on the same answer, so that would be a false failure.
//
// Written 27 December 2026 on branch rule36-share, for the rule-numbered suite.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-determinism',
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
        ShiftCode(code: 'D', startMin: 8 * 60, endMin: 20 * 60, label: 'Day', distributable: true),
        ShiftCode(code: 'N', label: 'Night', startMin: 20 * 60, endMin: 8 * 60, night: true),
      ],
      doctors: [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
        Doctor(id: 'doc-three', name: 'Dr Three', targetShifts: 14),
      ],
    );

String _fingerprint(MonthSchedule month) {
  final keys = month.days.keys.toList()..sort();
  final out = StringBuffer();
  for (final key in keys) {
    out.write(key);
    out.write('|');
    for (final slot in month.days[key]!) {
      out.write(slot.code);
      out.write(':');
      out.write(slot.doctorId ?? '-');
      out.write(',');
    }
    out.write('\n');
  }
  return out.toString();
}

void main() {
  test('rule 56: the same config and seed build the same month twice', () {
    final first = RosterEngine(_department(), seed: 56).generate(2027, 4);
    final second = RosterEngine(_department(), seed: 56).generate(2027, 4);
    expect(_fingerprint(first), _fingerprint(second));
  });

  test('rule 56: the fingerprint covers every day of the month', () {
    final month = RosterEngine(_department(), seed: 56).generate(2027, 4);
    expect(month.days.length, 30, reason: 'April has 30 days');
  });
}
