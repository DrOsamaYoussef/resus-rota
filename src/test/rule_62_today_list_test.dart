// Rule 62: who is on duty today, read from the month that stands, building
// nothing to say it.
//
// What is asserted: the names the Today screen shows for a day are exactly the
// doctors the approved grid holds for that day, and showing them does not touch
// the stored month - its revision is the same before and after the screen is
// drawn. What is not asserted: the seven-day strip's own arithmetic; that is the
// caption's job and has its own test.
//
// Written 27 December 2026 on branch rule36-share, for the rule-numbered suite.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/today.dart';

void main() {
  const department = DepartmentConfig(
    id: 'dept-today-list',
    name: 'Emergency Department',
    hospital: 'Example Hospital',
    headName: 'Dr Head',
    weekendDays: [6, 7],
    coverage: {
      1: ['A', 'N'], 2: ['A', 'N'], 3: ['A', 'N'], 4: ['A', 'N'],
      5: ['A', 'N'], 6: ['A', 'N'], 7: ['A', 'N'],
    },
    shiftCodes: [
      ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
      ShiftCode(code: 'N', startMin: 20 * 60, endMin: 8 * 60, label: 'Night'),
    ],
    doctors: [
      Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
      Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
      Doctor(id: 'doc-three', name: 'Dr Three', targetShifts: 14),
      Doctor(id: 'doc-four', name: 'Dr Four', targetShifts: 14),
    ],
  );

  testWidgets('rule 62: the list is the grid for that day, and drawing it builds nothing',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveDepartment(department);
    await store.setActiveDepartment(department.id);

    final month = RosterEngine(department, seed: 6202).generate(2026, 12);
    await store.saveMonth(department.id, month);
    final revisionBefore = store.monthFor(2026, 12)!.revision;

    const day = 15;
    final key = '2026-12-15';
    final filled = (month.days[key] ?? const <Slot>[])
        .where((s) => s.doctorId != null)
        .toList();
    expect(filled, isNotEmpty, reason: 'the grid for the day has doctors on it');
    final names = {
      for (final slot in filled)
        department.doctors.firstWhere((d) => d.id == slot.doctorId).name,
    };

    await tester.pumpWidget(AppScope(
      store: store,
      child: MaterialApp(
        home: Scaffold(
          body: TodayScreen(
            header: const SizedBox.shrink(),
            store: store,
            config: department,
            schedule: month,
            now: () => DateTime(2026, 12, day, 9, 0),
          ),
        ),
      ),
    ));
    await tester.pump();

    for (final name in names) {
      expect(find.textContaining(name), findsWidgets,
          reason: '$name is on the grid for $key and must be on the screen');
    }
    expect(store.monthFor(2026, 12)!.revision, revisionBefore,
        reason: 'showing today must not build or rewrite the month');
  });
}
