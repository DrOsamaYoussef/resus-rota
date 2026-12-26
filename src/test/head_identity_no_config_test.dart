// The head's identity dialog must never close on a save that wrote nothing.
//
// The dialog asks for the name the approval is recorded under. Save refuses an
// empty name and says so. It used to do the opposite for a store with no
// department: the dialog closed, the name was dropped on the floor, and the
// head was left with a screen that looked like his decision had been taken.
// Nothing had been written, and nothing said so.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/month.dart';

MonthSchedule _draftMonth() => MonthSchedule(
      year: 2026,
      month: 12,
      days: {
        '2026-12-01': [Slot(code: 'A', doctorId: 'doc-alpha')],
      },
      report: const GenerationReport(required: 1, filled: 1),
      state: MonthState.draft,
    );

void main() {
  testWidgets('with no department the identity dialog refuses and stays open',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    // No department: the store has nowhere to keep the head's name.
    expect(store.config, isNull);

    final month = _draftMonth();
    await tester.pumpWidget(AppScope(
      store: store,
      child: MaterialApp(home: MonthPage(schedule: month)),
    ));
    await tester.pumpAndSettle();

    final approve = find.text('Approve');
    expect(approve, findsWidgets, reason: 'a draft month offers Approve');
    await tester.ensureVisible(approve.first);
    await tester.pumpAndSettle();
    await tester.tap(approve.first);
    await tester.pumpAndSettle();

    expect(find.text('Who is approving?'), findsOneWidget,
        reason: 'a store with no head identity asks for one');

    await tester.enterText(find.byType(TextField).first, 'Dr Head');
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
        of: find.byType(AlertDialog), matching: find.text('Save')));
    await tester.pumpAndSettle();

    expect(find.text('Who is approving?'), findsOneWidget,
        reason: 'a save that cannot be recorded must not close the dialog');
    expect(find.textContaining('There is no department to save this under'),
        findsOneWidget,
        reason: 'and it has to say why, not close as if it had worked');
    expect(store.config, isNull, reason: 'and nothing was written');
  });
}
