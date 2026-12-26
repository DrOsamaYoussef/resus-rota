// Rule 39: days off come in blocks, and a cap that is reported. Days off gather
// rather than falling as single days between blocks; a block of three days or
// more owes two days off, a shorter block owes one, and the days off in a row
// are capped at five. The debt and the cap are reported, not enforced: a month
// is told how far it is from them and by which doctor, and it is not refused for
// them.
//
// Two assertions, and the second is the rule's sharp edge. The first: the
// per-doctor analysis carries the debt, the days off taken and the longest run.
// The second: a doctor away for seven days in a row - two over the cap - still
// gets a month, and the report says which ceiling he is over and by how much.
// A month that refused him would be the rule turned into a gate, which the rule
// says it is not.
//
// Written 22 December 2026 by the rules warden on branch warden/import-screens.
// NOT RUN: no Dart or Flutter toolchain in that lane; the probe runs it.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department({List<Doctor>? doctors}) => DepartmentConfig(
      id: 'dept-daysoff',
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
      rules: const DeptRules(maxDaysOffInRow: 5),
      doctors: doctors ??
          const [
            Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
            Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
          ],
    );

void main() {
  test('every doctor\'s debt, days off taken and longest run are reported', () {
    final schedule = RosterEngine(_department(), seed: 202702).generate(2027, 2);

    expect(schedule.report.analysis, isNotEmpty);
    for (final entry in schedule.report.analysis.entries) {
      final a = entry.value;
      expect(a.daysOffOwed, greaterThanOrEqualTo(0),
          reason: '${entry.key}: the debt is a number on the report');
      expect(a.daysOffTaken, greaterThanOrEqualTo(0));
      expect(a.longestDaysOffRun, greaterThanOrEqualTo(0));
      expect(a.blocks, greaterThan(0),
          reason: '${entry.key} worked the month, so he has at least one block');
    }
  });

  test('a run of days off over the cap is reported, and the month is not '
      'refused', () {
    // Seven days away in a row, against a cap of five.
    final schedule = RosterEngine(
            _department(doctors: const [
              Doctor(
                id: 'doc-one',
                name: 'Dr One',
                targetShifts: 10,
                unavailableDates: [
                  '2027-02-08',
                  '2027-02-09',
                  '2027-02-10',
                  '2027-02-11',
                  '2027-02-12',
                  '2027-02-13',
                  '2027-02-14',
                ],
              ),
              // Away on the 7th and the 15th, so the days either side of
              // doc-one's absence can only go to doc-one. Without this the fill
              // is free to give him the 7th off as well, his run becomes eight,
              // and the test reports "expected 7, got 8" about a month that is
              // telling the truth. The fixture's boundaries are part of its
              // premise, not something the fill gets to choose.
              Doctor(
                id: 'doc-two',
                name: 'Dr Two',
                targetShifts: 18,
                unavailableDates: ['2027-02-07', '2027-02-15'],
              ),
            ]),
            seed: 202702)
        .generate(2027, 2);

    // The month exists. That is the rule's second half: the cap is reported, not
    // enforced, and a doctor over it is not refused a rota.
    expect(schedule.days.length, 28,
        reason: 'a month over the days-off cap is still a month');

    // The premise, asserted rather than assumed: the two days either side of the
    // absence are doc-one's because doc-two is away on both. If this fails the
    // test says so here, instead of failing one assertion later with a number
    // that reads like a counting bug in the report.
    String? holder(String key) {
      for (final slot in schedule.days[key] ?? const <Slot>[]) {
        if (slot.doctorId != null) return slot.doctorId;
      }
      return null;
    }

    expect(holder('2027-02-07'), 'doc-one',
        reason: 'doc-two is away on the 7th, so doc-one is the only doctor who '
            'can hold it and his run of days off starts on the 8th');
    expect(holder('2027-02-15'), 'doc-one',
        reason: 'doc-two is away on the 15th, so doc-one is the only doctor who '
            'can hold it and his run of days off ends on the 14th');

    final his = schedule.report.analysis['doc-one'];
    expect(his, isNotNull);
    expect(his!.longestDaysOffRun, 7,
        reason: 'he was away from the 8th to the 14th, which is seven days');

    final over = his.overCeilings.where((c) => c.measure == 'daysOffInRow');
    expect(over, isNotEmpty,
        reason: 'the report says which ceiling he is over, not just that he is '
            'over one');
    expect(over.first.value, 7);
    expect(over.first.cap, 5);
  });
}
