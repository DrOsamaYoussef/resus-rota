// Item 74: a second department, and a test one.
//
// The store has held a collection of departments for a while, keyed by id, with
// months keyed by department and month - but nothing on a screen could make a
// second one, list them, switch, or delete one. A head of a second department,
// or anyone wanting to try the app without writing his name and his reason on a
// real department's month, had one department and no way past it.
//
// These tests hold the two things that make the feature safe rather than just
// present:
//
//   * rule 76 - a new department starts empty and is asked its own questions,
//     and inherits nothing from the department beside it. Not a code, not a
//     cover, not a doctor, not a month.
//   * the departments stay apart - a month belongs to one of them, deleting one
//     takes only its own work with it, and the app is never left with none.
//
// NOT RUN: there is no Dart or Flutter toolchain in the lane this was written
// in. The CI workflow runs `flutter test`.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/departments.dart';
import 'package:resus_rota/src/ui/setup.dart';
import 'package:resus_rota/src/ui/shell.dart';

/// A department that has answered everything and has nothing in common with
/// the starter the app offers a new user: its own codes, its own cover, its own
/// weekend, its own hospital and its own doctor.
DepartmentConfig _answered() => const DepartmentConfig(
      id: 'dept-ed',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Alpha',
      headTitle: 'Consultant',
      weekendDays: [5, 6],
      coverage: {
        1: ['X'],
        2: ['X'],
        3: ['X'],
        4: ['X'],
        5: ['X'],
        6: ['X'],
        7: ['X'],
      },
      shiftCodes: [
        ShiftCode(code: 'X', label: 'Long day', startMin: 7 * 60, endMin: 19 * 60),
      ],
      doctors: [Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 20)],
    );

MonthSchedule _month(DepartmentConfig config, int year, int month) =>
    MonthSchedule(
      year: year,
      month: month,
      days: {
        '$year-${month.toString().padLeft(2, '0')}-01': [
          Slot(code: config.shiftCodes.first.code, doctorId: 'doc-one'),
        ],
      },
      report: const GenerationReport(required: 1, filled: 1, capacity: 1),
    );

Future<AppStore> _storeWithOneDepartment() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final store = AppStore();
  await store.load();
  await store.saveDepartment(_answered());
  return store;
}

