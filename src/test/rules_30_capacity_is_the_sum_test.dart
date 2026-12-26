// Rule 30: capacity is the sum of the numbers each doctor must achieve.
// C = sum of n(d) over every doctor in the month, where n(d) is the number typed
// for him on the shifts-this-month page - the number he must achieve, not a
// separate maximum. n(d) is a count of shifts, so a longer shift gives a smaller
// number for the same coverage; the app never derives it from a fixed shift
// length.
//
// The assertion that fails if capacity were derived from hours: the same cover
// and the same numbers with a longer shift must give the same capacity. A
// capacity worked out from hours would double when the shifts double in length,
// and a month would then think it could carry twice as much as it can.
//
// Written 22 December 2026 by the rules warden on branch warden/import-screens.
// NOT RUN: no Dart or Flutter toolchain in that lane; the probe runs it.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

/// The same department twice: one post a day, the same two doctors, and the only
/// difference is how long the shift runs.
DepartmentConfig _department({required int lengthHours}) => DepartmentConfig(
      id: 'dept-capacity',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: const {
        1: ['A'],
        2: ['A'],
        3: ['A'],
        4: ['A'],
        5: ['A'],
        6: ['A'],
        7: ['A'],
      },
      shiftCodes: [
        ShiftCode(
            code: 'A',
            startMin: 7 * 60,
            endMin: (7 + lengthHours) * 60,
            label: 'Day'),
      ],
      doctors: const [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 10),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 12),
      ],
    );

void main() {
  test('capacity is the sum of the numbers, nothing else', () {
    final schedule =
        RosterEngine(_department(lengthHours: 8), seed: 202702).generate(2027, 2);

    expect(schedule.report.targets['doc-one'], 10);
    expect(schedule.report.targets['doc-two'], 12);
    expect(schedule.report.capacity, 22,
        reason: '10 and 12 is 22: the numbers he typed, added up');
  });

  test('a longer shift does not raise capacity', () {
    // Twelve hours instead of eight, and the numbers he typed are the same.
    final short =
        RosterEngine(_department(lengthHours: 8), seed: 202702).generate(2027, 2);
    final long =
        RosterEngine(_department(lengthHours: 12), seed: 202702).generate(2027, 2);

    expect(long.report.capacity, short.report.capacity,
        reason: 'n(d) is a count of shifts, so the length of a shift changes the '
            'hours behind the number and not the number');
    expect(long.report.capacity, 22);

    // And the cover is unchanged, so the two months are asked to carry the same
    // amount of work: what changed is only the hours in it.
    expect(long.report.baseRequirement, short.report.baseRequirement);
    expect(long.report.baseRequirement, 28,
        reason: 'February has 28 days and one post a day, at either length');
  });
}
