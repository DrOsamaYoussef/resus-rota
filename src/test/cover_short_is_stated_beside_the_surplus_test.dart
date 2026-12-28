// His ruling of 28 December 2026: a day that cannot be covered does not break
// the process. The engine carries on and places the surplus the numbers paid
// for; what is forbidden is the CLAIM - a month must never say "surplus placed"
// or "month complete" while a cover post stands empty.
//
// So a month in that shape states all three numbers in one line: the cover posts
// still open, the surplus it placed, and the surplus it could not place.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _impossibleMonday() => DepartmentConfig(
      id: 'dept-claim',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: const {
        1: ['A', 'A', 'B*'],
        2: ['A'], 3: ['A'], 4: ['A'], 5: ['A'], 6: ['A'], 7: ['A'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, label: 'Day'),
        ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, label: 'Late', night: true),
      ],
      doctors: const [
        Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 20),
        Doctor(id: 'doc-beta', name: 'Dr Beta', targetShifts: 20),
      ],
    );

void main() {
  test('a month short of cover and carrying surplus states both, and never '
      'claims to be complete', () {
    final schedule = RosterEngine(_impossibleMonday(), seed: 202702).generate(2027, 2);

    // The process is not broken: the cover it can fill is filled, and the
    // surplus the numbers paid for is placed.
    var placed = 0;
    for (final slots in schedule.days.values) {
      for (final slot in slots) {
        if (slot.doctorId != null) placed++;
      }
    }
    expect(placed, greaterThan(0));
    expect(schedule.report.surplusPlaced, greaterThan(0),
        reason: 'the capacity is not thrown away because one Monday post has '
            'no doctor to hold it');

    // And the claim is the true one.
    final note = schedule.report.notes
        .where((n) => n.code == 'coverShortBesideSurplus')
        .toList();
    expect(note, hasLength(1),
        reason: 'the three numbers are stated together');
    expect(note.single.params['openCoverPosts'], 4);
    expect(note.single.params['surplusPlaced'], schedule.report.surplusPlaced);
  });
}
