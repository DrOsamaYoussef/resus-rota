// Rule 36 confirmation, written 26 December 2026 for the build lane.
//
// One confirmation per rule, named after the rule and the quantity it measures,
// whose failure prints the doctor, the code and the difference. Every expected
// value is computed from the department's own settings, never typed into the
// test: a number written in the test cannot notice the settings changing.
//
// Rule 36, as the warden states it: four doctors, two families, fourteen shifts
// each, a thirty-day month, one weekend day and one holiday. Then
//   1. count(shifts of d) == n(d) for every doctor;
//   2. spread(c) = max - min, for every code, at most fairness_window;
//   3. weekend-plus-holiday load, max - min, at most fairness_tolerance.
// It fails when a doctor is off his number, when a code is past the window,
// when the spread is wider than the tolerance - and when the setting itself is
// missing, because a test that falls back to a constant is the defect the
// setting exists to prevent.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-rule36',
      name: 'Rule 36 ED',
      hospital: 'Confirmation Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
      weekendDays: [5],
      holidays: ['2026-11-19'],
      // Fifty-six posts for fifty-six numbers: one A and one C on each of the
      // first twenty-eight days. A cover that asks for more than the numbers
      // would test the shortfall, not fairness.
      coverage: {
        1: ['A', 'C'],
        2: ['A', 'C'],
        3: ['A', 'C'],
        4: ['A', 'C'],
        5: ['A', 'C'],
        6: ['A', 'C'],
        7: ['A', 'C'],
      },
      shiftCodes: [
        ShiftCode(code: 'A', label: 'Morning', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'C', label: 'Night', startMin: 23 * 60, endMin: 7 * 60),
      ],
      doctors: [
        Doctor(id: 'doc-a', name: 'Dr Alpha', targetShifts: 14),
        Doctor(id: 'doc-b', name: 'Dr Beta', targetShifts: 14),
        Doctor(id: 'doc-c', name: 'Dr Gamma', targetShifts: 14),
        Doctor(id: 'doc-d', name: 'Dr Delta', targetShifts: 14),
      ],
    );

void main() {
  test('rule 36: four doctors hold their numbers, no code spreads past the '
      'window, and the weekend-and-holiday load stays inside the tolerance',
      () {
    final config = _department();
    final settings = config.rules.toJson();

    final tolerance = settings['fairnessTolerance'] as int?;
    final window = settings['fairnessWindow'] as int?;
    final missing = <String>[
      if (tolerance == null) 'fairnessTolerance',
      if (window == null) 'fairnessWindow',
    ];
    if (missing.isNotEmpty) {
      fail('setting missing: ${missing.join(', ')} is not in the department\'s '
          'rules, so rule 36 cannot be measured without typing a constant into '
          'the test');
    }

    final schedule = RosterEngine(config, seed: 202611).generate(2026, 11);

    final counts = <String, int>{};
    final perCode = <String, Map<String, int>>{};
    final heavy = <String, int>{};

    for (final entry in schedule.days.entries) {
      final date = DateTime.parse(entry.key);
      final isHeavy = config.weekendDays.contains(date.weekday) ||
          config.holidays.contains(entry.key);
      for (final slot in entry.value) {
        final id = slot.doctorId;
        if (id == null) continue;
        counts[id] = (counts[id] ?? 0) + 1;
        perCode.putIfAbsent(slot.code, () => {});
        perCode[slot.code]![id] = (perCode[slot.code]![id] ?? 0) + 1;
        if (isHeavy) heavy[id] = (heavy[id] ?? 0) + 1;
      }
    }

    for (final doctor in config.doctors) {
      final got = counts[doctor.id] ?? 0;
      expect(got, doctor.targetShifts,
          reason: 'rule 36 count: ${doctor.name} holds $got shifts, his number '
              'is ${doctor.targetShifts}, difference ${got - doctor.targetShifts}');
    }

    for (final code in config.shiftCodes.map((c) => c.code)) {
      final byDoctor = perCode[code] ?? const <String, int>{};
      final values = [
        for (final doctor in config.doctors) byDoctor[doctor.id] ?? 0,
      ];
      final top = values.reduce((a, b) => a > b ? a : b);
      final bottom = values.reduce((a, b) => a < b ? a : b);
      final holder = config.doctors[values.indexOf(top)];
      expect(top - bottom, lessThanOrEqualTo(window!),
          reason: 'rule 36 spread: code $code runs from $bottom to $top, '
              'spread ${top - bottom}, the window is $window; widest holder '
              '${holder.name}');
    }

    final heavyValues = [
      for (final doctor in config.doctors) heavy[doctor.id] ?? 0,
    ];
    final top = heavyValues.reduce((a, b) => a > b ? a : b);
    final bottom = heavyValues.reduce((a, b) => a < b ? a : b);
    expect(top - bottom, lessThanOrEqualTo(tolerance!),
        reason: 'rule 36 weekend and holiday: the load runs from $bottom to '
            '$top, spread ${top - bottom}, fairness_tolerance is $tolerance');
  });
}
