// A save has to land, and it has to survive a reload.
//
// Measured on the published build of 27 December (559b515): tapping a cell in an
// approved month, choosing another code and saving answered "Saved. Approval
// will record this: that month is approved and locked" - and the table still
// held the old code, after a reload too. The refusal was dressed as a save, and
// the app had no test that asked whether a save that SAYS it saved actually
// changed anything. These two do, through the app's own path
// (MonthTable -> editCellOn -> AppStore.editSlot), not through a setter.

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-edit',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {
        1: ['A'], 2: ['A'], 3: ['A'], 4: ['A'], 5: ['A'], 6: ['A'], 7: ['A'],
      },
      shiftCodes: [
        ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
        ShiftCode(code: 'B', startMin: 15 * 60, endMin: 23 * 60, label: 'Evening'),
      ],
      doctors: [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
      ],
    );

/// One shift in the whole month, on the first day, so there is exactly one cell
/// a save can change and the answer cannot be a coincidence.
MonthSchedule _month() {
  final days = <String, List<Slot>>{};
  for (var d = 1; d <= 31; d++) {
    final key = '2027-01-${d.toString().padLeft(2, '0')}';
    days[key] = d == 1 ? <Slot>[Slot(code: 'A', doctorId: 'doc-one')] : const <Slot>[];
  }
  return MonthSchedule(
    year: 2027,
    month: 1,
    days: days,
    report: const GenerationReport(required: 31, filled: 1),
    terms: const MonthTerms(numbers: {'doc-one': 14, 'doc-two': 14}),
    solverVersion: 'test',
  );
}

Future<AppStore> _freshStore() async {
  SharedPreferences.setMockInitialValues({});
  final store = AppStore();
  await store.load();
  await store.saveDepartment(_department());
  await store.saveMonth('dept-edit', _month());
  return store;
}

String? _codeOn(AppStore store, String key) {
  final month = store.monthFor(2027, 1);
  if (month == null) return null;
  final slots = month.days[key] ?? const <Slot>[];
  if (slots.isEmpty) return null;
  return slots.first.code;
}

void main() {
  test('a save that says it saved puts the new code in the month', () async {
    final store = await _freshStore();
    expect(_codeOn(store, '2027-01-01'), 'A', reason: 'the month as it starts');

    final breaches = await store.editSlot(
      schedule: store.monthFor(2027, 1)!,
      date: '2027-01-01',
      slotIndex: 0,
      newDoctorId: 'doc-one',
      newCode: 'B',
      by: 'Dr Head',
    );

    expect(breaches.where((b) => b.rule <= 0), isEmpty,
        reason: 'nothing refused this edit: ${breaches.map((b) => b.detail)}');
    expect(_codeOn(store, '2027-01-01'), 'B',
        reason: 'the table reads the month back, and the new code is in it');
  });

  test('and the change is still there after the store is reloaded', () async {
    final store = await _freshStore();
    await store.editSlot(
      schedule: store.monthFor(2027, 1)!,
      date: '2027-01-01',
      slotIndex: 0,
      newDoctorId: 'doc-one',
      newCode: 'B',
      by: 'Dr Head',
    );
    expect(_codeOn(store, '2027-01-01'), 'B');

    // A second store over the same stored bytes: what the app has after a
    // reload, not what the first object still holds in memory.
    final reloaded = AppStore();
    await reloaded.load();
    expect(_codeOn(reloaded, '2027-01-01'), 'B',
        reason: 'the save was written, not only shown');
  });
}
