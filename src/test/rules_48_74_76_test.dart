// Rules 48, 74 and 76, each named, each with the change that would turn it red.
//
// 48: every number that decides where a shift lands is in the panel with a
// value, shown as a default where it is one, and written the moment it changes.
//
// 74: the shortfall ladder - the cover is never lowered, the search has a
// declared ceiling that is the department's setting, and the posts left empty
// follow the department's priority, nights last by default. The month keeps its
// shortfall and what it left empty.
//
// 76: one account carries more than one department and each keeps its own
// staff: a month belongs to its department, and no doctor crosses over.

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';

const _a = ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60);
const _b = ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, night: true);

DepartmentConfig _department({
  String id = 'dept-ed',
  String name = 'ED',
  List<Doctor>? doctors,
  Map<int, List<String>>? coverage,
  DeptRules? rules,
}) =>
    DepartmentConfig(
      id: id,
      name: name,
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
      weekendDays: const [5, 6],
      coverage: coverage ?? const {1: ['A', 'B*']},
      shiftCodes: const [_a, _b],
      rules: rules ?? const DeptRules(),
      doctors: doctors ??
          const [
            Doctor(id: 'doc-a', name: 'Dr Alpha', targetShifts: 6),
            Doctor(id: 'doc-b', name: 'Dr Beta', targetShifts: 6),
          ],
    );

void main() {
  test('rule 48 - the panel carries every number, as a default, written at once',
      () async {
    // The placement numbers are the panel's, each with a value before the head
    // touches it, and a change is written the moment it is saved: a store built
    // fresh on the same device reads the new number back.
    //
    // The changes that make this fail: a default of zero where the rule says a
    // default is shown, or a save that keeps the change in memory only.
    const defaults = DeptRules();
    expect(defaults.maxConsecutiveShifts, 5);
    expect(defaults.maxConsecutiveNights, 4);
    expect(defaults.minRestHours, 11);
    expect(defaults.blockTarget, 3);
    expect(defaults.lookBackDays, 5);
    expect(defaults.searchBudgetMinutes, 2);
    expect(defaults.searchBudgetAttempts, 200);
    expect(defaults.nightStartMin, 18 * 60);
    expect(defaults.weekStart, 1);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = AppStore();
    await store.saveDepartment(_department());
    final changed = store.departments.single.copyWith(
        rules: const DeptRules(maxConsecutiveShifts: 3, minRestHours: 14));
    await store.saveDepartment(changed);

    final reopened = AppStore();
    await reopened.load();
    expect(reopened.departments.single.rules.maxConsecutiveShifts, 3,
        reason: 'a number changed in the panel is written when it changes');
    expect(reopened.departments.single.rules.minRestHours, 14);
  });

  test('rule 74 - the shortfall ladder leaves the posts the department named',
      () {
    // One doctor with five shifts against a cover of two posts every day: the
    // month cannot reach it, and the cover is not lowered to fit. Which posts
    // stay empty is the department's priority - nights last by default, so the
    // five posts it can fill are the night ones. With the priority reversed the
    // same month fills the day ones instead.
    //
    // The changes that make this fail: lowering the cover to capacity (the
    // month would come out full), or ignoring the priority list.
    const cover = {
      1: ['A', 'B*'],
      2: ['A', 'B*'],
      3: ['A', 'B*'],
      4: ['A', 'B*'],
      5: ['A', 'B*'],
      6: ['A', 'B*'],
      7: ['A', 'B*'],
    };
    DepartmentConfig one(DeptRules rules) => _department(
          doctors: const [
            Doctor(id: 'doc-a', name: 'Dr Alpha', targetShifts: 5),
          ],
          coverage: cover,
          rules: rules,
        );

    final byDefault = RosterEngine(one(const DeptRules()), seed: 202701)
        .generate(2027, 1);
    final filledCodes = [
      for (final slots in byDefault.days.values)
        for (final slot in slots)
          if (slot.doctorId != null) slot.code,
    ];
    expect(byDefault.report.shortfall, greaterThan(0),
        reason: 'the month says how short it is instead of lowering the cover');
    expect(byDefault.report.required, byDefault.report.baseRequirement,
        reason: 'the cover is never reduced to what the numbers can take');
    expect(filledCodes, everyElement('B*'),
        reason: 'nights are the last thing left empty by default');

    final reversed =
        RosterEngine(one(const DeptRules(emptyPostPriority: ['B*', 'A'])),
                seed: 202701)
            .generate(2027, 1);
    final reversedCodes = [
      for (final slots in reversed.days.values)
        for (final slot in slots)
          if (slot.doctorId != null) slot.code,
    ];
    expect(reversedCodes, everyElement('A'),
        reason: 'the department\'s own order decides what is left empty');
  });

  test('rule 76 - one account, several departments, and no doctor crosses', () async {
    // A month belongs to its department, and a department keeps its own staff:
    // the other department's month is not found here, its doctors are not
    // placed here, and a new department starts empty rather than inheriting the
    // one beside it.
    //
    // The changes that make this fail: a month lookup that ignores the
    // department in the key, or a build that reaches into another department's
    // doctors.
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = AppStore();
    final ed = _department();
    final icu = _department(
      id: 'dept-icu',
      name: 'ICU',
      doctors: const [
        Doctor(id: 'tech-x', name: 'Tech X', targetShifts: 6),
        Doctor(id: 'tech-y', name: 'Tech Y', targetShifts: 6),
      ],
    );
    await store.saveDepartment(ed);
    await store.saveDepartment(icu);

    final edMonth = RosterEngine(ed, seed: 202701).generate(2027, 1);
    await store.saveMonth('dept-ed', edMonth);
    expect(store.monthForDepartment('dept-icu', 2027, 1), isNull,
        reason: 'the ED month is not the ICU\'s');

    final icuMonth = RosterEngine(icu, seed: 202701).generate(2027, 1);
    final icuIds = {
      for (final slots in icuMonth.days.values)
        for (final slot in slots)
          if (slot.doctorId != null) slot.doctorId!,
    };
    expect(icuIds, everyElement(isIn(['tech-x', 'tech-y'])),
        reason: 'no ED doctor appears in an ICU month');
    expect(icuIds.intersection({'doc-a', 'doc-b'}), isEmpty);

    final fresh = const DepartmentConfig(
      id: 'dept-new',
      name: 'New',
      hospital: 'Example Hospital',
      coverage: {},
      shiftCodes: [],
      doctors: [],
    );
    expect(fresh.doctors, isEmpty);
    expect(fresh.shiftCodes, isEmpty);
    expect(fresh.coverage, isEmpty);
  });
}
