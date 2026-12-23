import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/setup.dart';

/// Rule 42: the night window is the department's setting, and the app says when
/// nobody has chosen it.
///
/// The window has a default so a department is never blocked, but a default the
/// code supplies is not a decision: night feeds the consecutive-night limit, the
/// rest a night owes and the night count in fairness, so a fairness number built
/// on a window nobody chose is a number about the code rather than the
/// department. These tests hold the three things that make the setting real:
/// a fresh department reads as unset rather than as chosen, a record written
/// before the flag existed still reads as unset, and the panel both says so and
/// takes a touch as the answer.
///
/// What this does NOT prove, said plainly: that the gate asks at the right
/// moment. That is `night_window_gate_test.dart`, which covers the dialog; this
/// covers the flag it writes and the card that shows it.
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
        ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60),
      ],
      doctors: [
        Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 10),
        Doctor(id: 'doc-beta', name: 'Dr Beta', targetShifts: 10),
      ],
    );

void main() {
  const en = L10n(Locale('en'), <String, String>{});

  test('a fresh department has not chosen a window', () {
    expect(_department().rules.nightWindowSet, isFalse,
        reason: 'the default is unset: a window the code invented is not a '
            'decision the head made');
    expect(const DeptRules().nightWindowSet, isFalse);

    // Unset is not missing. The window still has a value, so nothing is
    // blocked while nobody has answered - only the flag says who chose it.
    expect(_department().rules.nightStartMin, 18 * 60);
    expect(_department().rules.nightEndMin, 5 * 60);
  });

  test('choosing a window sets the flag and keeps the value', () {
    final rules = _department().rules;
    final chosen = _department()
        .copyWith(rules: rules.copyWith(nightStartMin: 19 * 60, nightWindowSet: true));

    expect(chosen.rules.nightWindowSet, isTrue);
    expect(chosen.rules.nightStartMin, 19 * 60,
        reason: 'the value the head set, not the default');
  });

  test('the flag survives a round trip, and an older record reads as unset',
      () {
    final rules = _department().rules;
    final chosen = _department()
        .copyWith(rules: rules.copyWith(nightStartMin: 19 * 60, nightWindowSet: true));

    final back = DepartmentConfig.fromJson(chosen.toJson());
    expect(back.rules.nightWindowSet, isTrue);
    expect(back.rules.nightStartMin, 19 * 60);

    // A record written before the flag existed has no key for it. Silence is
    // not a decision: it must read as unset, never as "the head answered".
    final older = chosen.toJson();
    (older['rules'] as Map).remove('nightWindowSet');
    final read = DepartmentConfig.fromJson(older);
    expect(read.rules.nightWindowSet, isFalse,
        reason: 'a record that never asked the head must not claim he answered');
  });

  testWidgets('the panel says the window is unchosen, and a touch is the answer',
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

    // Down to the control the way a person would scroll to it.
    final label = find.text(en.t('nightStartsAt'));
    await tester.scrollUntilVisible(
      label,
      240,
      // The first Scrollable under a TabBarView is the PageView's own, which
      // scrolls sideways between tabs. The tab's list is the last one, so the
      // scroll goes to it; taking .first scrolled the tabs and never reached
      // the card, which is why this test failed with a missing widget rather
      // than a wrong value.
      scrollable: find
          .descendant(
              of: find.byType(TabBarView), matching: find.byType(Scrollable))
          .last,
    );
    await tester.pumpAndSettle();
    expect(label, findsOneWidget,
        reason: 'the window is a control on the Rules tab, not a hidden field');

    expect(find.text(en.t('nightWindowUnset')), findsOneWidget,
        reason: 'the card says nobody has chosen it');
    expect(store.activeDepartment!.rules.nightWindowSet, isFalse);

    // One tap on the plus side of the start row: 18 -> 19, and the touch is
    // the answer.
    final card = find.ancestor(of: label, matching: find.byType(Card)).first;
    final plus = find
        .descendant(of: card, matching: find.byIcon(Icons.add_circle_outline))
        .first;
    expect(plus, findsOneWidget,
        reason: 'the window is a stepper on the card, not a readout');
    await tester.tap(plus);
    await tester.pumpAndSettle();

    expect(store.activeDepartment!.rules.nightWindowSet, isTrue,
        reason: 'touching the window is choosing it, on the stored department');
    expect(store.activeDepartment!.rules.nightStartMin, 19 * 60,
        reason: 'and the value stored is the one the head set');
    expect(find.text(en.t('nightWindowHint')), findsOneWidget,
        reason: 'the card stops saying the window is unchosen');
    expect(find.text(en.t('nightWindowUnset')), findsNothing);
  });
}
