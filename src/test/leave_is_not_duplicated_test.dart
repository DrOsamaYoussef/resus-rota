// His instruction of 28 December 2026: a leave is replaced, never added, and two
// identical entries are not allowed - on the department and in a month's own
// absences.
//
// The backup he sent carried the same range twice on the department and three
// times in the settings history, because the leave editor appended on every
// save. A leave entered three times is one leave, and the month must read it
// once.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

void main() {
  test('the same range saved three times stays one entry', () {
    var leave = const <LeaveRange>[];
    const range = LeaveRange(from: '2026-12-26', to: '2027-01-17', type: 'annual');
    for (var i = 0; i < 3; i++) {
      leave = withLeaveRange(leave, range);
    }
    expect(leave.length, 1,
        reason: 'three saves of one range are one range: $leave');
    expect(leave.single.from, '2026-12-26');
    expect(leave.single.to, '2027-01-17');
  });

  test('a different range is kept beside it', () {
    var leave = const <LeaveRange>[];
    leave = withLeaveRange(
        leave, const LeaveRange(from: '2026-12-26', to: '2027-01-17'));
    leave = withLeaveRange(
        leave, const LeaveRange(from: '2027-02-02', to: '2027-02-04'));
    expect(leave.length, 2, reason: 'two different ranges are two ranges');
  });

  test('a month handed the same absence twice records it once', () {
    const twice = [
      MonthAbsence(doctorId: 'doc-one', from: '2026-12-10', to: '2026-12-14'),
      MonthAbsence(doctorId: 'doc-one', from: '2026-12-10', to: '2026-12-14'),
    ];
    expect(withoutDuplicateAbsences(twice).length, 1);
    expect(withoutDuplicateAbsences(const <MonthAbsence>[]), isEmpty);

    const config = DepartmentConfig(
      id: 'dept-leave',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {1: ['A'], 2: ['A'], 3: ['A'], 4: ['A'], 5: ['A'], 6: ['A'], 7: ['A']},
      shiftCodes: [
        ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
      ],
      doctors: [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 8),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 8),
      ],
    );
    final month = RosterEngine(config, seed: 4, absences: twice)
        .generate(2026, 12);
    final records = month.terms.absences
        .where((a) => a.doctorId == 'doc-one')
        .toList();
    expect(records.length, 1,
        reason: 'the month carries one record for one absence, not two');
  });
}
