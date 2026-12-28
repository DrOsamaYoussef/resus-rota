// Rule 33 item 4: "مفيش حد أقصى لعدد الشفتات الزيادة في اليوم، بشرط إن التوزيع
// يفضل عادل" - there is no per-day maximum on the surplus posts, only the
// fairness tolerance of item 5.
//
// The defect this file pins: the fallback pass remembered each (day, code) pair
// it had just used and skipped it for ever, so a day could take one surplus post
// and never a second. A month with capacity for 51 extras stopped at 31 - one
// per day - left every doctor under his number, and still reported the rest of
// the surplus as unplaced beside a complete cover.
//
// Measured on the old pass at eight doctors: 124 of 144 posts placed, 31 of 51
// extras, all eight doctors at 15-16 of 18. After: 144 of 144, 51 of 51, every
// doctor at exactly 18.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department(int doctors) => DepartmentConfig(
      id: 'dept-surplus-cap',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: const {
        1: ['A', 'B', 'C'], 2: ['A', 'B', 'C'], 3: ['A', 'B', 'C'],
        4: ['A', 'B', 'C'], 5: ['A', 'B', 'C'], 6: ['A', 'B', 'C'],
        7: ['A', 'B', 'C'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, label: 'Day', distributable: true),
        ShiftCode(code: 'B', startMin: 15 * 60, endMin: 23 * 60, label: 'Late', distributable: true),
        ShiftCode(code: 'C', startMin: 23 * 60, endMin: 7 * 60, label: 'Night', distributable: true),
      ],
      doctors: [
        for (var i = 0; i < doctors; i++)
          Doctor(id: 'doc-${i + 1}', name: 'Dr ${i + 1}', targetShifts: 18),
      ],
    );

void main() {
  test('a month with capacity above the cover places all of it, and every '
      'doctor reaches his number', () {
    const doctors = 8;
    final schedule = RosterEngine(_department(doctors), seed: 7).generate(2027, 1);

    final per = <String, int>{};
    var placed = 0;
    for (final entry in schedule.days.entries) {
      for (final slot in entry.value) {
        if (slot.doctorId == null) continue;
        placed++;
        per[slot.doctorId!] = (per[slot.doctorId!] ?? 0) + 1;
      }
    }

    expect(placed, doctors * 18,
        reason: 'the month size is the capacity (rule 32): 144 posts for eight '
            'doctors at eighteen, cover and surplus together');
    expect(schedule.report.surplusUnplaced, 0,
        reason: 'nothing is left of the surplus when every doctor still owes '
            'a shift');
    for (var i = 1; i <= doctors; i++) {
      expect(per['doc-$i'], 18,
          reason: 'rule 33 item 6: every doctor closes his number');
    }
  });
}
