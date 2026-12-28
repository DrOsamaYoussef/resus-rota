// His decision of 28 December 2026: a month can be deleted.
//
// What goes is the month and its days. The department, its doctors, its settings
// and every other month stay exactly as they were, an approved month may go too
// (the head is the head), and the deletion is written down because a month that
// is gone cannot say who removed it.

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';

void main() {
  Future<AppStore> storeWithTwoMonths() async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    const config = DepartmentConfig(
      id: 'dept-del',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {1: ['A'], 2: ['A'], 3: ['A'], 4: ['A'], 5: ['A'], 6: ['A'], 7: ['A']},
      shiftCodes: [
        ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
      ],
      doctors: [Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 18)],
    );
    await store.saveDepartment(config);
    for (final month in [11, 12]) {
      await store.saveMonth(
          config.id,
          MonthSchedule(
            year: 2026,
            month: month,
            days: {
              '2026-${month.toString().padLeft(2, '0')}-01': [
                Slot(code: 'A', doctorId: 'doc-one')
              ],
            },
            report: const GenerationReport(required: 1, filled: 1),
          ));
    }
    return store;
  }

  test('deleting a month leaves the department and the other month alone',
      () async {
    final store = await storeWithTwoMonths();
    final november = store.monthFor(2026, 11)!;
    final december = store.monthFor(2026, 12)!;
    expect(november, isNotNull);

    final gone = await store.deleteMonth('dept-del', november, by: 'Dr Head');
    expect(gone, isTrue);
    expect(store.monthFor(2026, 11), isNull, reason: 'the month is gone');
    expect(store.monthFor(2026, 12), isNotNull,
        reason: 'the other month is untouched');
    expect(store.monthFor(2026, 12)!.days.length, december.days.length);
    final department = store.departments.firstWhere((d) => d.id == 'dept-del');
    expect(department.doctors.length, 1,
        reason: 'the doctors are untouched');
    expect(department.shiftCodes.length, 1,
        reason: 'the settings are untouched');
    expect(store.deletedMonths.length, 1,
        reason: 'the deletion is written down');
    expect(store.deletedMonths.single['by'], 'Dr Head');
    expect(store.deletedMonths.single['month'], 11);
  });

  test('an approved month can be deleted, and the record says it was approved',
      () async {
    final store = await storeWithTwoMonths();
    final december = store.monthFor(2026, 12)!;
    await store.approveActive(december, overrideReason: 'test');
    final approved = store.monthFor(2026, 12)!;
    expect(approved.state, MonthState.approved,
        reason: 'the month is approved before it is deleted');

    final gone = await store.deleteMonth('dept-del', approved, by: 'Dr Head');
    expect(gone, isTrue);
    expect(store.monthFor(2026, 12), isNull);
    expect(store.deletedMonths.last['state'], 'approved');
  });
}
