import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/theme/theme.dart';
import 'package:resus_rota/src/ui/today.dart';
import 'package:resus_rota/src/ui/widgets.dart';

/// His decision, 24 December: the rebuild button leaves Today, a link that
/// opens the month takes its place, and the rebuild itself stays on the month
/// screen. Three facts, each measured rather than eyeballed: the link is on
/// Today, the button is not, and the link hands the shell the door.
void main() {
  DepartmentConfig department() => const DepartmentConfig(
        id: 'dept-door',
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

  Widget host(Widget child) => MaterialApp(
        theme: paletteById('clinical_navy').toThemeData(),
        home: Scaffold(body: child),
      );

  testWidgets('a month that exists but is not approved says so', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveDepartment(department());
    await store.setActiveDepartment('dept-door');
    final built = RosterEngine(department(), seed: 202612).generate(2026, 12);

    await tester.pumpWidget(host(TodayScreen(
      header: const SizedBox.shrink(),
      store: store,
      config: department(),
      schedule: null,
      draftMonth: built,
      month: DateTime(2026, 12),
      now: () => DateTime(2026, 12, 15, 9, 0),
    )));
    await tester.pump();
    final l = L10n.of(tester.element(find.byType(TodayScreen)));

    // The sentence names the month today falls in, not the month in the bar.
    expect(
        find.text(
            l.t('todayDraftMonth').replaceAll('{month}', l.month(built.month))),
        findsOneWidget,
        reason: 'a built month waiting for approval is not "not built"');
    expect(find.text(l.t('todayNoMonth')), findsNothing,
        reason: 'the not-built sentence belongs to the case where nothing exists');

    await tester.pumpWidget(host(TodayScreen(
      key: const ValueKey('empty'),
      header: const SizedBox.shrink(),
      store: store,
      config: department(),
      schedule: null,
      month: DateTime(2026, 12),
      now: () => DateTime(2026, 12, 15, 9, 0),
    )));
    await tester.pump();
    expect(find.text(l.t('todayNoMonth')), findsOneWidget);
  });

  testWidgets('Today carries the door to the month, not the rebuild button',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveDepartment(department());
    await store.setActiveDepartment('dept-door');

    var doors = 0;
    await tester.pumpWidget(host(TodayScreen(
      header: const SizedBox.shrink(),
      store: store,
      config: department(),
      schedule: RosterEngine(department(), seed: 202612).generate(2026, 12),
      month: DateTime(2026, 12),
      now: () => DateTime(2026, 12, 15, 9, 0),
      onOpenMonth: () => doors++,
    )));
    await tester.pump();

    final l = L10n.of(tester.element(find.byType(TodayScreen)));

    // 1. The link is on Today, and it says what it opens.
    // The door is the same door: one line with the month's own name on it. It
    // used to be a TextButton inside a card; the card became the line, so the
    // test follows the key rather than the widget type.
    final door = find.byKey(const Key('open-month'));
    expect(door, findsOneWidget,
        reason: 'Today carries an "open the month" link');
    expect(find.text(l.t('openMonth')), findsOneWidget,
        reason: 'the door says what it opens');

    // 2. The rebuild button is gone from Today: not the button, not its label.
    expect(find.widgetWithText(FilledButton, l.t('regenerate')), findsNothing,
        reason: 'the rebuild button does not live on Today');
    expect(find.text(l.t('regenerate')), findsNothing,
        reason: 'not even its label is left behind');

    // 3. The link reaches the shell. The shell turns this callback into the
    //    month tab; what is measured here is that the tap produces it.
    await tester.tap(door);
    await tester.pump();
    expect(doors, 1, reason: 'the tap asked the shell for the month screen');
  });
}
