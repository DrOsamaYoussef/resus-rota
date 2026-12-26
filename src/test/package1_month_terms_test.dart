import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/validation/validator.dart';

/// Package 1: the month owns its numbers and its settings.
///
/// Two proofs, and they are the two the tree owner was given:
///   (a) build a month, change a limit, reopen it: the verdict is unchanged and
///       names the version it was built with;
///   (b) change a doctor's number in December: November's rota and its verdict
///       do not move.
///
/// They are written against the model, the validator and the store, with no
/// widget in the way, because the rules they prove are rules about data.

DepartmentConfig _department({int maxRest = 11, int alphaNumber = 10}) {
  return DepartmentConfig(
    id: 'dept-ed',
    name: 'ED',
    hospital: 'Example Hospital',
    headName: 'Dr Alpha',
    headTitle: 'Consultant',
    weekendDays: const [5, 6],
    coverage: const {
      1: ['A', 'B*'],
      2: ['A', 'B*'],
      3: ['A', 'B*'],
      4: ['A', 'B*'],
      5: ['A', 'B*'],
      6: ['A', 'B*'],
      7: ['A', 'B*'],
    },
    shiftCodes: const [
      ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
      ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, night: true),
    ],
    rules: DeptRules(minRestHours: maxRest),
    doctors: [
      Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: alphaNumber),
      Doctor(id: 'doc-beta', name: 'Dr Beta', targetShifts: 10),
    ],
    settingsVersion: 4,
  );
}

/// A month with a fixed grid, so the two tests measure the verdict and not the
/// engine: every day carries one A and one B*, alternating between the doctors.
MonthSchedule _month(DepartmentConfig config, int year, int month) {
  final days = <String, List<Slot>>{};
  final last = DateTime(year, month + 1, 0).day;
  for (var d = 1; d <= last; d++) {
    final date = DateTime(year, month, d);
    final even = d.isEven;
    days[dateKey(date)] = [
      Slot(code: 'A', doctorId: even ? 'doc-alpha' : 'doc-beta'),
      Slot(code: 'B*', doctorId: even ? 'doc-beta' : 'doc-alpha'),
    ];
  }
  return MonthSchedule(
    year: year,
    month: month,
    days: days,
    report: GenerationReport(
      required: days.length * 2,
      filled: days.length * 2,
      targets: {for (final doc in config.doctors) doc.id: doc.targetShifts},
      capacity: config.doctors.fold(0, (a, d) => a + d.targetShifts),
      baseRequirement: days.length * 2,
      requirement: days.length * 2,
    ),
    seed: year * 100 + month,
    solverVersion: 'test',
    terms: MonthTerms(
      numbers: {for (final doc in config.doctors) doc.id: doc.targetShifts},
      settings: config.toJson(),
      settingsVersion: config.settingsVersion,
      takenAt: '2026-12-21T15:00:00+03:00',
    ),
  );
}

void main() {
  test('a month is judged by the settings it was built with, and says which',
      () {
    final built = _department(maxRest: 11);
    final november = _month(built, 2026, 11);

    final atBuild = Validator(built, terms: november.terms).run(november);
    expect(atBuild.againstSnapshot, isTrue,
        reason: 'the month carries its own settings, so it is judged on them');
    expect(atBuild.settingsVersion, 4);

    // The head tightens the rest limit after the month was built. The month is
    // reopened: it must not be re-judged against the new number.
    final tightened = built.copyWith(
      rules: built.rules.copyWith(minRestHours: 20),
      settingsVersion: 5,
    );

    // What the app does now: the month's own terms travel with it, so the
    // validator reads the snapshot and not the live config.
    final reopened = Validator(tightened, terms: november.terms).run(november);
    expect(reopened.hardBreaches, atBuild.hardBreaches,
        reason: 'a limit tightened later does not re-judge a month already '
            'built (rule 8)');
    expect(reopened.settingsVersion, 4,
        reason: 'the verdict names the version the month was built with, not '
            'the version live today');

    // The control: judged against the live settings it would be different, so
    // the test is measuring the snapshot and not a coincidence.
    final againstLive = Validator(tightened).run(november);
    expect(againstLive.againstSnapshot, isFalse);
    expect(againstLive.settingsVersion, 5);
  });

  test('a doctor\'s number in December does not move November', () {
    final config = _department(alphaNumber: 10);
    final november = _month(config, 2026, 11);
    final before = Validator(config, terms: november.terms).run(november);

    // December: the same doctor is given a different number for that month.
    final decemberConfig = config.copyWith(
      settingsVersion: 5,
      doctors: [
        for (final d in config.doctors)
          d.id == 'doc-alpha' ? d.copyWith(targetShifts: 14) : d,
      ],
    );
    final december = _month(decemberConfig, 2026, 12);

    expect(december.terms.numberFor('doc-alpha'), 14);
    expect(november.terms.numberFor('doc-alpha'), 10,
        reason: 'a month keeps the number it was given (rule 18)');

    // November, re-opened after December was written, is untouched: same grid,
    // same verdict, same version.
    final after = Validator(decemberConfig, terms: november.terms).run(november);
    expect(after.hardBreaches, before.hardBreaches);
    expect(after.settingsVersion, 4);
    expect(november.terms.numberFor('doc-alpha'), 10);
  });

  test('a save that changes the settings mints a version, and one that does not '
      'leaves the version alone', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = AppStore();
    final first = _department();
    await store.saveDepartment(first);
    final afterFirst = store.activeDepartment!;
    expect(afterFirst.settingsVersion, 1,
        reason: 'the first save is version 1');

    // A save that changes nothing a month is judged by: same version.
    await store.saveDepartment(afterFirst.copyWith(name: 'ED'));
    expect(store.activeDepartment!.settingsVersion, 1);

    // A save that changes a limit: a new version, and the old one is still
    // readable (rule 66).
    final changed = store.activeDepartment!.copyWith(
      rules: store.activeDepartment!.rules.copyWith(minRestHours: 12),
    );
    await store.saveDepartment(changed);
    expect(store.activeDepartment!.settingsVersion, 2);
    final history = store.settingsHistoryFor('dept-ed');
    expect(history.map((e) => e['version']).toList(), [1, 2]);
    final v1 = store.settingsAt('dept-ed', 1)!;
    expect((v1['rules'] as Map)['minRestHours'], 11,
        reason: 'version 1 still holds the limit as it stood');
  });
}
