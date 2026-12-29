// The 12-doctor department: every doctor exactly on his number, and each code
// still inside the panel's window.
//
// The todo's own case: after the map conversion the twelve-doctor department
// reported code:A by 2 and code:B by 2 while every doctor held his number
// exactly. Rule 36's second clause is per code - "the counts of each code are
// balanced across doctors within the window the panel sets" - so a month level
// on the numbers can still be off on the codes.
//
// rule36_code_spread_test holds this at four doctors. This holds the shape that
// failed: twelve doctors, sixty posts, five each, two codes.
//
// Written 29 December 2026 by the build lane on f1d2cd1.

import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _twelve() => DepartmentConfig(
      id: 'dept-twelve',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      // April 2027 has thirty days: two posts a day is sixty, and sixty over
      // twelve doctors is exactly five each. No surplus, no shortfall, so the
      // numbers clause has nothing to hide behind.
      weekendDays: const [5],
      coverage: {
        for (var d = 1; d <= 7; d++) d: const ['A', 'B'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, label: 'Day'),
        ShiftCode(code: 'B', startMin: 15 * 60, endMin: 23 * 60, label: 'Late'),
      ],
      doctors: [
        for (var i = 1; i <= 12; i++)
          Doctor(id: 'doc-$i', name: 'Dr $i', targetShifts: 5),
      ],
      confirmedSteps: const {'hospital', 'codes', 'cover', 'limits', 'doctors'},
    );

void main() {
  test('twelve doctors, five each, and each code inside the window', () {
    final config = _twelve();
    final schedule = RosterEngine(config, seed: 202704).generate(2027, 4);
    final tolerance = config.rules.fairnessTolerance;

    // His number, per doctor, exactly.
    final counts = <String, int>{for (final d in config.doctors) d.id: 0};
    final perCode = <String, Map<String, int>>{
      'A': {for (final d in config.doctors) d.id: 0},
      'B': {for (final d in config.doctors) d.id: 0},
    };
    for (final slots in schedule.days.values) {
      for (final slot in slots) {
        final id = slot.doctorId;
        if (id == null) continue;
        counts[id] = (counts[id] ?? 0) + 1;
        final row = perCode[slot.code];
        if (row != null) row[id] = (row[id] ?? 0) + 1;
      }
    }

    final offNumber = {
      for (final d in config.doctors)
        if ((counts[d.id] ?? 0) != 5) d.id: counts[d.id]
    };
    expect(offNumber, isEmpty,
        reason: 'the premise of this test is that every doctor is on his '
            'number: $offNumber');

    // The clause, code by code, with the numbers in the failure so the sentence
    // can name the code, the difference and the department.
    final spreads = <String, int>{};
    for (final entry in perCode.entries) {
      final values = entry.value.values.toList();
      spreads[entry.key] =
          values.reduce((a, b) => a > b ? a : b) -
              values.reduce((a, b) => a < b ? a : b);
    }
    final outside = {
      for (final e in spreads.entries)
        if (e.value > tolerance) e.key: e.value
    };
    expect(outside, isEmpty,
        reason: 'rule 36: each code balanced within the window ($tolerance) in '
            'the twelve-doctor department, while every doctor holds five. '
            'Spread per code: $spreads. Outside the window: $outside');
  });
}
