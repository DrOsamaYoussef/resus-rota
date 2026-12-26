// Item 9: the number a doctor must reach in a month is his own number over the
// days his contract covers that month.
//
// The identity half is the load-bearing one. Every month built before this rule
// has to come out exactly as it did, so a department with no contract dates -
// and a doctor whose dates span the whole month - must generate the same grid
// with the rule on and with it off. The comparison is inside one tree, which is
// what makes it an identity assertion rather than a claim about code that no
// longer exists.
//
// NOT RUN: there is no Dart or Flutter toolchain in the lane this was written
// in. The CI workflow runs `flutter test`, and nothing here is claimed green.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

/// February 2027: 28 days, one post a day, so the cover is 28.
DepartmentConfig _department({
  List<Doctor>? doctors,
  bool prorate = true,
}) =>
    DepartmentConfig(
      id: 'dept-item9',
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
            Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
            Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
          ],
      prorateTarget: prorate,
    );

void main() {
  test('a doctor with no dates, or dates spanning the month, keeps his number',
      () {
    const noDates = Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14);
    const spanning = Doctor(
      id: 'doc-two',
      name: 'Dr Two',
      targetShifts: 14,
      startDate: '2027-01-01',
      leftDate: '2027-12-31',
    );

    expect(noDates.targetFor(2027, 2), 14,
        reason: 'no contract dates: the ratio is exactly one');
    expect(spanning.targetFor(2027, 2), 14,
        reason: 'dates that span the month: the ratio is exactly one');
    expect(noDates.targetFor(2027, 2, prorate: false), 14);
    expect(spanning.targetFor(2027, 2, prorate: false), 14);
  });

  test('the month a no-dates department builds is identical with the rule on '
      'and off', () {
    final on = RosterEngine(_department(prorate: true), seed: 202702)
        .generate(2027, 2);
    final off = RosterEngine(_department(prorate: false), seed: 202702)
        .generate(2027, 2);

    // This is the identity that lets the rule land at all: every existing month
    // depends on it, and it is compared on the grid rather than on a count.
    expect(on.days.toString(), off.days.toString(),
        reason: 'the same department and the same seed must give the same month '
            'whether or not the target is pro-rated, when nobody has a date');
    expect(on.report.targets['doc-one'], 14);
    expect(on.report.targets['doc-two'], 14);
  });

  test('a doctor whose contract starts mid-month is asked for the part he can '
      'work', () {
    final joiner = const Doctor(
      id: 'doc-three',
      name: 'Dr Three',
      targetShifts: 14,
      startDate: '2027-02-15',
    );
    // 15 February to 28 February is fourteen of the month's twenty-eight days.
    expect(joiner.targetFor(2027, 2), 7,
        reason: 'half the month, half the number');

    final department = _department(doctors: [
      const Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
      const Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
      joiner,
    ]);
    final on = RosterEngine(department, seed: 202702).generate(2027, 2);
    final off = RosterEngine(department.copyWith(prorateTarget: false),
            seed: 202702)
        .generate(2027, 2);

    expect(on.report.targets['doc-three'], 7,
        reason: 'the month is built to the number the part gives him');
    expect(off.report.targets['doc-three'], 14,
        reason: 'and with the setting off it is the flat number again, which is '
            'the behaviour the setting exists to keep');
    // Not "the grid moved": with a capacity of 35 against 28 posts the joiner
    // is not the binding constraint, so the placement had no reason to change
    // and asserting that it did is a claim about the search rather than about
    // the rule. What the target does decide is the month's capacity - the sum
    // of the numbers the month was built with - and that is the number the
    // report carries.
    expect(on.report.capacity, 35,
        reason: '14 + 14 + 7, the joiner at the half of his number he can work');
    expect(off.report.capacity, 42,
        reason: '14 + 14 + 14, the flat number, which is the behaviour the '
            'setting exists to keep');
    // The month carries the number it was built with, so the check and the
    // screen judge it by that number and not by the department's flat one.
    expect(on.terms.numberFor('doc-three'), 7);
    expect(off.terms.numberFor('doc-three'), 14);
  });

  test('a doctor who left mid-month is asked for the days before he left', () {
    const leaver = Doctor(
      id: 'doc-three',
      name: 'Dr Three',
      targetShifts: 14,
      leftDate: '2027-02-10',
    );
    // 1 February to 10 February inclusive is ten of twenty-eight days.
    expect(leaver.targetFor(2027, 2), 5,
        reason: '14 x 10 / 28 is 5, and the day he left is a day he worked');
  });
}
