// Map lines 2 and 7: the 51-shift sentence is written once, and Rota shows an
// approved month only.
//
// Both were closed by reading the code and neither had a test that says so. A
// line closed by reading is closed until the next person edits the screen.
//
// Written 29 December 2026 by the build lane on 9af8de9.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/month.dart';
import 'package:resus_rota/src/ui/month_table.dart';
import 'package:resus_rota/src/ui/rota.dart';

DepartmentConfig _department({int doctors = 4, int target = 14}) =>
    DepartmentConfig(
      id: 'dept-lines',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: <int, List<String>>{
        for (var d = 1; d <= 7; d++) d: const ['A'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
      ],
      doctors: [
        for (var i = 1; i <= doctors; i++)
          Doctor(id: 'doc-$i', name: 'Dr $i', targetShifts: target),
      ],
      confirmedSteps: const {'hospital', 'codes', 'cover', 'limits', 'doctors'},
    );

Future<AppStore> _store(DepartmentConfig config) async {
  SharedPreferences.setMockInitialValues({});
  final store = AppStore();
  await store.load();
  await store.saveDepartment(config);
  await store.setActiveDepartment(config.id);
  return store;
}

Future<void> _pump(WidgetTester tester, AppStore store, Widget page) async {
  tester.view.physicalSize = const Size(1280, 2200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AppScope(
    store: store,
    child: MaterialApp(home: Scaffold(body: page)),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('a short month writes the 51 sentence once, and a full month '
      'writes it not at all', (tester) async {
    final short = _department(doctors: 2, target: 2);
    final shortStore = await _store(short);
    final shortMonth = RosterEngine(short, seed: 202612).generate(2026, 12);
    expect(shortMonth.report.shortfall, greaterThan(0),
        reason: 'the premise: this month is short');

    await _pump(
        tester, shortStore, MonthPage(schedule: shortMonth, embedded: true));
    expect(find.byKey(const Key('month-short-sentence')), findsOneWidget,
        reason: 'the sentence is written once on the month, not once per card');

    final full = _department(doctors: 4, target: 14);
    final fullStore = await _store(full);
    final fullMonth = RosterEngine(full, seed: 202612).generate(2026, 12);
    await _pump(tester, fullStore, MonthPage(schedule: fullMonth, embedded: true));
    expect(find.byKey(const Key('month-short-sentence')), findsNothing,
        reason: 'a full month carries no shortfall sentence');
  });

  testWidgets('Rota shows an approved month, and says so when there is none',
      (tester) async {
    final config = _department();
    final store = await _store(config);
    final month = RosterEngine(config, seed: 202612).generate(2026, 12);

    await _pump(
        tester,
        store,
        RotaTab(
          config: config,
          approved: null,
          label: 'December 2026',
          onShiftMonth: (_) {},
        ));
    expect(find.textContaining('approved'), findsWidgets,
        reason: 'the screen says the month is not approved');
    expect(find.byType(MonthTable), findsNothing,
        reason: 'a month that is not approved has no grid to read');

    await _pump(
        tester,
        store,
        RotaTab(
          config: config,
          approved: month,
          label: 'December 2026',
          onShiftMonth: (_) {},
        ));
    expect(find.byType(MonthTable), findsOneWidget,
        reason: 'the approved month is the grid the head reads');
  });
}
