// A mouse drags as a finger does.
//
// His decision of 26 December 2026: «نفس الشغل على الموبايل هو اللي على الويب» -
// the same work on the phone is the work on the web. The month's table scrolls
// sideways with a finger and moved nothing under a mouse drag, because
// Flutter's default ScrollBehavior leaves PointerDeviceKind.mouse out of
// dragDevices. The app's theme now carries AppScrollBehavior, and this test
// measures the three things that decision rests on: the mouse scrolls the
// table, the finger still scrolls it, and a vertical list still scrolls by
// mouse drag.

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/theme/theme.dart';
import 'package:resus_rota/src/ui/month_table.dart';

void main() {
  Future<AppStore> freshStore() async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    return store;
  }

  DepartmentConfig department() => const DepartmentConfig(
        id: 'dept-drag',
        name: 'Emergency Department',
        hospital: 'Example Hospital',
        headName: 'Dr Head',
        weekendDays: [6, 7],
        coverage: {1: ['A'], 2: ['A'], 3: ['A'], 4: ['A'], 5: ['A'], 6: ['A'], 7: ['A']},
        shiftCodes: [
          ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
        ],
        doctors: [
          Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
        ],
      );

  MonthSchedule month() {
    final days = <String, List<Slot>>{};
    for (var d = 1; d <= 31; d++) {
      days['2026-12-${d.toString().padLeft(2, '0')}'] = const <Slot>[];
    }
    return MonthSchedule(
      year: 2026,
      month: 12,
      days: days,
      report: const GenerationReport(required: 31, filled: 0),
      terms: const MonthTerms(numbers: {'doc-one': 14}),
      solverVersion: 'test',
    );
  }

  Widget table(AppStore store) => MaterialApp(
        scrollBehavior: const AppScrollBehavior(),
        home: Scaffold(
          body: MonthTable(
            schedule: month(),
            config: department(),
            dates: [for (final key in month().orderedDates) parseDateKey(key)],
            focusDay: DateTime(2026, 12, 1),
            onEditCell: (a, b) {},
            onEditNumber: (a) {},
          ),
        ),
      );

  double horizontalPixels(WidgetTester tester) {
    final found = find.byType(Scrollable);
    for (var i = 0; i < found.evaluate().length; i++) {
      final st = tester.state<ScrollableState>(found.at(i));
      if (st.position.axis == Axis.horizontal) return st.position.pixels;
    }
    return -1;
  }

  test('the behaviour keeps the finger and adds the mouse', () {
    const b = AppScrollBehavior();
    expect(b.dragDevices.contains(PointerDeviceKind.mouse), isTrue);
    expect(b.dragDevices.contains(PointerDeviceKind.touch), isTrue);
    expect(b.dragDevices.contains(PointerDeviceKind.trackpad), isTrue);
  });

  testWidgets('a mouse drag moves the month table at 344 wide', (tester) async {
    tester.view.physicalSize = const Size(344, 882);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(table(await freshStore()));
    await tester.pump();
    expect(horizontalPixels(tester), 0.0, reason: 'the table starts at day one');

    await tester.drag(find.byType(MonthTable), const Offset(-220, 0),
        kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();

    expect(horizontalPixels(tester), greaterThan(0),
        reason: 'a mouse drag has to move the table, not only a finger');
  });

  testWidgets('a finger drag still moves the month table at 344 wide',
      (tester) async {
    tester.view.physicalSize = const Size(344, 882);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(table(await freshStore()));
    await tester.pump();

    await tester.drag(find.byType(MonthTable), const Offset(-220, 0),
        kind: PointerDeviceKind.touch);
    await tester.pumpAndSettle();

    expect(horizontalPixels(tester), greaterThan(0),
        reason: 'adding the mouse must not take the finger away');
  });

  testWidgets('a mouse drag still scrolls a vertical list', (tester) async {
    tester.view.physicalSize = const Size(344, 882);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      scrollBehavior: const AppScrollBehavior(),
      home: Scaffold(
        body: ListView(
          children: [
            for (var i = 0; i < 60; i++)
              SizedBox(height: 48, child: Text('row $i')),
          ],
        ),
      ),
    ));
    await tester.pump();
    final st = tester.state<ScrollableState>(find.byType(Scrollable).first);
    expect(st.position.pixels, 0.0);

    await tester.drag(find.byType(ListView), const Offset(0, -300),
        kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();

    expect(st.position.pixels, greaterThan(0),
        reason: 'a mouse drag scrolls a list up, as it scrolls a table across');
  });
}
