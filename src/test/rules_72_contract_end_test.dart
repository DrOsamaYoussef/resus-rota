// Rule 72: a doctor whose contract ends.
//
// 1) A doctor whose contract ends stays in the month he worked in, even for one
//    day, and the rest of that month's days are handled as an absence under
//    rule 67.
// 2) The months after it do not show him.
// 3) If he is contracted again, he re-enters the roster by the head of
//    department's hand.
//
// The two assertions here are items 1 and 2, because they are the two that can
// fail: a leaver who disappears from the month he worked is a month with a hole
// in it, and a leaver who is still drawn in later months is a rota that offers
// shifts to somebody who has gone. Item 3 is the head's hand and is a review,
// not a test.
//
// Written 22 December 2026 by the rules warden, against the tree at b8a7d91.
// NOT RUN: no Dart or Flutter toolchain in this lane; the probe runs it.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-leaver',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {
        1: ['A'],
        2: ['A'],
        3: ['A'],
        4: ['A'],
        5: ['A'],
        6: ['A'],
        7: ['A'],
      },
      shiftCodes: [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, label: 'Day', distributable: true),
      ],
      doctors: [
        Doctor(
          id: 'doc-leaver',
          name: 'Dr One',
          targetShifts: 10,
          leftDate: '2027-02-10',
        ),
        Doctor(id: 'doc-stays', name: 'Dr Two', targetShifts: 18),
      ],
    );

/// The days a doctor holds a shift, in date order.
List<String> _hisDays(MonthSchedule s, String doctorId) => [
      for (final key in s.orderedDates)
        if ((s.days[key] ?? const <Slot>[])
            .any((slot) => slot.doctorId == doctorId))
          key,
    ];

void main() {
  test('the month he left still holds him, and stops the day after', () {
    final schedule = RosterEngine(_department(), seed: 202702).generate(2027, 2);
    final his = _hisDays(schedule, 'doc-leaver');

    expect(his, isNotEmpty,
        reason: 'a doctor who worked part of the month stays in the month he '
            'worked: taking him out would leave a hole where he had been');

    for (final day in his) {
      expect(day.compareTo('2027-02-10'), lessThanOrEqualTo(0),
          reason: 'he is on $day, after the day his contract ended: the rest '
              'of the month is an absence under rule 67, not a shift');
    }

    // And the days after are not his, which is the other half of the same
    // sentence: the month is drawn without him from the eleventh.
    final after = [
      for (final key in schedule.orderedDates)
        if (key.compareTo('2027-02-10') > 0)
          if ((schedule.days[key] ?? const <Slot>[])
              .any((slot) => slot.doctorId == 'doc-leaver'))
            key,
    ];
    expect(after, isEmpty);
  });

  test('the months after it do not show him', () {
    final engine = RosterEngine(_department(), seed: 202703);
    final march = engine.generate(2027, 3);

    expect(_hisDays(march, 'doc-leaver'), isEmpty,
        reason: 'rule 72 item 2: a month that starts after his contract ended '
            'does not show him at all');
    expect(_hisDays(march, 'doc-stays'), isNotEmpty,
        reason: 'and the doctor who is still there is still rostered');
    expect(march.report.targets.containsKey('doc-leaver'), isFalse,
        reason: 'his number is not part of a month he is not in');
  });
}
