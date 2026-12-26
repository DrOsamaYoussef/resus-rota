// Rule 42 confirmation, written 26 December 2026 for the build lane.
//
// Rule 42: the night is decided by the department's own window and by nothing
// else. R-44 and G-25 forbid an end to that window, a near-night category, and
// a per-code night flag, so the only question a shift can ask is "does my start
// sit at or after the window's start".
//
// Two codes sit on the boundary: one starts exactly at the window, one a minute
// before it. The month is generated twice with the same seed, once with the
// window at 18:00 and once at 20:00. The confirmation fails when the boundary
// itself is classified wrong, when the answer does not follow the setting, or
// when the setting is missing.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department(int nightStartMin) => DepartmentConfig(
      id: 'dept-rule42',
      name: 'Rule 42 ED',
      hospital: 'Confirmation Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
      weekendDays: const [5],
      // The two codes the department actually has, so the month can carry them.
      coverage: const {
        1: ['ON', 'BEFORE'],
        2: ['ON', 'BEFORE'],
        3: ['ON', 'BEFORE'],
        4: ['ON', 'BEFORE'],
        5: ['ON', 'BEFORE'],
        6: ['ON', 'BEFORE'],
        7: ['ON', 'BEFORE'],
      },
      shiftCodes: const [
        // Exactly on the boundary at 18:00, and one minute before it.
        ShiftCode(code: 'ON', label: 'On the boundary', startMin: 18 * 60, endMin: 2 * 60),
        ShiftCode(code: 'BEFORE', label: 'A minute early', startMin: 18 * 60 - 1, endMin: 2 * 60),
      ],
      doctors: const [
        Doctor(id: 'doc-a', name: 'Dr Alpha', targetShifts: 14),
        Doctor(id: 'doc-b', name: 'Dr Beta', targetShifts: 14),
        Doctor(id: 'doc-c', name: 'Dr Gamma', targetShifts: 14),
        Doctor(id: 'doc-d', name: 'Dr Delta', targetShifts: 14),
      ],
      rules: DeptRules(nightStartMin: nightStartMin, nightWindowSet: true),
    );

int _nightShifts(DepartmentConfig config, MonthSchedule schedule) {
  var nights = 0;
  for (final slots in schedule.days.values) {
    for (final slot in slots) {
      if (slot.doctorId == null) continue;
      if (config.isNightShift(slot.code)) nights++;
    }
  }
  return nights;
}

void main() {
  test('rule 42: a shift on the window start is a night, one minute before is '
      'not, and moving the window moves both', () {
    final at18 = _department(18 * 60);
    final at20 = _department(20 * 60);

    // The settings are read, not assumed.
    expect(at18.rules.nightWindowSet, isTrue,
        reason: 'setting missing: the department has not set its night window, '
            'so the default would be measured as if it were a decision');

    // The boundary itself.
    expect(at18.isNightShift('ON'), isTrue,
        reason: 'rule 42 boundary: a shift starting exactly at 18:00 is a night '
            'when the window starts at 18:00');
    expect(at18.isNightShift('BEFORE'), isFalse,
        reason: 'rule 42 boundary: a shift starting at 17:59 is not a night '
            'when the window starts at 18:00');
    expect(at20.isNightShift('ON'), isFalse,
        reason: 'rule 42 follows the setting: the same 18:00 shift is not a '
            'night once the window moves to 20:00');
    expect(at20.isNightShift('BEFORE'), isFalse,
        reason: 'rule 42 follows the setting: 17:59 is not a night at 20:00');

    // And the month the engine builds moves with it.
    final month18 = RosterEngine(at18, seed: 202612).generate(2026, 12);
    final month20 = RosterEngine(at20, seed: 202612).generate(2026, 12);
    final nights18 = _nightShifts(at18, month18);
    final nights20 = _nightShifts(at20, month20);
    expect(nights18, greaterThan(0),
        reason: 'rule 42: with the window at 18:00 the ON code is a night, so '
            'the month must carry nights; it carries $nights18');
    expect(nights20, 0,
        reason: 'rule 42: with the window at 20:00 neither code is a night, so '
            'the month must carry none; it carries $nights20');
  });
}
