import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/setup.dart';

/// The debt from item 1, paid: the panel's control is not only drawn, it writes.
///
/// panel_rules_reach_month_test proves a value in the department reaches the
/// month. This proves the other half - that tapping the control on the Rules tab
/// calls that path - because a stepper that draws and does nothing is exactly
/// the defect item 1 exists to close, only facing the other way.
DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-ed',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Alpha',
      headTitle: 'Consultant',
      weekendDays: [5, 6],
      coverage: {
        1: ['A', 'B*'],
        2: ['A', 'B*'],
        3: ['A', 'B*'],
        4: ['A', 'B*'],
        5: ['A', 'B*'],
        6: ['A', 'B*'],
        7: ['A', 'B*'],
      },
      shiftCodes: [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, night: true),
      ],
      doctors: [
        Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 10),
        Doctor(id: 'doc-beta', name: 'Dr Beta', targetShifts: 10),
      ],
      settingsVersion: 2,
    );

void main() {
  // The words the page draws, taken from the app's own map rather than typed
  // here, so a changed label does not silently stop finding the control.
  const en = L10n(Locale('en'), <String, String>{});

  testWidgets('tapping the overtime share stepper writes it to the department',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = AppStore();
    await store.load();
    await store.saveDepartment(_department());

    await tester.pumpWidget(AppScope(
      store: store,
      child: const MaterialApp(home: SetupPage()),
    ));
    await tester.pumpAndSettle();

    // The Rules tab.
    await tester.tap(find.widgetWithText(Tab, en.t('rules')));
    await tester.pumpAndSettle();

    // Down to the control. The tab is a list, so it has to be scrolled to the
    // way a person would scroll to it.
    final label = find.text(en.t('overtimeAcceptPercent'));
    await tester.scrollUntilVisible(
      label,
      240,
      // The first Scrollable under a TabBarView is the PageView's own, which
      // scrolls sideways between tabs. The tab's list is the last one, so the
      // scroll goes to it; taking .first scrolled the tabs and never reached
      // the control.
      scrollable: find
          .descendant(
              of: find.byType(TabBarView), matching: find.byType(Scrollable))
          .last,
    );
    await tester.pumpAndSettle();
    expect(label, findsOneWidget,
        reason: 'the share is a control on the Rules tab, not a hidden field');

    // The minus side of the stepper in that card. Unset reads as 100, so one
    // tap takes it to 99 - a value the panel chose, not the one the code
    // invented.
    final card = find.ancestor(of: label, matching: find.byType(Card));
    await tester.tap(
        find.descendant(of: card, matching: find.byIcon(Icons.remove_circle_outline)));
    await tester.pumpAndSettle();

    expect(store.activeDepartment!.rules.overtimeAcceptPercent, 99,
        reason: 'the tap reached the stored department, which is the same path '
            'a month is built from');
  });

  testWidgets('the overtime days card says what an empty list means',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = AppStore();
    await store.load();
    await store.saveDepartment(_department());

    await tester.pumpWidget(AppScope(
      store: store,
      child: const MaterialApp(home: SetupPage()),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(Tab, en.t('rules')));
    await tester.pumpAndSettle();

    final empty = find.text(en.t('noOvertimeDays'));
    await tester.scrollUntilVisible(
      empty,
      240,
      // The first Scrollable under a TabBarView is the PageView's own, which
      // scrolls sideways between tabs. The tab's list is the last one, so the
      // scroll goes to it; taking .first scrolled the tabs and never reached
      // the control.
      scrollable: find
          .descendant(
              of: find.byType(TabBarView), matching: find.byType(Scrollable))
          .last,
    );
    await tester.pumpAndSettle();

    expect(empty, findsOneWidget,
        reason: 'an empty overtime-days card says the per-doctor allowance '
            'applies instead of looking like a feature that is missing');
    expect(find.text(en.t('addOvertimeDay')), findsOneWidget);
  });
}
