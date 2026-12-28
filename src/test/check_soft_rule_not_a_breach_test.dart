import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/shell.dart';

/// A ceiling the rule says is reported is not a breach.
///
/// Root cause: the Check tab listed every rule whose measurement list was not
/// empty and printed the same "N breaches" line under all of them, soft rules
/// included. Rule 37 says its four ceilings are "reported, not enforced ... a
/// month is told how far it is from them and by which doctor, and it is not
/// refused for them", so a month that sits past them is doing what the rule
/// asks.
///
/// Affected: the Check tab on every department. Measured on the head's own test
/// on 27 December: five rule-37 ceilings were read to him as five breaches, and
/// he concluded the build had generated a month that broke its own rules.
void main() {
  testWidgets('rule 37 is reported, not counted as a breach', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    final config = DepartmentConfig(
      id: 'dept-check',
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
        for (var i = 1; i <= 6; i++)
          Doctor(id: 'doc-$i', name: 'Dr $i', targetShifts: 18),
      ],
      // A rule-37 ceiling has to be set for the month to sit past one: the
      // engine only produces overCeilings for a ceiling the department named
      // (generator.dart, the block-ceiling block), so a fixture with only
      // maxConsecutiveShifts can never make `ceilings > 0` true and the test
      // could not pass whatever the Check tab did.
      rules: const DeptRules(maxConsecutiveShifts: 5, maxBlocks: 4),
    );
    await store.saveDepartment(config);
    await store.setActiveDepartment(config.id);
    final month = RosterEngine(config, seed: 202702).generate(2026, 12);
    await store.saveMonthForActive(month);
    await store.approveActive(store.monthFor(2026, 12)!,
        overrideReason: 'test fixture');

    // The fixture has to be past a rule-37 ceiling for this to mean anything.
    final ceilings = month.report.analysis.values
        .fold<int>(0, (a, an) => a + an.overCeilings.length);
    expect(ceilings, greaterThan(0),
        reason: 'the month has to sit past a ceiling, or the test proves nothing');

    tester.view.physicalSize = const Size(1280, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
        AppScope(store: store, child: const MaterialApp(home: HomeShell())));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // The Check destination.
    await tester.tap(find.byIcon(Icons.fact_check_outlined).last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('Reported, not refused'), findsWidgets,
        reason: 'rule 37 says what it is: measured and said, not refused');
    expect(find.textContaining('$ceilings breaches'), findsNothing,
        reason: 'a ceiling is not counted in the breaches');
  });
}
