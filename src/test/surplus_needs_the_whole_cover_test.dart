// Rule 33, line 113: «التغطية الأساسية شرط مسبق مش مرحلة توزيع. لو مش متغطية
// يبقى مفيش فايض أصلاً.» - and his ruling of 28 December 2026: «اكيد علي الشهر
// و اليوم علي الاتنين يعني ما ينفعش تقول في فايض في الشهر و في يوم ناقص شفت
// اساسي» - the cover is a precondition of the month, and a day short of a core
// shift makes the month short of it.
//
// The engine read the precondition per day: a day whose own cover was whole took
// its surplus while another day stood open. This month asks for three posts on
// Monday and has two doctors, so one Monday post can never be held: under the
// month reading it carries no surplus at all, and the report says how many days
// are open and how much surplus was refused.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _impossibleMonday() => DepartmentConfig(
      id: 'dept-month-cover',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: const {
        1: ['A', 'A', 'B*'],
        2: ['A'], 3: ['A'], 4: ['A'], 5: ['A'], 6: ['A'], 7: ['A'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, label: 'Day', distributable: true),
        ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, label: 'Late', night: true, distributable: true),
      ],
      doctors: const [
        Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 20),
        Doctor(id: 'doc-beta', name: 'Dr Beta', targetShifts: 20),
      ],
    );

void main() {
  test('a month with one open cover post carries no surplus, and says why', () {
    final schedule = RosterEngine(_impossibleMonday(), seed: 202702).generate(2027, 2);

    expect(schedule.report.surplus, 4,
        reason: 'the arithmetic still has 40 of capacity over 36 of cover');
    expect(schedule.report.surplusPlaced, 0,
        reason: 'the cover is not whole, so there is no surplus to place');

    final note = schedule.report.notes
        .where((n) => n.code == 'surplusBlockedByCover')
        .toList();
    expect(note, hasLength(1));
    expect(note.single.params['days'], 4,
        reason: 'February 2027 has four Mondays, and every one of them is short '
            'a post');
    expect(note.single.params['surplus'], 4);

    // And the month never claims it distributed a surplus it did not have.
    expect(schedule.report.notes.where((n) => n.code == 'surplusPlaced'), isEmpty);
  });
}
