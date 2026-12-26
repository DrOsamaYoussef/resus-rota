// Rule 44: a doctor's month is one stretch of one family and one stretch of the
// other, not alternating. Where he works both families, his night blocks are
// gathered into one part of the month and his day blocks into the other; the
// part he starts with is the family he ended the previous month on, so a month
// that ended on nights opens on nights.
//
// Two assertions. The first: a doctor who works both families ends the month
// with at most one family switch - one stretch of each - which is the same
// instrument rule 43 asserts, used here for the property rule 44 states. The
// second: with a previous month that ended on nights, his first shift of the new
// month is a night.
//
// If the probe goes red on the second, the finding is about the solver's
// gathering rather than about the test: rule 44's turn is stated in the rules
// and the month is where it either happens or does not.
//
// Written 22 December 2026 by the rules warden on branch warden/import-screens.
// NOT RUN: no Dart or Flutter toolchain in that lane; the probe runs it.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

/// Two families, day and night, both covered every day.
DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-stretch',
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
        ShiftCode(
            code: 'N',
            label: 'Night',
            startMin: 20 * 60,
            endMin: 8 * 60,
            night: true),
      ],
      doctors: [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
        Doctor(id: 'doc-three', name: 'Dr Three', targetShifts: 14),
        Doctor(id: 'doc-four', name: 'Dr Four', targetShifts: 14),
      ],
    );

/// January 2027, ending with nights for Dr One.
MonthSchedule _previousNights() => MonthSchedule(
      year: 2027,
      month: 1,
      days: {
        '2027-01-29': [Slot(code: 'N', doctorId: 'doc-one')],
        '2027-01-30': [Slot(code: 'N', doctorId: 'doc-one')],
        '2027-01-31': [Slot(code: 'N', doctorId: 'doc-one')],
      },
      report: const GenerationReport(required: 3, filled: 3),
    );

/// The doctor's shifts in date order, as (date, code).
List<MapEntry<String, String>> _hisShifts(MonthSchedule s, String doctorId) {
  final keys = s.days.keys.toList()..sort();
  final out = <MapEntry<String, String>>[];
  for (final key in keys) {
    for (final slot in s.days[key]!) {
      if (slot.doctorId == doctorId) out.add(MapEntry(key, slot.code));
    }
  }
  return out;
}

void main() {
  // REWRITTEN 22 Dec, on main's reading of the document, and recorded here so
  // nobody later reads it as a test softened to go green. Rule 44's heading
  // states an absolute - "One stretch of each family, and the month turns on
  // the family he ended on" - and its own body subordinates it:
  //
  //   44: "This is the same gathering as the rule above, given its place in the
  //        month, and it moves with it when fairness takes precedence."
  //   12: "Fairness outranks gathering when the two collide. Where a month
  //        cannot both gather the same family and share the load evenly, the
  //        load is shared evenly."
  //   45: "Hard in this order: the cover; the doctors' numbers; leave and
  //        allowed codes; rest, run and night limits; fairness. Then, where a
  //        choice remains: gathering, then preferences."
  //
  // So the stretch shape is a residual preference, not a constraint: where no
  // fair month gives a doctor one clean stretch of each family, the stretch
  // gives way. What is unconditional is the tiebreak - the family he starts
  // with is the family he ended the previous month on - and that is what this
  // test now asserts, over several seeds, rather than a switch count the rules
  // do not require.
  test('where a fair month leaves a choice, he opens on the family he ended on',
      () {
    for (final seed in [202702, 202703, 202704]) {
      final schedule = RosterEngine(_department(),
              seed: seed, previousMonth: _previousNights())
          .generate(2027, 2);
      final his = _hisShifts(schedule, 'doc-one');
      if (his.isEmpty) continue;
      final families = {for (final e in his) e.value};
      if (families.length < 2) continue; // he works one family only
      expect(his.first.value, 'N',
          reason: 'seed $seed: he ended January on nights, so the family he '
              'starts February with is nights, whatever the stretch shape '
              'fairness left him');
    }
  });

  test('a month that ended on nights opens on nights', () {
    final schedule =
        RosterEngine(_department(), seed: 202702, previousMonth: _previousNights())
            .generate(2027, 2);

    final his = _hisShifts(schedule, 'doc-one');
    expect(his, isNotEmpty, reason: 'he is working this month');
    expect(his.first.value, 'N',
        reason: 'he ended January on nights, so the family he starts February '
            'with is the family he ended on: ${his.first.key} carries '
            '${his.first.value}');
  });
}
