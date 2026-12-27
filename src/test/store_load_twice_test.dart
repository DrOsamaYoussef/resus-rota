import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';

/// Loading is a replacement, not an addition.
///
/// Root cause: `load()` fills `_departments`, `_leaves` and `_requests` with
/// `add` inside their loops and never empties them first. The maps (`_months`,
/// `_ledgers`) are keyed, so they overwrite and a second call was invisible
/// there - which is why the defect only showed on the lists.
///
/// Affected: anything that calls `load()` a second time. Measured on the
/// published build on 27 December: the header's refresh button (which calls it)
/// was pressed once and Settings then listed every department twice; `_persist`
/// writes the whole list, so the next save would have written the duplicates
/// down.
void main() {
  test('two loads in a row leave the same number of departments', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveDepartment(const DepartmentConfig(
      id: 'dept-a', name: 'A', hospital: 'H', headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {1: ['A'], 2: ['A'], 3: ['A'], 4: ['A'], 5: ['A'], 6: ['A'], 7: ['A']},
      shiftCodes: [ShiftCode(code: 'A', startMin: 480, endMin: 960, label: 'Day')],
      doctors: [Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 10)],
    ));
    await store.saveDepartment(const DepartmentConfig(
      id: 'dept-b', name: 'B', hospital: 'H', headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {1: ['A'], 2: ['A'], 3: ['A'], 4: ['A'], 5: ['A'], 6: ['A'], 7: ['A']},
      shiftCodes: [ShiftCode(code: 'A', startMin: 480, endMin: 960, label: 'Day')],
      doctors: [Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 10)],
    ));
    expect(store.departments.length, 2);

    // What the refresh button does.
    await store.load();
    expect(store.departments.length, 2,
        reason: 'a reload replaces the list, it does not append to it');
    await store.load();
    expect(store.departments.length, 2);
    expect(store.departments.map((d) => d.id).toSet().length, 2,
        reason: 'no department appears twice');
  });
}
