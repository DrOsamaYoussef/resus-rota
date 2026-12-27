// Rule 24: a doctor's restrictions are a record of that doctor.
//
// What is asserted: two doctors in one department, one of them restricted to a
// single code, and the built month keeps the restriction on his row only - the
// other doctor is not restricted by it. What is not asserted: that changing one
// doctor's row leaves another doctor's distribution untouched; that needs two
// builds of the same seed with one row changed, and the engine is free to
// reshuffle as long as the rules hold, so it would be a false failure.
//
// Written 27 December 2026 on branch rule36-share, for the rule-numbered suite.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-doctor-record',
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
        Doctor(id: 'doc-nights', name: 'Dr Nights', targetShifts: 12, allowedCodes: ['N']),
        Doctor(id: 'doc-days', name: 'Dr Days', targetShifts: 12),
        Doctor(id: 'doc-any', name: 'Dr Any', targetShifts: 12),
      ],
    );

Map<String, Set<String>> _codesByDoctor(MonthSchedule month) {
  final out = <String, Set<String>>{};
  for (final slots in month.days.values) {
    for (final slot in slots) {
      final id = slot.doctorId;
      if (id == null) continue;
      (out[id] ??= <String>{}).add(slot.code);
    }
  }
  return out;
}

void main() {
  test('rule 24: a restriction on one doctor\'s row stays on his row', () {
    final month = RosterEngine(_department(), seed: 24).generate(2027, 5);
    final byDoctor = _codesByDoctor(month);
    final restricted = byDoctor['doc-nights'] ?? <String>{};
    expect(restricted.difference({'N'}), isEmpty,
        reason: 'Dr Nights is allowed N only, so his row must hold no other code');
    final others = <String>{
      for (final id in ['doc-days', 'doc-any']) ...?byDoctor[id],
    };
    expect(others.difference({'N'}), isNotEmpty,
        reason: 'the restriction is his row, not the department: the others must still take day shifts');
  });
}
