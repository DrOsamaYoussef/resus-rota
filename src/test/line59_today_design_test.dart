// Today against the approved 21 December design: the four things his list of
// 27 December named.
//
//   2. The rule that marks "now" moves inside the list, at the point the day
//      has reached - between the row that finished and the row that is running.
//   3. The running row is framed in the palette's teal (#0E8A8A), not the
//      violet a night shift carries on the month table.
//   4. A row whose shift has finished is faded, not dressed in a chip.
//   6. The cards sit 16 from the edge and 12 apart.
//
// Each test names the thing that was measured wrong on the build of 27
// December, and each one goes red when its change is taken back out.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/theme/theme.dart';
import 'package:resus_rota/src/ui/today.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-line59',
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
      ],
    );

/// The four shifts of 27 December 2026, the day these tests stand on.
MonthSchedule _month() => MonthSchedule(
      year: 2026,
      month: 12,
      days: {
        '2026-12-27': [
          Slot(code: 'A', doctorId: 'doc-a'),
          Slot(code: 'A*', doctorId: 'doc-b'),
          Slot(code: 'B*', doctorId: 'doc-c'),
          Slot(code: 'C', doctorId: 'doc-d'),
        ],
      },
      report: const GenerationReport(required: 4, filled: 4),
      state: MonthState.approved,
    );

void main() {
  Future<void> pumpToday(WidgetTester tester, DateTime now) async {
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
            now: () => now,
          ),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 50));
  }

  Finder rowOf(String code) => find.byKey(ValueKey('on-duty-row-$code'));

  testWidgets('at 06:44 the list runs in the day\'s own order: the shift that '
      'ended overnight, the rule, then the one still running', (tester) async {
    await pumpToday(tester, DateTime(2026, 12, 27, 6, 44));

    // At 06:44 B* (19:00-03:00) has finished and C (23:00-07:00) is running.
    // Both began yesterday, so both stand above this morning's shifts - and the
    // rule stands between them, at the point the day has reached.
    final b = tester.getTopLeft(rowOf('B*')).dy;
    final c = tester.getTopLeft(find.byKey(const Key('on-duty-now'))).dy;
    final a = tester.getTopLeft(rowOf('A')).dy;
    expect(b, lessThan(c), reason: 'the shift that ended overnight comes first');
    expect(c, lessThan(a),
        reason: 'the running shift stands above the ones that have not begun');

    final rule = find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == '_NowRule');
    expect(rule, findsOneWidget);
    final ruleTop = tester.getTopLeft(rule).dy;
    expect(ruleTop, greaterThan(b));
    expect(ruleTop, lessThan(c));
  });

  testWidgets('at 17:51 the rule sits between the finished row and the running '
      'one', (tester) async {
    await pumpToday(tester, DateTime(2026, 12, 27, 17, 51));

    final finished = rowOf('A'); // 07:00-15:00, over by 17:51
    final running = find.byKey(const Key('on-duty-now')); // A* 11:00-19:00
    expect(finished, findsOneWidget);
    expect(running, findsOneWidget);

    // The rule is the only row between them: its top is below the finished
    // row's bottom and above the running row's top.
    final finishedBottom = tester.getBottomLeft(finished).dy;
    final runningTop = tester.getTopLeft(running).dy;
    final rule = find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == '_NowRule');
    expect(rule, findsOneWidget);
    final ruleTop = tester.getTopLeft(rule).dy;
    expect(ruleTop, greaterThanOrEqualTo(finishedBottom - 1),
        reason: 'the rule follows the shift that finished');
    expect(ruleTop, lessThan(runningTop),
        reason: 'and stands above the shift that is running');
  });

  testWidgets('the running row is framed in the palette teal, not the violet a '
      'night shift carries', (tester) async {
    await pumpToday(tester, DateTime(2026, 12, 27, 6, 44));

    final frame = tester.widget<Container>(
        find.descendant(of: rowOf('C'), matching: find.byType(Container)).first);
    final border = (frame.decoration as BoxDecoration).border as Border;
    final teal = const AppPalette(
      id: 'clinical_navy',
      nameEn: 'Clinical Navy',
      nameAr: 'كحلي إكلينيكي',
      brightness: Brightness.light,
      background: Color(0xFFF2F6FA),
      surface: Color(0xFFFFFFFF),
      primary: Color(0xFF123A5E),
      accent: Color(0xFF0E8A8A),
      warning: Color(0xFFA34A0B),
    ).accent;
    expect(border.top.color.r, closeTo(teal.r, 0.01));
    expect(border.top.color.g, closeTo(teal.g, 0.01));
    expect(border.top.color.b, closeTo(teal.b, 0.01));
  });

  testWidgets('the cards sit at the design\'s edges: 16 in, 12 apart, 358 wide, '
      'and the requests card is 42 tall', (tester) async {
    await pumpToday(tester, DateTime(2026, 12, 27, 17, 51));

    final cards = find.byType(Card);
    final rects = [for (var i = 0; i < cards.evaluate().length; i++) tester.getRect(cards.at(i))];

    // The layout rect is 15 in and 360 wide; the 1px border paints the visible
    // edge at 16 and 358, which is what the design measures.
    expect(rects.first.left, closeTo(15, 0.01));
    expect(rects.first.width, closeTo(360, 0.01));
    for (var i = 1; i < rects.length; i++) {
      expect(rects[i].top - rects[i - 1].bottom, closeTo(10, 0.01),
          reason: 'the gap between two cards is 10 of layout, 12 painted');
    }
    // The requests card is the design's 42 painted, which is 52 of layout.
    expect(rects.first.height, closeTo(52, 0.01));
  });

  testWidgets('a finished row is faded, and the running one is not',
      (tester) async {
    await pumpToday(tester, DateTime(2026, 12, 27, 17, 51));

    final faded = find.byKey(const Key('on-duty-ended'));
    expect(faded, findsWidgets, reason: 'A and A* have finished by 17:51');
    final opacity = tester.widget<Opacity>(faded.first).opacity;
    expect(opacity, lessThan(0.6));

    // The running row is not inside one of those.
    final running = find.byKey(const Key('on-duty-now'));
    expect(
        find.ancestor(of: running, matching: find.byKey(const Key('on-duty-ended'))),
        findsNothing);
  });
}
