// His decision of 28 December 2026: «المهم يدل علي عدد الاطباء مش البوستات».
//
// The strip under On duty showed the cover ratio - filled cover posts over
// required ones (today.dart:1103-1105, drawn at :1155) - so a day with five
// doctors working read "4/4" and the head counted five. The number is now the
// doctors with a shift that day, cover and surplus alike, which is the same list
// the day sheet shows.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/today.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-strip',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {
        1: ['A', 'A*', 'B*', 'C'],
        2: ['A', 'A*', 'B*', 'C'],
        3: ['A', 'A*', 'B*', 'C'],
        4: ['A', 'A*', 'B*', 'C'],
        5: ['A', 'A*', 'B*', 'C'],
        6: ['A', 'A*', 'B*', 'C'],
        7: ['A', 'A*', 'B*', 'C'],
      },
      shiftCodes: [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, label: 'Morning'),
        ShiftCode(code: 'A*', startMin: 11 * 60, endMin: 19 * 60, label: 'Late'),
        ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, label: 'Evening'),
        ShiftCode(code: 'C', startMin: 23 * 60, endMin: 7 * 60, label: 'Night'),
      ],
      doctors: [
        Doctor(id: 'doc-a', name: 'Dr Alpha', targetShifts: 8),
        Doctor(id: 'doc-b', name: 'Dr Beta', targetShifts: 8),
        Doctor(id: 'doc-c', name: 'Dr Gamma', targetShifts: 8),
        Doctor(id: 'doc-d', name: 'Dr Delta', targetShifts: 8),
        Doctor(id: 'doc-e', name: 'Dr Epsilon', targetShifts: 8),
      ],
    );

/// Four cover posts on the 27th, and one more doctor on a surplus post: five
/// doctors working, four posts of cover.
MonthSchedule _month() => MonthSchedule(
      year: 2026,
      month: 12,
      days: {
        '2026-12-27': [
          Slot(code: 'A', doctorId: 'doc-a'),
          Slot(code: 'A*', doctorId: 'doc-b'),
          Slot(code: 'B*', doctorId: 'doc-c'),
          Slot(code: 'C', doctorId: 'doc-d'),
          Slot(code: 'A', doctorId: 'doc-e'),
        ],
      },
      report: const GenerationReport(required: 4, filled: 5),
      state: MonthState.approved,
    );

void main() {
  testWidgets('the strip counts doctors, not cover posts', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppScope(
      store: store,
      child: MaterialApp(
        home: Scaffold(
          body: TodayScreen(
            header: const SizedBox.shrink(),
            store: store,
            config: _department(),
            schedule: _month(),
            now: () => DateTime(2026, 12, 27, 12, 0),
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 50));

    final strip = find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == '_SevenDaysCard');
    expect(strip, findsOneWidget);
    expect(
        find.descendant(of: strip, matching: find.text('5')), findsOneWidget,
        reason: 'five doctors have a shift on the 27th, so the day says 5');
    expect(find.text('4/4'), findsNothing,
        reason: 'the cover ratio is not what the head counts');
  });
}
