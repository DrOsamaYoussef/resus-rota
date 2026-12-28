// The finished shift says so to a reader who cannot see the fade.
//
// His specification of 21 December: the row that has finished is faded, with no
// word, no note, no chip frame. That is what the eye gets, and it stays. A day
// can carry two posts of one code - the night that began yesterday and tonight's
// night - so the fade and the order are the only thing telling them apart on
// screen. This test holds the other half: the row that finished announces
// itself as ended, and no other row does.
//
// The visible side is asserted too: no text inside that row says "ended", so the
// label cannot have been smuggled in as a word.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/today.dart';

void main() {
  DepartmentConfig department() => const DepartmentConfig(
        id: 'dept-ended',
        name: 'Emergency Department',
        hospital: 'Rev I Hospital',
        headName: 'Dr Head',
        weekendDays: [6, 7],
        coverage: {
          1: ['A', 'B', 'C'],
          2: ['A', 'B', 'C'],
          3: ['A', 'B', 'C'],
          4: ['A', 'B', 'C'],
          5: ['A', 'B', 'C'],
          6: ['A', 'B', 'C'],
          7: ['A', 'B', 'C'],
        },
        shiftCodes: [
          ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, label: 'Day'),
          ShiftCode(
              code: 'B', startMin: 15 * 60, endMin: 23 * 60, label: 'Evening'),
          ShiftCode(
              code: 'C', startMin: 23 * 60, endMin: 7 * 60, label: 'Night'),
        ],
        doctors: [
          Doctor(id: 'doc-one', name: 'Dr Alpha', targetShifts: 21),
          Doctor(id: 'doc-two', name: 'Dr Beta', targetShifts: 21),
          Doctor(id: 'doc-three', name: 'Dr Gamma', targetShifts: 21),
        ],
      );

  testWidgets('the finished shift announces itself, and only it', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = AppStore();
    await store.load();
    await store.saveDepartment(department());
    await store.setActiveDepartment('dept-ended');
    final schedule =
        RosterEngine(department(), seed: 202612).generate(2026, 12);

    final handle = tester.ensureSemantics();
    await tester.pumpWidget(AppScope(
      store: store,
      child: MaterialApp(
        home: Scaffold(
          body: TodayScreen(
            header: const SizedBox.shrink(),
            store: store,
            config: department(),
            schedule: schedule,
            month: DateTime(2026, 12),
            now: () => DateTime(2026, 12, 15, 12, 43),
          ),
        ),
      ),
    ));
    await tester.pump();

    // At 12:43 the night that began yesterday is the row that has finished.
    final ended = find.byKey(const Key('on-duty-ended'));
    expect(ended, findsOneWidget,
        reason: 'one row has finished at this hour, and the screen fades it');

    // The label rides inside the fade: the key stays where the design's own
    // tests address it, and the screen reader gets the label from the node
    // wrapped around the row.
    final said = tester
            .widget<Semantics>(
                find.descendant(of: ended, matching: find.byType(Semantics)).first)
            .properties
            .label ??
        '';
    // ignore: avoid_print
    print('SPOKEN for the finished row: "$said"');
    expect(said, contains('C'), reason: 'the code it carries');
    expect(said, contains('23:00'), reason: 'its window, so the two nights of '
        'the same code cannot be confused');
    expect(said, contains(const L10n(Locale('en'), {}).t('ended')),
        reason: 'and the word that says it has finished');

    // No other row says it: exactly one node in the card carries the word.
    final nodes = find.byWidgetPredicate((w) => w is Semantics).evaluate();
    var withEnded = 0;
    for (final element in nodes) {
      final widget = element.widget as Semantics;
      if ((widget.properties.label ?? '').contains(
          const L10n(Locale('en'), {}).t('ended'))) {
        withEnded++;
      }
    }
    expect(withEnded, 1,
        reason: 'the label is on the finished row only, not on the card');

    // The visible side is untouched: no word inside the faded row, and the fade
    // is still the design's 0.45.
    expect(find.descendant(of: ended, matching: find.textContaining('ended')),
        findsNothing,
        reason: 'his specification: a faded row with no word on it');
    final opacity = tester.widget<Opacity>(ended);
    expect(opacity.opacity, 0.45, reason: 'the design fade, unchanged');

    handle.dispose();
  });
}
