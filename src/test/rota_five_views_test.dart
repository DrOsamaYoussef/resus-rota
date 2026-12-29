// Map line 8: the five Rota views, with the shift code as the column.
//
// State 1 was in scope and the other four were named as later. This measures
// all five: each one renders its own thing, and switching to it keeps the
// approved month on screen instead of emptying it.
//
// Written 29 December 2026 by the build lane on c1c7eb4.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/month_table.dart';
import 'package:resus_rota/src/ui/rota.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-views',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {
        1: ['A'], 2: ['A'], 3: ['A'], 4: ['A'], 5: ['A'], 6: ['A'], 7: ['A'],
      },
      shiftCodes: [
        ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
      ],
      doctors: [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
      ],
      confirmedSteps: {'hospital', 'codes', 'cover', 'limits', 'doctors'},
    );

Future<(AppStore, MonthSchedule)> _ready() async {
  SharedPreferences.setMockInitialValues({});
  final store = AppStore();
  await store.load();
  final config = _department();
  await store.saveDepartment(config);
  await store.setActiveDepartment(config.id);
  final month = RosterEngine(config, seed: 202612).generate(2026, 12);
  return (store, month);
}

Future<void> _pump(
    WidgetTester tester, AppStore store, MonthSchedule month) async {
  tester.view.physicalSize = const Size(1280, 2200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AppScope(
    store: store,
    child: MaterialApp(
      home: Scaffold(
        body: RotaTab(
          config: _department(),
          approved: month,
          label: 'December 2026',
          onShiftMonth: (_) {},
        ),
      ),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _tapView(WidgetTester tester, String label) async {
  final chip = find.text(label);
  expect(chip, findsWidgets, reason: 'the switcher offers "$label"');
  await tester.tap(chip.first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  testWidgets('each of the five views renders its own reading of the month',
      (tester) async {
    final (store, month) = await _ready();
    await _pump(tester, store, month);

    expect(find.byType(MonthTable), findsOneWidget);
    expect(tester.widget<MonthTable>(find.byType(MonthTable)).dates.length, 31,
        reason: 'the grid is every day of December');

    await _tapView(tester, 'Week');
    expect(find.byType(MonthTable), findsOneWidget,
        reason: 'the week is drawn on the same table');
    expect(tester.widget<MonthTable>(find.byType(MonthTable)).dates.length, 7,
        reason: 'a week is seven days');

    await _tapView(tester, 'Day');
    expect(find.byType(MonthTable), findsNothing,
        reason: 'the day view is one day, not a grid');

    await _tapView(tester, 'Doctor');
    expect(find.text('Dr One'), findsWidgets,
        reason: 'the doctor view names the doctor it is showing');
    expect(find.byType(MonthTable), findsNothing);

    await _tapView(tester, 'Code');
    expect(find.byType(MonthTable), findsNothing,
        reason: 'the code view is codes across, not days across');
    expect(find.text('A'), findsWidgets,
        reason: 'the department code is the column header');

    await _tapView(tester, 'Grid');
    expect(find.byType(MonthTable), findsOneWidget,
        reason: 'the switcher is not one-way');
  });
}
