import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/setup.dart';

/// Item 2: two wizards, one store, and switching between them changes nothing.
///
/// The guided path and the full settings page were two ways into the same
/// department that a head could not move between: the path a new department
/// starts with had no door to the page, and the page had no door back. The
/// doors are there now, and these tests hold the property that makes them safe:
/// both write the same stored department, so opening one from the other neither
/// copies the department nor re-enters a value.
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

Future<AppStore> _storeWithDepartment() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final store = AppStore();
  await store.load();
  await store.saveDepartment(_department());
  return store;
}

void main() {
  const en = L10n(Locale('en'), <String, String>{});

  testWidgets('opening the guided path from the page changes no value',
      (tester) async {
    final store = await _storeWithDepartment();
    final before = store.activeDepartment!.toJson();

    await tester.pumpWidget(AppScope(
      store: store,
      child: const MaterialApp(home: SetupPage()),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text(en.t('guidedMode')));
    await tester.pumpAndSettle();

    expect(find.byType(GuidedSetupPage), findsOneWidget,
        reason: 'the door opens the guided path');

    final after = store.activeDepartment!.toJson();
    expect(after.toString(), before.toString(),
        reason: 'switching modes reads the department, it does not rewrite it');
    expect(store.departments, hasLength(1),
        reason: 'one department, not a second one made by the other path');
  });

  testWidgets('opening the full page from the path changes no value',
      (tester) async {
    final store = await _storeWithDepartment();
    final before = store.activeDepartment!.toJson();

    await tester.pumpWidget(AppScope(
      store: store,
      child: const MaterialApp(home: GuidedSetupPage()),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text(en.t('advancedMode')));
    await tester.pumpAndSettle();

    expect(find.byType(SetupPage), findsOneWidget,
        reason: 'the door opens the full settings page');
    expect(store.activeDepartment!.toJson().toString(), before.toString(),
        reason: 'and it changed nothing on the way');
  });

  testWidgets('a value typed on the guided path is the same stored field',
      (tester) async {
    final store = await _storeWithDepartment();

    await tester.pumpWidget(AppScope(
      store: store,
      child: const MaterialApp(home: GuidedSetupPage()),
    ));
    await tester.pumpAndSettle();

    // The first step asks for the department's name and its hospital. Typing
    // into the hospital writes the same stored field the full page edits,
    // which is what "both paths write the same fields" means.
    final fields = find.byType(TextField);
    expect(fields, findsAtLeastNWidgets(2));
    await tester.tap(fields.at(1));
    await tester.pump();
    await tester.enterText(fields.at(1), 'Example Regional Hospital');
    await tester.pump();

    expect(store.activeDepartment!.hospital, 'Example Regional Hospital',
        reason: 'the guided path writes the stored department, not a draft of '
            'its own');
  });
}
