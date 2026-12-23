// Rule 43: blocks are gathered by family, not by code. A family is the part of
// the day a shift occupies, derived from the code's own start and end, so
// morning codes gather with morning codes and evening and night codes with each
// other, and the same names can fall into different families when the codes run
// at different lengths.
//
// This is the instrument rules 12 and 44 will lean on, so it is asserted on its
// own first, against a table of families written by hand rather than against the
// engine's own arithmetic. The table is the point: 'AM' and 'AM2' are obviously
// one family whatever their names and whatever their lengths, and 'PM' is
// obviously the other. If the derivation is wrong, the switch counts below are
// wrong and everything built on them is worthless.
//
// The switch count comes from the report's per-doctor analysis, keyed by name,
// because the derivation itself is private to the engine - so this test holds it
// to the answer rather than reading its rule back to itself.
//
// Written 22 December 2026 by the rules warden on branch warden/import-screens.
// NOT RUN: no Dart or Flutter toolchain in that lane; the probe runs it.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

/// The families, written by hand. Two morning codes with different names and
/// different lengths, and two evening codes the same way - so a derivation that
/// grouped by name, or by nothing at all, would give a different answer.
const Map<String, String> handFamilies = {
  'AM': 'morning',
  'AM2': 'morning',
  'PM': 'evening',
  'PM2': 'evening',
};

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-family',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {
        1: ['AM', 'AM2', 'PM', 'PM2'],
        2: ['AM', 'AM2', 'PM', 'PM2'],
        3: ['AM', 'AM2', 'PM', 'PM2'],
        4: ['AM', 'AM2', 'PM', 'PM2'],
        5: ['AM', 'AM2', 'PM', 'PM2'],
        6: ['AM', 'AM2', 'PM', 'PM2'],
        7: ['AM', 'AM2', 'PM', 'PM2'],
      },
      shiftCodes: [
        ShiftCode(code: 'AM', startMin: 8 * 60, endMin: 14 * 60, label: 'Early'),
        ShiftCode(
            code: 'AM2',
            startMin: 9 * 60,
            endMin: 15 * 60,
            label: 'Late morning'),
        ShiftCode(
            code: 'PM', startMin: 16 * 60, endMin: 22 * 60, label: 'Late'),
        ShiftCode(
            code: 'PM2', startMin: 17 * 60, endMin: 23 * 60, label: 'Late two'),
      ],
      doctors: [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
        Doctor(id: 'doc-three', name: 'Dr Three', targetShifts: 14),
        Doctor(id: 'doc-four', name: 'Dr Four', targetShifts: 14),
      ],
    );

/// The families of one doctor's month, in date order, from the grid itself and
/// the hand table - not from the engine's derivation.
List<String> _hisFamilies(MonthSchedule s, String doctorId) {
  final out = <String>[];
  final keys = s.days.keys.toList()..sort();
  for (final key in keys) {
    for (final slot in s.days[key]!) {
      if (slot.doctorId != doctorId) continue;
      final family = handFamilies[slot.code];
      if (family != null) out.add(family);
    }
  }
  return out;
}

int _switches(List<String> families) {
  var n = 0;
  for (var i = 1; i < families.length; i++) {
    if (families[i] != families[i - 1]) n++;
  }
  return n;
}

void main() {
  test('the hand table answers what the rule says it should', () {
    // Stated without the engine, so the expectation is knowledge rather than a
    // copy of the code: morning, morning, evening, evening has switched once.
    expect(_switches(['morning', 'morning', 'evening', 'evening']), 1);
    // Alternating has switched at every join.
    expect(_switches(['morning', 'evening', 'morning', 'evening']), 3);
    // Two morning codes of different names and lengths are one family.
    expect(handFamilies['AM'], handFamilies['AM2']);
    expect(handFamilies['PM'], handFamilies['PM2']);
    expect(handFamilies['AM'], isNot(handFamilies['PM']));
  });

  test('every doctor\'s switch count is the hand table\'s count', () {
    final config = _department();
    final schedule = RosterEngine(config, seed: 202702).generate(2027, 2);

    expect(schedule.report.analysis, isNotEmpty,
        reason: 'the per-doctor analysis is where a head reads the gathering, '
            'so it has to be there');

    for (final doctor in config.doctors) {
      final expected = _switches(_hisFamilies(schedule, doctor.id));
      final analysis = schedule.report.analysis[doctor.name];
      expect(analysis, isNotNull,
          reason: 'the analysis is keyed by the name a head reads');
      expect(analysis!.familySwitches, expected,
          reason: '${doctor.name}: the engine counts '
              '${analysis.familySwitches} family switches and the hand table '
              'counts $expected from the same grid - a derivation by code name, '
              'or by nothing, would not agree');
    }
  });

  test('a month of one family has no switches at all', () {
    // The floor of the derivation: with only morning codes in the department,
    // nobody can switch family however the month is arranged. If this is not
    // zero, the count is picking up something that is not a family.
    const single = DepartmentConfig(
      id: 'dept-one-family',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {
        1: ['AM'],
        2: ['AM'],
        3: ['AM'],
        4: ['AM'],
        5: ['AM'],
        6: ['AM'],
        7: ['AM'],
      },
      shiftCodes: [
        ShiftCode(code: 'AM', startMin: 8 * 60, endMin: 14 * 60, label: 'Early'),
      ],
      doctors: [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
      ],
    );
    final schedule = RosterEngine(single, seed: 202702).generate(2027, 2);
    for (final analysis in schedule.report.analysis.values) {
      expect(analysis.familySwitches, 0);
    }
  });
}
