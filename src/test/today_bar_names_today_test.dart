import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/shell.dart';

/// Today's month bar names the month the screen is about, and does not switch.
///
/// Measured on the published build at 390 on 27 December: the bar read
/// February 2027 while the card under it said Sun 27 December, because the bar
/// showed the month in hand. His decision of 27 December: the arrows come off
/// Today, the bar shows the month holding today, and Month and Rota keep the
/// switcher.
void main() {
  DepartmentConfig department() => DepartmentConfig(
        id: 'dept-bar',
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

  Future<AppStore> storeWithTwoMonths() async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    final config = department();
    await store.saveDepartment(config);
    await store.setActiveDepartment(config.id);
    final engine = RosterEngine(config, seed: 202702);
    for (final m in [(2026, 12), (2027, 2)]) {
      await store.saveMonthForActive(engine.generate(m.$1, m.$2));
      await store.approveActive(store.monthFor(m.$1, m.$2)!,
          overrideReason: 'test fixture');
    }
    return store;
  }

  testWidgets('Today shows the month holding today, with no switcher',
      (tester) async {
    final store = await storeWithTwoMonths();
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
        AppScope(store: store, child: const MaterialApp(home: HomeShell())));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final now = DateTime.now();
    final months = [
      'January', 'February', 'March', 'April', 'May', 'June',
      'July', 'August', 'September', 'October', 'November', 'December'
    ];
    final expected = '${months[now.month - 1]} ${now.year}';

    final label = find.byKey(const Key('today-month-label'));
    expect(label, findsOneWidget, reason: 'the bar carries the month name');
    expect(tester.widget<Text>(label).data, expected,
        reason: 'the month that holds today, not the month in hand');

    // No switcher on Today: the bar's row holds the label and nothing else, so
    // there is no chevron to press. Other cards on the screen may carry their
    // own chevrons, which is why this looks at the bar's own row.
    final row = find.ancestor(of: label, matching: find.byType(Row)).first;
    final barRow = tester.widget<Row>(row);
    expect(barRow.children.length, 1,
        reason: 'the bar is the month name alone - no arrows, no switcher');
  });
}
