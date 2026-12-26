// Rule 1 and rule 2: any department, and a new one inherits nothing.
//
// His decision of 26 December 2026: the second department is a department of
// its own - set up from the beginning, its own months and its own doctors -
// not a sandbox copy of the one on screen. These tests build two departments
// from scratch and read each one against its own data only: an id that is not
// shared, a doctor that appears in one and not the other, and a month that
// belongs to the department that saved it.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/settings.dart';
import 'package:resus_rota/src/ui/setup.dart';

void main() {
  Future<AppStore> freshStore() async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    return store;
  }

  MonthSchedule monthFor(DepartmentConfig d) {
    final days = <String, List<Slot>>{};
    for (var i = 1; i <= 28; i++) {
      days['2027-02-${i.toString().padLeft(2, '0')}'] = const <Slot>[];
    }
    return MonthSchedule(
      year: 2027,
      month: 2,
      days: days,
      report: const GenerationReport(required: 28, filled: 0),
      terms: MonthTerms(numbers: {
        for (final doctor in d.doctors) doctor.id: doctor.targetShifts,
      }),
      solverVersion: 'test',
    );
  }

  test('two departments set up from scratch share nothing', () async {
    final store = await freshStore();

    final alpha = starterDepartmentConfig().copyWith(
      name: 'Alpha Department',
      hospital: 'Alpha Hospital',
      doctors: const [
        Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 10),
      ],
    );
    final beta = starterDepartmentConfig().copyWith(
      name: 'Beta Department',
      hospital: 'Beta Hospital',
      doctors: const [
        Doctor(id: 'doc-beta', name: 'Dr Beta', targetShifts: 8),
      ],
    );

    // The ids are minted per department, never shared: an account keys its
    // departments by id, and two departments with one id would be one record.
    expect(alpha.id, isNot(beta.id));

    await store.saveDepartment(alpha);
    await store.setActiveDepartment(alpha.id);
    await store.saveMonthForActive(monthFor(alpha));

    await store.saveDepartment(beta);
    await store.setActiveDepartment(beta.id);

    expect(store.departments.length, 2);
    expect(store.activeDepartment?.name, 'Beta Department');
    // Beta has no month of its own: Alpha's month is not inherited.
    expect(store.monthFor(2027, 2), isNull);
    expect(store.activeDepartment!.doctors.map((d) => d.name), ['Dr Beta']);

    await store.setActiveDepartment(alpha.id);
    expect(store.activeDepartment?.name, 'Alpha Department');
    expect(store.monthFor(2027, 2), isNotNull,
        reason: 'Alpha saved this month and gets it back when it is active');
    expect(store.activeDepartment!.doctors.map((d) => d.name), ['Dr Alpha'],
        reason: 'Beta doctor does not appear in Alpha');
  });

  testWidgets('the settings page offers the switch and the new department',
      (tester) async {
    final store = await freshStore();
    final alpha = starterDepartmentConfig()
        .copyWith(name: 'Alpha Department', hospital: 'Alpha Hospital');
    final beta = starterDepartmentConfig()
        .copyWith(name: 'Beta Department', hospital: 'Beta Hospital');
    await store.saveDepartment(alpha);
    await store.setActiveDepartment(alpha.id);
    await store.saveDepartment(beta);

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
        home: const SettingsPage(),
      ),
    ));
    await tester.pump();

    expect(find.text('Alpha Department'), findsOneWidget);
    expect(find.text('Beta Department'), findsOneWidget);
    // The page is a list and builds only what fits the window, so the last
    // door is reached by scrolling to it rather than by being on screen.
    await tester.scrollUntilVisible(find.text('New department'), 200);
    await tester.pump();
    expect(find.text('New department'), findsOneWidget);

    // Tapping the other department makes it the one the app edits.
    await tester.tap(find.text('Beta Department'));
    await tester.pump();
    expect(store.activeId, beta.id);
  });
}
