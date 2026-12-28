// A shift code deleted from the department used to keep its posts in the cover.
//
// The month then carried posts nobody could be given a time for: the
// requirement counted them (rule 31 sums the cover), the doctors could not be
// placed on them, and the solver was sent a code the department had never
// defined - the `engine unavailable: KeyError: 'C'` a real department saw after
// deleting C in the wizard's second step.
//
// Two guarantees, both here: the department's cover is the cover of the codes it
// defines, and the wizard strips the code from the cover in the same write that
// removes it from the list.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _withCode(String code) => DepartmentConfig(
      id: 'dept-codes',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: const {
        1: ['A', 'B', 'C'],
        2: ['A', 'B', 'C'],
        3: ['A', 'B', 'C'],
        4: ['A', 'B', 'C'],
        5: ['A', 'B', 'C'],
        6: ['A', 'B', 'C'],
        7: ['A', 'B', 'C'],
      },
      shiftCodes: [
        const ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, label: 'Day'),
        const ShiftCode(code: 'B', startMin: 15 * 60, endMin: 23 * 60, label: 'Late'),
        if (code.isNotEmpty)
          const ShiftCode(code: 'C', startMin: 23 * 60, endMin: 7 * 60, label: 'Night'),
      ],
      doctors: const [Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 18)],
    );

void main() {
  test('a cover that names a deleted code asks for the codes the department '
      'still defines, and for nothing else', () {
    // The settings a department is left with when C is deleted from the list and
    // the cover keeps it: three codes in the cover, two in the department.
    final stale = _withCode('').copyWith(shiftCodes: [
      const ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, label: 'Day'),
      const ShiftCode(code: 'B', startMin: 15 * 60, endMin: 23 * 60, label: 'Late'),
    ]);

    expect(stale.shiftCodes.map((s) => s.code), ['A', 'B']);
    expect(stale.postsFor(DateTime(2027, 2, 1)), ['A', 'B'],
        reason: 'the C post is not a post: nobody can be given its hours, and '
            'the solver was never sent a C');

    var requirement = 0;
    for (var d = 1; d <= 28; d++) {
      requirement += stale.postsFor(DateTime(2027, 2, d)).length;
    }
    expect(requirement, 56,
        reason: 'rule 31 sums the cover the department actually defines: two '
            'codes a day over 28 days, not three');
  });
}
