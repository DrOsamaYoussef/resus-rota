import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/month.dart';
import 'package:resus_rota/src/ui/shell.dart';

/// The Export tab's button opened the month page instead of exporting.
///
/// Root cause: the button pushed MonthPage, where the three exports live in a
/// menu, so the tab named Export exported nothing and the reader had to find
/// the menu himself. Affected: the Export tab on every department. The tab now
/// carries the three exports itself - CSV, totals, printable - calling the same
/// code the month's menu calls.
void main() {
  DepartmentConfig department() => DepartmentConfig(
        id: 'dept-export',
        name: 'Emergency Department',
        hospital: 'Example Hospital',
        headName: 'Dr Head',
        weekendDays: const [6, 7],
        coverage: <int, List<String>>{
          for (var d = 1; d <= 7; d++) d: const ['A', 'N'],
        },
        shiftCodes: const [
          ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
          ShiftCode(code: 'N', startMin: 20 * 60, endMin: 8 * 60, label: 'Night'),
        ],
        doctors: [
          for (var i = 1; i <= 4; i++)
            Doctor(id: 'doc-$i', name: 'Dr $i', targetShifts: 14),
        ],
      );

  testWidgets('the Export tab carries the three exports', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    final config = department();
    await store.saveDepartment(config);
    await store.setActiveDepartment(config.id);
    await store.saveMonthForActive(
        RosterEngine(config, seed: 202702).generate(2026, 12));
    await store.approveActive(store.monthFor(2026, 12)!,
        overrideReason: 'test fixture');

    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
        AppScope(store: store, child: const MaterialApp(home: HomeShell())));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // The Export destination is the fifth in the bar.
    await tester.tap(find.byIcon(Icons.ios_share_outlined).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byKey(const Key('export-csv')), findsOneWidget);
    expect(find.byKey(const Key('export-totals')), findsOneWidget);
    expect(find.byKey(const Key('export-print')), findsOneWidget);

    await tester.tap(find.byKey(const Key('export-csv')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(MonthPage), findsNothing,
        reason: 'exporting must not open the month page for a review');
  });
}
