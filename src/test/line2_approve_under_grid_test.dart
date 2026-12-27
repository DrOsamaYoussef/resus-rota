import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/month.dart';
import 'package:resus_rota/src/ui/month_table.dart';

/// Manifest line 2: on the Month tab the grid is the screen and Approve is
/// under it.
///
/// His words: the Month tab is the grid with the 51-shift sentence written once
/// and Approve below it. The approve row sat at the top of the tab, where a
/// header row sits, so a head read the month and then had to scroll back up to
/// sign it.
void main() {
  DepartmentConfig department() => const DepartmentConfig(
        id: 'dept-line2',
        name: 'Emergency Department',
        hospital: 'Example Hospital',
        headName: 'Dr Head',
        weekendDays: [6, 7],
        coverage: {
          1: ['A', 'N'],
          2: ['A', 'N'],
          3: ['A', 'N'],
          4: ['A', 'N'],
          5: ['A', 'N'],
          6: ['A', 'N'],
          7: ['A', 'N'],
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

  testWidgets('embedded, the approve row is under the grid', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    final config = department();
    await store.saveDepartment(config);
    await store.setActiveDepartment(config.id);
    final month = RosterEngine(config, seed: 202702).generate(2026, 12);

    tester.view.physicalSize = const Size(1280, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(AppScope(
      store: store,
      child: MaterialApp(home: MonthPage(schedule: month, embedded: true)),
    ));
    await tester.pumpAndSettle();

    final approve = find.byKey(const Key('approve-month'));
    final table = find.byType(MonthTable);
    expect(approve, findsOneWidget);
    expect(table, findsOneWidget);

    final gridBottom = tester.getBottomLeft(table).dy;
    final approveTop = tester.getTopLeft(approve).dy;
    expect(approveTop, greaterThan(gridBottom),
        reason: 'Approve reads under the month, not above it');
  });
}
