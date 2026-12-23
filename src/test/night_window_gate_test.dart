import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/generate.dart';

/// Rule 42's one-time gate: the first build asks for the night window, once.
///
/// The gate exists because fairness counts nights by the window, and a fairness
/// number computed on a default nobody confirmed is a number about the code. It
/// is asked at the moment it matters and never again: a permanent gate would
/// stop a head every month over a question he already answered.
DepartmentConfig _department({bool set = false}) => DepartmentConfig(
      id: 'dept-ed',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Alpha',
      headTitle: 'Consultant',
      weekendDays: const [5, 6],
      coverage: const {
        1: ['A', 'B*'],
        2: ['A', 'B*'],
        3: ['A', 'B*'],
        4: ['A', 'B*'],
        5: ['A', 'B*'],
        6: ['A', 'B*'],
        7: ['A', 'B*'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60),
      ],
      rules: DeptRules(nightWindowSet: set),
      doctors: const [
        Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 10),
        Doctor(id: 'doc-beta', name: 'Dr Beta', targetShifts: 10),
      ],
      settingsVersion: 1,
    );

void main() {
  const en = L10n(Locale('en'), <String, String>{});

  test('a department that has confirmed its window is not asked again', () {
    expect(needsNightWindowConfirmation(_department(set: false)), isTrue);
    expect(needsNightWindowConfirmation(_department(set: true)), isFalse,
        reason: 'the gate is once per department, not once per month');
  });

  testWidgets('confirming asks once and writes the window the head chose',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = AppStore();
    await store.load();
    await store.saveDepartment(_department());

    DepartmentConfig? answered;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (context) {
          return ElevatedButton(
            onPressed: () async {
              answered = await confirmNightWindowOnce(
                  context, store, store.activeDepartment!);
            },
            child: const Text('go'),
          );
        }),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();

    // The question is on screen, with the default it is asking about named.
    expect(find.text(en.t('nightWindowAsk')), findsOneWidget);
    expect(find.text('18:00'), findsWidgets);
    expect(find.text('05:00'), findsWidgets);

    // The head moves the start one hour later - one tap on the plus side of the
    // start row, 18 -> 19 - then confirms. The exact hour is not the point of
    // this test; that the answer is written and the flag set is, and asserting
    // 19:00 rather than 18:00 is what proves the head's value was stored and
    // not the default.
    await tester.tap(find.byIcon(Icons.add_circle_outline).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.t('confirmNightWindow')));
    await tester.pumpAndSettle();

    expect(answered, isNotNull, reason: 'confirming returns the department');
    expect(store.activeDepartment!.rules.nightWindowSet, isTrue,
        reason: 'the flag is set, so the next build does not ask');
    expect(needsNightWindowConfirmation(store.activeDepartment!), isFalse);
    expect(store.activeDepartment!.rules.nightStartMin, 19 * 60,
        reason: 'the window the head set is the one stored, not the default');
  });

  testWidgets('backing out builds nothing and changes nothing', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = AppStore();
    await store.load();
    await store.saveDepartment(_department());

    DepartmentConfig? answered;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (context) {
          return ElevatedButton(
            onPressed: () async {
              answered = await confirmNightWindowOnce(
                  context, store, store.activeDepartment!);
            },
            child: const Text('go'),
          );
        }),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();

    await tester.tap(find.text(en.t('cancel')));
    await tester.pumpAndSettle();

    expect(answered, isNull, reason: 'null means the caller builds nothing');
    expect(store.activeDepartment!.rules.nightWindowSet, isFalse);
    expect(store.activeDepartment!.rules.nightStartMin, 18 * 60,
        reason: 'a cancelled question leaves the department as it was');
  });
}
