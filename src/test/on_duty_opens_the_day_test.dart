import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/today.dart';

/// The On duty card was a card with no door.
///
/// Root cause: the card drew the day's rows and nothing on it was tappable, so
/// the only way to see the rest of the day was the month grid. What it affected:
/// Today, the screen he opens first. The card opens a sheet now with every post
/// of the day, who holds it and the clock it runs (his decision, 27 December).
void main() {
  DepartmentConfig department() => DepartmentConfig(
        id: 'dept-duty',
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

  testWidgets('tapping On duty opens the day', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    final config = department();
    await store.saveDepartment(config);
    await store.setActiveDepartment(config.id);
    final month = RosterEngine(config, seed: 202702).generate(2026, 12);
    await store.saveMonthForActive(month);
    await store.approveActive(store.monthFor(2026, 12)!,
        overrideReason: 'test fixture');

    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(AppScope(
      store: store,
      child: MaterialApp(
        home: Scaffold(
          body: TodayScreen(
            header: const SizedBox.shrink(),
            store: store,
            config: config,
            schedule: store.monthFor(2026, 12),
            now: () => DateTime(2026, 12, 15, 9, 0),
          ),
        ),
      ),
    ));
    // Today runs a clock, so there is always a frame pending: pump, do not
    // settle.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    final open = find.byKey(const Key('on-duty-open'));
    expect(open, findsOneWidget);

    await tester.tap(open);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // The sheet carries every post of the day, with its window.
    final day = store.monthFor(2026, 12)!.days['2026-12-15']!;
    expect(day.length, greaterThan(0));
    for (final slot in day) {
      expect(
        find.byKey(ValueKey('day-sheet-${slot.code}-${slot.doctorId}')),
        findsOneWidget,
        reason: 'the sheet lists ${slot.code}',
      );
    }
    expect(find.textContaining('08:00'), findsWidgets,
        reason: 'the sheet carries the clock each post runs');
  });
}
