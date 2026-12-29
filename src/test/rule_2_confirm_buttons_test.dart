// Rule 2, the half the gate needs a door for.
//
// The rule in its own words: "no month is built until he answers ... every
// number is confirmed, even when he keeps the default." The gate is
// `canBuild`, and on 29 December the head's decision was that the gate does not
// ship alone: a gate with no way through is worse than no gate. So the door is
// measured here - one button on the screen that holds the numbers, and one
// button that confirms all five defaults for a head in a hurry.
//
// Written 29 December 2026 by the build lane on b1ac033.

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/app.dart';
import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/setup.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-confirm',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [5, 6],
      coverage: {
        1: ['A'],
        2: ['A'],
        3: ['A'],
        4: ['A'],
        5: ['A'],
        6: ['A'],
        7: ['A'],
      },
      shiftCodes: [
        ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
      ],
      doctors: [Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 20)],
    );

Future<AppStore> _store() async {
  SharedPreferences.setMockInitialValues({});
  final store = AppStore();
  await store.load();
  await store.saveDepartment(_department());
  return store;
}

Future<void> _pump(WidgetTester tester, AppStore store) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AppScope(
    store: store,
    child: MaterialApp(
      locale: const Locale('en'),
      supportedLocales: L10n.supported,
      localizationsDelegates: const [
        L10nDelegate(),
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const GuidedSetupPage(),
    ),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('the step that holds the numbers carries the button that '
      'confirms them', (tester) async {
    final store = await _store();
    await _pump(tester, store);

    // The premise: nothing is confirmed on a department that has just been
    // answered, so the button is the only way through the gate.
    expect(store.activeDepartment!.allStepsConfirmed, isFalse);

    final confirm = find.byKey(const Key('confirm-step'));
    expect(confirm, findsOneWidget,
        reason: 'the confirm button sits on the screen the numbers are on, not '
            'on a screen of its own');

    await tester.tap(confirm);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(store.activeDepartment!.confirmedSteps, {'hospital'},
        reason: 'the first step is the hospital, and one tap confirms it');

    // The button says it is done rather than offering the same tap again.
    expect(find.text('Confirmed'), findsOneWidget);
    expect(tester.widget<OutlinedButton>(find.byKey(const Key('confirm-step')))
        .onPressed, isNull);

    await expectLater(find.byType(MaterialApp),
        matchesGoldenFile('ui_sweep/rule2-confirm-390.png'));
  });

  testWidgets('one button confirms all five defaults', (tester) async {
    final store = await _store();
    await _pump(tester, store);

    final all = find.byKey(const Key('confirm-all-steps'));
    expect(all, findsOneWidget,
        reason: 'a head in a hurry should not walk five screens to say yes to '
            'five defaults');

    await tester.tap(all);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    final after = store.activeDepartment!;
    expect(after.confirmedSteps, setupStepKeys.toSet(),
        reason: 'all five, in one tap');
    expect(after.allStepsConfirmed, isTrue);
    expect(after.unconfirmedSteps, isEmpty);
  });

  testWidgets('the Month tab names the gate and carries the way through it',
      (tester) async {
    // His word, 29 December 13:20: the head must not have to hunt for why the
    // build button is closed. The sentence and the door are on the same screen.
    final store = await _store();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ResusRotaApp(store: store));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2800));

    // The app opens on Today; the month is its own tab.
    await tester.tap(find.text('Month').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    // The premise: this department builds nothing until its steps are confirmed.
    expect(store.activeDepartment!.allStepsConfirmed, isFalse);

    final door = find.byKey(const Key('confirm-defaults-and-build'));
    expect(door, findsOneWidget,
        reason: 'the blocked month says why, and the button that answers it sits '
            'beside the sentence');
    expect(find.text('Keep all the defaults'), findsOneWidget);

    await tester.tap(door);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(store.activeDepartment!.allStepsConfirmed, isTrue,
        reason: 'one tap on the Month tab confirms the five steps');
  });

}
