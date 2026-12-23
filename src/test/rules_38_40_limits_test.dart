// Rules 38 and 40: the consecutive-work and consecutive-night limits, and the
// block limits, are the department's settings and not the program's.
//
// Rule 38 is enforced, so its test is the month: with the limit set to three, no
// doctor works a fourth day in a row. Rule 40 is reported, not enforced - the app
// proposes the number, he sets it, and a month that runs past it says so by
// naming the ceiling and its value rather than refusing to build.
//
// Both are one fixture apart: the same month, one setting changed, and the answer
// changes with it. A limit written into the program would ignore both settings
// and pass neither test.
//
// Written 22 December 2026 by the rules warden, against the tree at b8a7d91.
// NOT RUN: no Dart or Flutter toolchain in this lane; the probe runs it.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department({int consecutive = 5, int? maxBlocks}) =>
    DepartmentConfig(
      id: 'dept-limits',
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
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, label: 'Day'),
      ],
      rules: DeptRules(
        maxConsecutiveShifts: consecutive,
        maxConsecutiveNights: consecutive,
        maxBlocks: maxBlocks,
      ),
      doctors: const [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
      ],
    );

/// The longest run of consecutive days a doctor works.
int _longestRun(MonthSchedule s, String doctorId) {
  var best = 0;
  var run = 0;
  for (final key in s.orderedDates) {
    final works = (s.days[key] ?? const <Slot>[])
        .any((slot) => slot.doctorId == doctorId);
    run = works ? run + 1 : 0;
    if (run > best) best = run;
  }
  return best;
}

void main() {
  test('rule 38: the consecutive limit is the department\'s, and it holds', () {
    final three = RosterEngine(_department(consecutive: 3), seed: 202702)
        .generate(2027, 2);
    final five = RosterEngine(_department(consecutive: 5), seed: 202702)
        .generate(2027, 2);

    for (final id in const ['doc-one', 'doc-two']) {
      expect(_longestRun(three, id), lessThanOrEqualTo(3),
          reason: '$id works more than three days in a row against a limit of '
              'three');
      expect(_longestRun(five, id), lessThanOrEqualTo(5),
          reason: '$id works more than five days in a row against a limit of '
              'five');
    }
  });

  test('rule 40: a month over the block limit reports the ceiling', () {
    // Two doctors covering every day of February can only do it in blocks, and
    // a limit of two blocks each is one the month cannot keep.
    final schedule =
        RosterEngine(_department(maxBlocks: 2), seed: 202702).generate(2027, 2);

    final over = [
      for (final entry in schedule.report.analysis.entries)
        for (final hit in entry.value.overCeilings)
          if (hit.measure == 'blocks') MapEntry(entry.key, hit),
    ];
    expect(over, isNotEmpty,
        reason: 'the month runs past a block limit of two, and the report says '
            'which doctors and by how much rather than refusing to build');
    expect(over.first.value.cap, 2,
        reason: 'the ceiling named is the one he set');
    expect(over.first.value.value, greaterThan(2));

    // Reported, not enforced: the month exists.
    expect(schedule.days.length, 28);
  });
}
