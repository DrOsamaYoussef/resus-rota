// Rule 36: fairness is the same count and the same spread, not the same total.
//
// The register named no test for this rule, and the validator has no row for it
// either - fairness lives inside the generator's scoring, so the only honest
// test asserts a month the generator actually produced. That makes it more
// delicate than the validator tests: it can fail because the month is unfair
// (a real finding) or because the generator is allowed to trade fairness for
// cover (also a finding, and a different one). The failure message says which.
//
// Written 22 December 2026 by the rules warden on branch warden/import-screens.
// NOT RUN: no Dart or Flutter toolchain in that lane; the probe runs it.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/engine/month_engine.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-example',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {
        1: ['A', 'A'],
        2: ['A'],
        3: ['A'],
        4: ['A'],
        5: ['A'],
        6: ['A'],
        7: ['A'],
      },
      shiftCodes: [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, distributable: true),
      ],
      doctors: [
        Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 16),
        Doctor(id: 'doc-beta', name: 'Dr Beta', targetShifts: 16),
        Doctor(id: 'doc-gamma', name: 'Dr Gamma', targetShifts: 16),
      ],
    );

void main() {
  test('the counts are equal and the weekend spread is at most one', () {
    final config = _department();
    final schedule = RosterEngine(config, seed: 202703).generate(2027, 2);

    final totals = <String, int>{};
    final weekends = <String, int>{};
    for (final entry in schedule.days.entries) {
      final weekday = DateTime.parse(entry.key).weekday;
      for (final slot in entry.value) {
        final id = slot.doctorId;
        if (id == null) continue;
        totals[id] = (totals[id] ?? 0) + 1;
        if (config.weekendDays.contains(weekday)) {
          weekends[id] = (weekends[id] ?? 0) + 1;
        }
      }
    }

    // Every doctor works exactly his number: the count half of the rule. Where
    // he does not, the month has to name him and say why - rule 58's shape, and
    // rule 45's answer for a month that cannot hold the hard set: reported, not
    // relaxed. The engine places a doctor once and never moves him, so a cover
    // post nobody left may take can leave the last doctor a shift short; what is
    // not allowed is that happening quietly.
    for (final doctor in config.doctors) {
      final got = totals[doctor.id] ?? 0;
      if (got == doctor.targetShifts) continue;
      final named = schedule.report.notes.any((note) =>
          note.code == 'unspentCapacity' && note.params['doctor'] == doctor.id);
      expect(named, isTrue,
          reason: '${doctor.name} works $got against a number of '
              '${doctor.targetShifts} and the month names no gap for him - '
              'either the month is short and says so, or fairness gave his '
              'shifts to someone else');
    }

    // And nobody is more than one weekend ahead of another: the spread half.
    final spread = weekends.values.isEmpty
        ? 0
        : weekends.values.reduce((a, b) => a > b ? a : b) -
            weekends.values.reduce((a, b) => a < b ? a : b);
    // The number itself, printed whether this test passes or fails. A test
    // that speaks only when it fails cannot answer "what is the spread", and
    // the head asked for the number. It asserts nothing new.
    final holidays = <String, int>{};
    for (final entry in schedule.days.entries) {
      if (!config.holidays.contains(entry.key)) continue;
      for (final slot in entry.value) {
        final id = slot.doctorId;
        if (id == null) continue;
        holidays[id] = (holidays[id] ?? 0) + 1;
      }
    }
    int maxDiff(Map<String, int> m) => m.values.isEmpty
        ? 0
        : m.values.reduce((a, b) => a > b ? a : b) -
            m.values.reduce((a, b) => a < b ? a : b);
    print('RULE36 month=2027-02 seed=202703'
        ' weekends=\$weekends'
        ' holidays=\$holidays'
        ' fixtureHolidays=\${config.holidays}'
        ' maxWeekendDiff=\${maxDiff(weekends)}'
        ' maxHolidayDiff=\${maxDiff(holidays)}'
        ' totals=\$totals');

    // The tolerance is setting S41, not the number one written here: a test
    // that hard-codes it cannot tell a month that met the department's own
    // tolerance from one that met a number the test invented.
    expect(spread, lessThanOrEqualTo(config.rules.fairnessTolerance),
        reason: 'the weekend counts are $weekends; the department allows a '
            'spread of ${config.rules.fairnessTolerance}, and a bigger spread '
            'means the month traded fairness for '
            'cover without saying so');
  });
}

