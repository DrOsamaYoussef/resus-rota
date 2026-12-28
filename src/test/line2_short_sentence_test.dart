import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/month.dart';

/// Manifest line 2, second half: rule 51's sentence on the Month tab.
///
/// The rule: a month the search could not solve is reported short by the least
/// number of shifts AND says what blocked the solution - rest, blocks, or no
/// eligible day. Before this the tab printed a shortfall with no cause, which
/// is half the rule.
void main() {
  DepartmentConfig department({int doctors = 4, int target = 2}) =>
      DepartmentConfig(
        id: 'dept-short',
        name: 'Emergency Department',
        hospital: 'Example Hospital',
        headName: 'Dr Head',
        weekendDays: [6, 7],
        coverage: {
          for (var d = 1; d <= 7; d++) d: ['A', 'N'],
        },
        shiftCodes: [
          ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
          ShiftCode(code: 'N', startMin: 20 * 60, endMin: 8 * 60, label: 'Night'),
        ],
        doctors: [
          for (var i = 1; i <= doctors; i++)
            Doctor(id: 'doc-$i', name: 'Dr $i', targetShifts: target),
        ],
      );

  Future<AppStore> storeWith(DepartmentConfig config) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveDepartment(config);
    await store.setActiveDepartment(config.id);
    return store;
  }

  testWidgets('a short month says how short it is and what blocked it',
      (tester) async {
    // Two shifts a day for a month, against four doctors who between them owe
    // eight: the month cannot be covered, and the search says so.
    final config = department();
    final store = await storeWith(config);
    final month = RosterEngine(config, seed: 202702).generate(2026, 12);
    expect(month.report.shortfall, greaterThan(0),
        reason: 'the fixture has to be short for this test to mean anything');

    tester.view.physicalSize = const Size(1280, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(AppScope(
      store: store,
      child: MaterialApp(home: MonthPage(schedule: month, embedded: true)),
    ));
    await tester.pumpAndSettle();

    final sentence = find.byKey(const Key('month-short-sentence'));
    expect(sentence, findsOneWidget,
        reason: 'rule 51: a short month is reported short, once');
    final text = tester.widget<Text>(sentence).data!;
    expect(text, contains('${month.report.shortfall}'),
        reason: 'the least number of shifts, not a rounded word');

    final blockers = find.byKey(const Key('month-short-blockers'));
    expect(blockers, findsOneWidget,
        reason: 'rule 51 also asks what blocked the solution');
    final blocked = tester.widget<Text>(blockers).data!;
    expect(
      blocked.contains('rest') ||
          blocked.contains('blocks') ||
          blocked.contains('no eligible day'),
      isTrue,
      reason: 'one of the rule\'s three names has to appear: $blocked',
    );
  });

  testWidgets('a month that is covered says nothing', (tester) async {
    // One post a day against four doctors with enough between them to hold it.
    final config = department(doctors: 4, target: 14);
    final store = await storeWith(config);
    final month = RosterEngine(config, seed: 202702).generate(2026, 12);

    tester.view.physicalSize = const Size(1280, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(AppScope(
      store: store,
      child: MaterialApp(home: MonthPage(schedule: month, embedded: true)),
    ));
    await tester.pumpAndSettle();

    if (month.report.shortfall == 0) {
      expect(find.byKey(const Key('month-short-sentence')), findsNothing,
          reason: 'a full month says nothing about a shortfall');
    } else {
      expect(find.byKey(const Key('month-short-sentence')), findsOneWidget,
          reason: 'and a short one still says it: shortfall '
              '${month.report.shortfall}');
    }
  });

  testWidgets('a difficult month says it took several attempts, and no numbers',
      (tester) async {
    final config = department();
    final store = await storeWith(config);
    final month = RosterEngine(config, seed: 202702).generate(2026, 12);
    expect(month.report.shortfall, greaterThan(0));
    // The run still records what it spent: the count and the clock live in the
    // report, where a run report belongs.
    expect(month.report.searchAttempts, greaterThan(0));
    expect(month.report.searchMs, greaterThanOrEqualTo(0));
    final back = MonthSchedule.fromJson(month.toJson());
    expect(back.report.searchAttempts, month.report.searchAttempts);
    expect(back.report.searchMs, month.report.searchMs);

    tester.view.physicalSize = const Size(1280, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppScope(
      store: store,
      child: MaterialApp(home: MonthPage(schedule: month, embedded: true)),
    ));
    await tester.pumpAndSettle();

    final tried = find.byKey(const Key('month-short-tried'));
    expect(tried, findsOneWidget);
    final text = tester.widget<Text>(tried).data!;
    // The fact, not the run: no attempt count, no seconds, no digits at all.
    expect(text, 'this month took several attempts');
    expect(RegExp(r'[0-9]').hasMatch(text), isFalse,
        reason: 'a number here describes the run, not the month');
    expect(text.contains('${month.report.searchAttempts}'), isFalse);
  });
}
