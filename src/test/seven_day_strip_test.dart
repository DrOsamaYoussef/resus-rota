import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/theme/theme.dart';
import 'package:resus_rota/src/ui/month_table.dart';
import 'package:resus_rota/src/ui/widgets.dart';
import 'package:resus_rota/src/ui/today.dart';

/// The seven-day strip names a day, and the month must answer with that day:
/// the column revealed, the day marked, and the month tab selected.
///
/// Each check names one thing a reader would notice if it broke: a month that
/// opens on the first of the month when a day was asked for, a day that is
/// marked but scrolled off the screen on a phone, and a tap that changes tab
/// and forgets which day it came from.
void main() {
  DepartmentConfig department() => const DepartmentConfig(
        id: 'dept-strip',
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

  MonthSchedule month() =>
      RosterEngine(department(), seed: 202612).generate(2026, 12);

  Widget host(Widget child) => MaterialApp(
        theme: paletteById('clinical_navy').toThemeData(),
        home: Scaffold(body: child),
      );

  testWidgets('the month opens on the day it was asked for, and marks it',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final schedule = month();
    final dates = [for (final key in schedule.orderedDates) parseDateKey(key)];
    final asked = DateTime(2026, 12, 20);

    await tester.pumpWidget(host(MonthTable(
      schedule: schedule,
      config: department(),
      dates: dates,
      focusDay: asked,
    )));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    // The day header is a fixed-height Column and the test font is taller than
    // Roboto, so it overflows by 4px here and never on a device. The subject
    // here is the focus, not the font.

    // 1. The day is marked, and the mark is found by its own key: a colour
    // count can show a mark exists, but only a key can show that none does.
    expect(find.byKey(const ValueKey('focused-day-head')), findsOneWidget,
        reason: 'the day asked for is marked in the header, and once');

    // 2. The day is on the screen, not scrolled off it. This is the whole
    // point of the reveal: the column's own offset is inside what the table
    // can show.
    final scrollables = find.descendant(
        of: find.byType(MonthTable), matching: find.byType(Scrollable));
    final horizontal = tester
        .widgetList<Scrollable>(scrollables)
        .where((s) => s.axisDirection == AxisDirection.right)
        .length;
    expect(horizontal, greaterThan(0),
        reason: 'the grid scrolls sideways, so the reveal has something to move');
    final state = tester.state<ScrollableState>(scrollables.last);
    final pixels = state.position.pixels;
    final viewport = state.position.viewportDimension;
    final index = dates.indexWhere((d) => d.day == 20);
    final cellLeft = index * 34.0; // the open cell width; folded is 27.0
    expect(cellLeft, greaterThanOrEqualTo(pixels),
        reason: 'the day asked for starts inside the visible window');
    expect(cellLeft, lessThanOrEqualTo(pixels + viewport),
        reason: 'the day asked for starts inside the visible window');
  });


  testWidgets('with no day asked for, the month opens where the reader is',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final schedule = month();
    final dates = [for (final key in schedule.orderedDates) parseDateKey(key)];

    // This is the path the new link on Today takes: it carries no day. Today
    // is the 24th, which is in this month, so the table must open on it.
    await tester.pumpWidget(host(MonthTable(
      schedule: schedule,
      config: department(),
      dates: dates,
      focusDay: null,
      now: DateTime(2026, 12, 24, 9, 0),
    )));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final state = tester.state<ScrollableState>(find
        .descendant(of: find.byType(MonthTable), matching: find.byType(Scrollable))
        .last);
    final position = state.position;
    final index = dates.indexWhere((d) => d.day == 24);
    final expected =
        (index * 34.0).clamp(position.minScrollExtent, position.maxScrollExtent);
    expect(position.pixels, closeTo(expected, 0.6),
        reason: 'the table opened on today\'s column, not on the first one');

    // And nothing is marked: no cell carries the mark's key, which is the half
    // a colour count could never prove.
    expect(find.byKey(const ValueKey('focused-day-head')), findsNothing,
        reason: 'no day is marked when none was asked for');

    // A month that does not hold today opens where it begins. A fresh key, so
    // this is a new State and initState runs again - the opening column is
    // decided there.
    await tester.pumpWidget(host(MonthTable(
      key: const ValueKey('march'),
      schedule: schedule,
      config: department(),
      dates: dates,
      focusDay: null,
      now: DateTime(2027, 3, 5, 9, 0),
    )));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final state2 = tester.state<ScrollableState>(find
        .descendant(of: find.byType(MonthTable), matching: find.byType(Scrollable))
        .last);
    expect(state2.position.pixels, 0,
        reason: 'a month without today in it opens on its first column');
  });

  testWidgets('a strip tap carries its day into the month', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveDepartment(department());
    await store.setActiveDepartment('dept-strip');

    DateTime? opened;
    final schedule = month();
    // The month header is a fixed-height Column; the test font is taller than
    // Roboto, so it overflows by 4px here and never on a device. The subject of
    // this test is the focus, not the font, so the overflow is taken and
    // discarded rather than asserted away.
    await tester.pumpWidget(host(TodayScreen(
      header: const SizedBox.shrink(),
      store: store,
      config: department(),
      schedule: schedule,
      month: DateTime(2026, 12),
      now: () => DateTime(2026, 12, 15, 9, 0),
      onOpenDay: (day) => opened = day,
    )));
    await tester.pump();

    // The fourth cell of the strip is three days after today.
    // The strip's cells carry the day number; tapping the number taps the
    // cell's own InkWell, which is the thing a thumb hits.
    await tester.tap(find.text('18'));
    await tester.pump();

    expect(opened, isNotNull, reason: 'the tap handed a day to the shell');
    expect(opened, DateTime(2026, 12, 18),
        reason: 'the day handed over is the cell that was tapped, not today');
  });
}

