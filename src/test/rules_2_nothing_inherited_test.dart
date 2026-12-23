// Rule 2: nothing of a department is inherited by a new user. A new user is
// asked for his own cover and his own values, and no month is built until he
// answers.
//
// The rule is a gate, not an engine behaviour, and the gate exists: canBuild in
// lib/src/ui/shell.dart reads the five steps of rule 64's guided path off the
// department itself and refuses to build while any of them is unanswered. What
// was missing is the assertion - nothing failed if the gate were loosened to
// "has a hospital", and a new user would then be handed a month built from
// whatever defaults happened to be in the fields.
//
// So each test here removes one answer and shows the build is refused, and one
// test shows a fully answered department is allowed through. Without the last
// one, a gate that refused everything would pass.
//
// The rule's second clause - that a department's values appear to someone else
// only as a written example - is screen copy and not assertable here.
//
// Written 22 December 2026 by the rules warden on branch warden/import-screens.
// NOT RUN: no Dart or Flutter toolchain in that lane; the probe runs it.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/ui/shell.dart';

/// A department that has answered all five steps: hospital and weekend, the
/// codes with their times and labels, the cover of each day, the limits, and
/// the doctors.
DepartmentConfig _answered() => const DepartmentConfig(
      id: 'dept-answered',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {
        1: ['A'],
        2: ['A'],
        3: ['A'],
        4: ['A'],
        5: ['A'],
        6: ['A'],
        7: ['A'],
      },
      shiftCodes: [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, label: 'Day'),
      ],
      doctors: [Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 26)],
    );

void main() {
  test('an answered department is allowed to build', () {
    expect(canBuild(_answered()), isTrue,
        reason: 'without this, a gate that refused everything would pass every '
            'test below');
  });

  test('no department at all builds nothing', () {
    expect(canBuild(null), isFalse);
  });

  test('each unanswered step on its own refuses the build', () {
    final answered = _answered();

    // 1. The hospital, which carries the weekend with it.
    expect(canBuild(answered.copyWith(hospital: '   ')), isFalse,
        reason: 'a department with no hospital has not answered step one');

    // 2. The codes.
    expect(canBuild(answered.copyWith(shiftCodes: const [])), isFalse,
        reason: 'no codes means no shift to place');

    // 2b. A code with no label is a row he has not finished.
    expect(
        canBuild(answered.copyWith(shiftCodes: const [
          ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, label: ' '),
        ])),
        isFalse,
        reason: 'a code with no name is a code he has not answered');

    // 3. The cover of each day.
    expect(canBuild(answered.copyWith(coverage: const {})), isFalse,
        reason: 'no cover means no requirement to build against');

    // 4. The doctors.
    expect(canBuild(answered.copyWith(doctors: const [])), isFalse,
        reason: 'no doctors means no numbers and no capacity');
  });

  test('the gate refuses a department that has only a hospital', () {
    // The loosening this test exists to catch: a gate that accepts any
    // department with a name would let a new user build a month from defaults
    // he never saw.
    const halfAnswered = DepartmentConfig(
      id: 'dept-half',
      name: 'New Department',
      hospital: 'Example Hospital',
      headName: '',
      weekendDays: [6, 7],
      coverage: {},
      shiftCodes: [],
      doctors: [],
    );
    expect(canBuild(halfAnswered), isFalse);
  });
}
