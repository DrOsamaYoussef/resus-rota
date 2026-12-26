import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';

/// Rule 72, and the same condition the engine uses (generator.dart:152).
///
/// A doctor whose contract ended BEFORE the month began is not shown in it: he
/// cannot have worked a month that starts after he left, so the grid must not
/// draw his row and the store must not name him. A doctor who left DURING the
/// month is named: he worked part of it, and that part is a fact about the
/// month, not a guess about who is still employed.
///
/// Before this test the store named both, so a doctor who left in November was
/// drawn in December's grid as having worked it.
DepartmentConfig _department({bool withAlpha = true, bool withBeta = true}) {
  return DepartmentConfig(
    id: 'dept-ed',
    name: 'ED',
    hospital: 'Example Hospital',
    headName: 'Dr Head',
    weekendDays: const [5, 6],
    coverage: const {
      1: ['A'], 2: ['A'], 3: ['A'], 4: ['A'], 5: ['A'], 6: ['A'], 7: ['A'],
    },
    shiftCodes: const [
      ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
    ],
    doctors: [
      if (withAlpha)
        const Doctor(
          id: 'doc-alpha',
          name: 'Dr Alpha',
          targetShifts: 12,
          leftDate: '2026-11-30',
        ),
      if (withBeta)
        const Doctor(
          id: 'doc-beta',
          name: 'Dr Beta',
          targetShifts: 12,
          leftDate: '2026-12-15',
        ),
    ],
  );
}

MonthSchedule _month() => MonthSchedule(
      year: 2026,
      month: 12,
      days: {
        '2026-12-02': [
          Slot(code: 'A', doctorId: 'doc-alpha'),
          Slot(code: 'A', doctorId: 'doc-beta'),
        ],
      },
      report: const GenerationReport(required: 2, filled: 2),
    );

void main() {
  test('a doctor who left before the month is not named in it', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveDepartment(_department());
    await store.saveMonth('dept-ed', _month());

    // Both leave the department; only beta left inside the month.
    await store.saveDepartment(_department(withAlpha: false, withBeta: false));

    final month = store.monthFor(2026, 12);
    expect(month, isNotNull, reason: 'the month is still there');
    final gone = month!.departedNames;
    expect(gone.containsKey('doc-beta'), isTrue,
        reason: 'he worked part of December, so the grid must name him');
    expect(gone.containsKey('doc-alpha'), isFalse,
        reason: 'he left on 2026-11-30, before the month began, so the month '
            'must not draw him at all - the engine does not (generator.dart:152)');
  });
}