void main() {
  const en = L10n(Locale('en'), <String, String>{});

  test('a new department starts empty and inherits nothing (rule 76)', () async {
    final store = await _storeWithOneDepartment();
    final first = store.activeDepartment!.toJson().toString();

    final made = await store.createDepartment(name: 'Second department');

    expect(store.departments, hasLength(2),
        reason: 'the second department is added, not edited over the first');
    expect(made.id, isNot('dept-ed'),
        reason: 'two departments never share an id: an account keys on it');

    // Nothing of the department beside it comes across.
    expect(made.doctors, isEmpty,
        reason: "another department's doctors are not a new department's");
    expect(made.hospital, isEmpty);
    expect(made.headName, isEmpty);
    expect(made.weekendDays, isEmpty);
    expect(made.logoDataUri, isNull);
    expect(made.shiftCodes.map((s) => s.code), isNot(contains('X')),
        reason: "another department's codes are not inherited");
    expect(made.name, 'Second department');

    // What it does carry is the app's own starter, marked as a default the head
    // replaces - the same start a first run gets.
    expect(made.isStarter, isTrue);
    expect(made.shiftCodes, isNotEmpty);

    // And it cannot build a month until it has answered its own questions.
    expect(canBuild(made, year: 2027, month: 1), isFalse,
        reason: 'a new department is asked its own questions (rule 2)');

    // The first department is untouched, value for value.
    expect(store.departments.first.toJson().toString(), first,
        reason: 'making a second department changes nothing in the first');
    expect(store.activeDepartment!.id, made.id,
        reason: 'the new department is the one the screens are showing');
  });

  test('a test department is a department, marked as one, and it survives a '
      'reload', () async {
    final store = await _storeWithOneDepartment();
    final made = await store.createDepartment(test: true);
    expect(made.isTest, isTrue);

    // It is stored like any other: the flag is data, not session state.
    final reopened = AppStore();
    await reopened.load();
    expect(reopened.departments, hasLength(2));
    final reloaded =
        reopened.departments.firstWhere((d) => d.id == made.id);
    expect(reloaded.isTest, isTrue,
        reason: 'the app still knows which department is the test one after a '
            'restart');
    expect(reopened.departments.firstWhere((d) => d.id == 'dept-ed').isTest,
        isFalse);
  });

  test('a month belongs to the department it was built for', () async {
    final store = await _storeWithOneDepartment();
    final first = store.activeDepartment!;
    await store.saveMonth(first.id, _month(first, 2027, 1));

    final second = await store.createDepartment(name: 'Second');
    expect(store.months, isEmpty,
        reason: "the second department does not see the first department's "
            'months');
    expect(store.monthForDepartment(first.id, 2027, 1), isNotNull,
        reason: 'and the month is still there, under its own department');

    await store.setActiveDepartment(first.id);
    expect(store.monthFor(2027, 1), isNotNull);
    expect(store.activeDepartment!.id, first.id);
    expect(second.id, isNot(first.id));
  });

  test('deleting a department takes its own work and never the last one',
      () async {
    final store = await _storeWithOneDepartment();
    final first = store.activeDepartment!;
    await store.saveMonth(first.id, _month(first, 2027, 1));
    final second = await store.createDepartment(name: 'Second');

    // With two, deleting one takes its own months with it and leaves the
    // other department's work alone.
    final gone = await store.deleteDepartment(second.id);
    expect(gone, isTrue);
    expect(store.departments, hasLength(1));
    expect(store.departments.single.id, first.id);
    expect(store.monthForDepartment(first.id, 2027, 1), isNotNull,
        reason: 'the surviving department keeps its month');
    expect(store.activeDepartment!.id, first.id,
        reason: 'deleting the department in use moves the screens to another, '
            'it does not leave them pointing at nothing');

    // The last department is refused: the app has to have somewhere to build.
    final kept = await store.deleteDepartment(first.id);
    expect(kept, isFalse);
    expect(store.departments, hasLength(1));
  });

  testWidgets('the list shows every department and switching changes the one '
      'in use', (tester) async {
    final store = await _storeWithOneDepartment();
    await store.createDepartment(name: 'Second department');
    // Back to the first one, so the test switches away from it.
    await store.setActiveDepartment('dept-ed');

    await tester.pumpWidget(AppScope(
      store: store,
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => const DepartmentsPage())),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Emergency Department'), findsOneWidget);
    expect(find.text('Second department'), findsOneWidget);

    final second = store.departments.firstWhere((d) => d.name == 'Second department');
    await tester.tap(find.byKey(Key('department-${second.id}')));
    await tester.pumpAndSettle();

    expect(store.activeDepartment!.id, second.id,
        reason: 'tapping a department makes it the one the screens show');
    expect(find.byType(DepartmentsPage), findsNothing,
        reason: 'and the list steps out of the way');
  });

  testWidgets('a new department made from the list opens the guided path on it',
      (tester) async {
    final store = await _storeWithOneDepartment();

    await tester.pumpWidget(AppScope(
      store: store,
      child: const MaterialApp(home: DepartmentsPage()),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('new-department')));
    await tester.pumpAndSettle();

    await tester.enterText(
        find.byKey(const Key('department-name')), 'Click Test ED');
    await tester.tap(find.byKey(const Key('test-department')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('create-department')));
    await tester.pumpAndSettle();

    expect(store.departments, hasLength(2));
    final made = store.activeDepartment!;
    expect(made.name, 'Click Test ED');
    expect(made.isTest, isTrue,
        reason: 'the switch on the dialog is what marks it a test department');
    expect(find.byType(GuidedSetupPage), findsOneWidget,
        reason: 'a new department is asked its own questions straight away');
    expect(find.text(en.t('guidedPath')), findsWidgets);
  });
}
