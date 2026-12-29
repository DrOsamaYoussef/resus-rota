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
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:resus_rota/src/store/store.dart';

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
      // Rule 2: answered is not the same as confirmed. This one is both.
      confirmedSteps: {'hospital', 'codes', 'cover', 'limits', 'doctors'},
    );


/// A department somebody already set up on this device, with values of his own
/// that are not the shipped example's.
DepartmentConfig _hisOwn() => const DepartmentConfig(
      id: 'dept-his-own',
      name: 'His Department',
      hospital: 'His Own Hospital',
      headName: 'Dr Head',
      weekendDays: [5, 6],
      coverage: {
        1: ['X'],
        2: ['X'],
        3: ['X'],
        4: ['X'],
        5: ['X'],
        6: ['X'],
        7: ['X'],
      },
      shiftCodes: [
        ShiftCode(code: 'X', startMin: 8 * 60, endMin: 16 * 60, label: 'Late'),
      ],
      doctors: [Doctor(id: 'doc-his', name: 'Dr His', targetShifts: 22)],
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

  // ---- Added 29 December 2026 on 9ba5cc7 by the build lane. ----
  //
  // The warden's reading, 29 December: the tests above prove the gate refuses
  // an unfinished department. They do not prove the rule's own sentence - that
  // a NEW USER does not inherit a department that is already on the device, and
  // that another department's values reach him only as a written example.
  // These two do.

  test('a device with nothing saved holds no department, and builds no month',
      () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();

    // The premise: the app does ship an example department. If the asset ever
    // stops shipping, the assertion below stops meaning anything and this says
    // so instead of passing quietly.
    final example = File('assets/fixtures/example_department.json');
    expect(example.existsSync(), isTrue,
        reason: 'the shipped example is what a new user could inherit; without '
            'it this test proves nothing');

    expect(store.departments, isEmpty,
        reason: 'a new device starts with no department of its own, and the '
            'example is not installed behind his back');
    expect(store.activeDepartment, isNull);
    expect(store.monthFor(2027, 1), isNull,
        reason: 'no month exists for a department that is not there');
    expect(canBuild(store.activeDepartment), isFalse,
        reason: 'and nothing can be built until he answers');
  });

  test('an example is a copy with its own id, and never overwrites his own',
      () async {
    // loadExample reads the shipped asset, which needs the binding.
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveDepartment(_hisOwn());

    await store.loadExample();

    expect(store.departments.length, 2,
        reason: 'the example is a second department on the device, not a '
            'replacement for the one already set up');

    final his = store.departments.firstWhere((d) => d.id == 'dept-his-own');
    expect(his.hospital, 'His Own Hospital',
        reason: 'his values survive the example arriving');
    expect(his.shiftCodes.single.code, 'X',
        reason: 'his codes survive too: the example did not become his');

    final example = store.departments.firstWhere((d) => d.id != 'dept-his-own');
    expect(example.id, isNot('example-department'),
        reason: 'the shipped id is not used on the device: the example is a new '
            'department here, so it can never be mistaken for a real one');

    // A second load is a second department with a second id - the same written
    // example twice is still two copies, never one department that keeps
    // changing under somebody's feet.
    await store.loadExample();
    expect(store.departments.length, 3);
    final ids = store.departments.map((d) => d.id).toSet();
    expect(ids.length, 3,
        reason: 'every copy carries its own id');
  });


  // ---- Added 29 December 2026 on b1ac033 by the build lane, for the decision
  // of 29 December 13:12: rule 2 is implemented, not reworded. ----

  test('an answered but unconfirmed department does not build, and the same '
      'numbers confirmed do', () {
    final confirmed = _answered();
    expect(canBuild(confirmed), isTrue,
        reason: 'the premise: with every step confirmed the gate is open');

    // The same department with nothing confirmed: the numbers are there, but
    // nobody has stood behind them.
    final unconfirmed = confirmed.copyWith(confirmedSteps: const {});
    expect(canBuild(unconfirmed), isFalse,
        reason: 'rule 2: no month is built until he answers - a default nobody '
            'confirmed is not his answer');

    // Each step on its own holds the gate shut, so a gate that only looked at
    // one of the five would fail here.
    for (final step in setupStepKeys) {
      final missing = confirmed.copyWith(
          confirmedSteps: {
            for (final other in setupStepKeys)
              if (other != step) other
          });
      expect(canBuild(missing), isFalse,
          reason: 'the step "$step" is unconfirmed, and that alone keeps the '
              'month from being built');
      expect(missing.unconfirmedSteps, [step],
          reason: 'and the department can name the one that is open');
    }
  });

  test('a confirmed step is saved with the department and read back', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    final fresh = _answered().copyWith(confirmedSteps: const {});
    await store.saveDepartment(fresh);
    expect(store.activeDepartment!.allStepsConfirmed, isFalse);

    await store.saveDepartment(fresh.confirming(['hospital', 'codes']));
    await store.load();
    final readBack = store.activeDepartment!;
    expect(readBack.confirmedSteps, {'hospital', 'codes'},
        reason: 'the marks are part of the department, not of the screen that '
            'made them');
    expect(readBack.unconfirmedSteps, ['cover', 'limits', 'doctors']);
    expect(canBuild(readBack), isFalse,
        reason: 'a department read back with three steps unconfirmed still does '
            'not build');
  });

}
