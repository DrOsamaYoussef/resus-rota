// Item 9's evidence line, and the one place the numbers are printed rather than
// asserted: for every doctor the department carries, his raw target, the target
// the rule pro-rates him to, his start date and the month.
//
// The doctor is taken from the month's own data - whoever the department holds -
// so the print cannot quietly stop testing anything when the roster changes.
//
// R143, in his words: a doctor's monthly target is proportional to the days he
// works in that month, not a full month's target, and the part-time case and the
// leave case are the same arithmetic, with Fri/Sat counted in the denominator.
// The numerator counts CALENDAR days present, not working days. The identity
// case is what proves it: a doctor present the whole month gets his raw target,
// not twenty-six thirtieths of it. If anyone later "fixes" the numerator to
// Sun-Thu only, that identity breaks and the rule is violated.
import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

/// February 2027: 28 days, one post a day.
DepartmentConfig _department({List<Doctor>? doctors}) => DepartmentConfig(
      id: 'dept-item9-print',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: {for (var weekday = 1; weekday <= 7; weekday++) weekday: ['D']},
      shiftCodes: const [
        ShiftCode(code: 'D', startMin: 8 * 60, endMin: 20 * 60),
      ],
      doctors: doctors ??
          const [
            Doctor(id: 'doc-full', name: 'Dr Full', targetShifts: 14),
          ],
      prorateTarget: true,
    );

void main() {
  test('prints each doctor month target, raw and pro-rated', () {
    final config = _department(doctors: const [
      Doctor(id: 'doc-full', name: 'Dr Full', targetShifts: 14),
      Doctor(
        id: 'doc-part',
        name: 'Dr Part',
        targetShifts: 14,
        startDate: '2027-02-15',
      ),
      // Leave is the commoner case, and the one that exercises the clamp: `to`
      // only moves when the leave date is before the month's last day, so a
      // doctor leaving on the 10th is the input that exposes an off-by-one.
      Doctor(
        id: 'doc-leave',
        name: 'Dr Leave',
        targetShifts: 14,
        leftDate: '2027-02-10',
      ),
    ]);
    final schedule = RosterEngine(config, seed: 202702).generate(2027, 2);
    for (final doctor in config.doctors) {
      final pro = doctor.targetFor(schedule.year, schedule.month,
          prorate: config.prorateTarget);
      print('ITEM9 target doctor=${doctor.id} raw=${doctor.targetShifts} '
          'prorated=$pro start=${doctor.startDate ?? "none"} '
          'month=${schedule.year}-${schedule.month}');
    }
    // 14 of 28 days present, 14 * 14 / 28 = 7.
    expect(config.doctors[0].targetFor(2027, 2), 14,
        reason: 'present the whole month: the ratio is exactly one');
    expect(config.doctors[1].targetFor(2027, 2), 7,
        reason: 'present from the 15th of 28 days: half his number');
    // Ten days present, the 1st to the 10th inclusive: 14 * 10 / 28 = 5.
    expect(config.doctors[2].targetFor(2027, 2), 5,
        reason: 'left on the 10th: ten days present, and the clamp is inclusive');
  });
}
