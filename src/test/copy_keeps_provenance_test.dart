// A copy of a month carries every field it is not changing.
//
// The store rebuilds a month to change one thing - a number, a cell, an
// approval reverted - and each of those copies used to name only some of the
// fields, leaving the rest to their defaults. A default is not innocent: it is a
// silent edit to every field nobody named. That is how an edit turned a month
// built on the phone into 'local-greedy-1', and an imported month into one that
// had forgotten it was imported.
//
// These tests take a month whose provenance is known, change one thing through
// the store, and require every field that says where the month came from and how
// good it is to be exactly as it was. A field that changes fails the test by
// name, so the next copy that forgets one is told which one.

import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-ed',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Alpha',
      headTitle: 'Consultant',
      weekendDays: [5, 6],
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
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
      ],
      doctors: [
        Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 10),
        Doctor(id: 'doc-beta', name: 'Dr Beta', targetShifts: 10),
      ],
      settingsVersion: 2,
    );

Future<AppStore> _store() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final store = AppStore();
  await store.load();
  await store.saveDepartment(_department());
  return store;
}

/// A month built on the phone: proven, its own solver, an override the head made.
MonthSchedule _deviceMonth({required int year, required int month}) =>
    MonthSchedule(
      year: year,
      month: month,
      days: {
        for (var d = 1; d <= DateTime(year, month + 1, 0).day; d++)
          dateKey(DateTime(year, month, d)): <Slot>[
            Slot(code: 'A'),
          ],
      },
      report: const GenerationReport(required: 31, filled: 0),
      provisional: false,
      solverVersion: 'device:ortools-9.15.6755-cpsat-wasm-1',
      overrides: [
        OverrideRecord(
          at: '2026-12-29T08:00:00',
          by: 'head',
          rule: 44,
          reason: 'the head accepted this',
        ),
      ],
    );

/// A month read in from a workbook: not built here, and it says so.
MonthSchedule _importedMonth({required int year, required int month}) =>
    MonthSchedule(
      year: year,
      month: month,
      days: {
        for (var d = 1; d <= DateTime(year, month + 1, 0).day; d++)
          dateKey(DateTime(year, month, d)): <Slot>[
            Slot(code: 'A'),
          ],
      },
      report: const GenerationReport(required: 31, filled: 0),
      imported: true,
      provisional: false,
      solverVersion: 'imported-sheet-1',
    );

/// Everything that says where the month came from and how good it is.
Map<String, Object?> _provenance(MonthSchedule s) => {
      'provisional': s.provisional,
      'imported': s.imported,
      'solverVersion': s.solverVersion,
      'overrides': s.overrides.length,
      'seed': s.seed,
      'terms settingsVersion': s.terms.settingsVersion,
    };

void main() {
  test('changing a number leaves a month built on the phone as it was',
      () async {
    final store = await _store();
    final month = _deviceMonth(year: 2027, month: 1);
    await store.saveMonthForActive(month);
    final before = _provenance(month);

    await store.setMonthNumber(
        schedule: month, doctorId: 'doc-alpha', number: 12);

    final after = store.monthFor(2027, 1)!;
    expect(after.terms.numbers['doc-alpha'], 12, reason: 'the number moved');
    expect(after.provisional, before['provisional'],
        reason: 'provisional: an edit does not un-prove a month');
    expect(after.imported, before['imported'], reason: 'imported');
    expect(after.solverVersion, before['solverVersion'],
        reason: 'solverVersion: a month from the phone does not become '
            'local-greedy-1 because somebody changed a number');
    expect(after.overrides.length, before['overrides'],
        reason: 'overrides: the rules the head overrode travel with the month');
    expect(after.seed, before['seed'], reason: 'seed');
  });

  test('changing a number leaves an imported month imported', () async {
    final store = await _store();
    final month = _importedMonth(year: 2027, month: 2);
    await store.saveMonthForActive(month);
    final before = _provenance(month);

    await store.setMonthNumber(
        schedule: month, doctorId: 'doc-beta', number: 9);

    final after = store.monthFor(2027, 2)!;
    expect(after.terms.numbers['doc-beta'], 9);
    expect(after.imported, isTrue,
        reason: 'an imported month does not stop saying it was imported');
    expect(after.solverVersion, before['solverVersion'],
        reason: 'the sheet it came from is still the sheet it came from');
    expect(after.provisional, before['provisional']);
  });

  test('reverting an approval keeps the provenance and clears the signature',
      () async {
    final store = await _store();
    final approved = _deviceMonth(year: 2027, month: 3)
        .copyWith(state: MonthState.approved, approvedBy: 'head');
    await store.saveMonthForActive(approved);

    await store.revertToDraft('dept-ed', approved);

    final after = store.monthFor(2027, 3)!;
    expect(after.state, MonthState.draft, reason: 'the approval is gone');
    expect(after.approvedBy, isNull, reason: 'and so is the signature');
    expect(after.solverVersion, 'device:ortools-9.15.6755-cpsat-wasm-1',
        reason: 'the month is still the month the phone built');
    expect(after.provisional, isFalse, reason: 'and still proven');
    expect(after.overrides.length, 1, reason: 'and still carries its overrides');
  });
}
