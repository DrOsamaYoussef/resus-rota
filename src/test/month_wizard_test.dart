// Item 52: the month wizard.
//
// The department has had its guided path since rule 64 - five steps, each one
// opening the next. The month had none: the Month card said the month is built
// from the department setup and one button built it. These tests hold the four
// steps in order and the two properties that make the wizard safe:
//
//   * a department that has not answered its questions cannot walk past step
//     two, and the step names what is missing rather than saying "not ready";
//   * the wizard changes nothing - it reads the department's numbers, builds
//     through the store's own path, and never approves anything.
//
// The build is injected, so these run without an engine and without a month
// having to be real. What the real path produces is the engine's own tests'
// business, not this screen's.
//
// NOT RUN: there is no Dart or Flutter toolchain in the lane this was written
// in. The CI workflow runs `flutter test`.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/month_wizard.dart';

/// Two doctors owed twenty shifts between them, one post a day, so January asks
/// thirty-one and the numbers hold twenty: a month that is short by eleven and
/// still gets built, with the gap named.
DepartmentConfig _answered() => const DepartmentConfig(
      id: 'dept-ed',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Alpha',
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
        ShiftCode(code: 'A', label: 'Day', startMin: 7 * 60, endMin: 15 * 60),
      ],
      doctors: [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 10),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 10),
      ],
    );

MonthSchedule _month(int year, int month) => MonthSchedule(
      year: year,
      month: month,
      days: {
        '$year-${month.toString().padLeft(2, '0')}-01': [
          Slot(code: 'A', doctorId: 'doc-one'),
        ],
      },
      report: const GenerationReport(required: 1, filled: 1, capacity: 2),
    );

Future<AppStore> _store(DepartmentConfig? department) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final store = AppStore();
  await store.load();
  if (department != null) await store.saveDepartment(department);
  return store;
}

Future<void> _pump(WidgetTester tester, AppStore store, Widget page) async {
  await tester.pumpWidget(AppScope(
    store: store,
    child: MaterialApp(home: page),
  ));
  await tester.pumpAndSettle();
}

FilledButton _next(WidgetTester tester) =>
    tester.widget<FilledButton>(find.byKey(const Key('wizard-next')));

void main() {
  const en = L10n(Locale('en'), <String, String>{});

  testWidgets('step one is the month, and it moves', (tester) async {
    final store = await _store(_answered());
    await _pump(tester, store, const MonthWizardPage(year: 2027, month: 1));

    expect(find.text('January 2027'), findsOneWidget);

    await tester.tap(find.byKey(const Key('wizard-next-month')));
    await tester.pumpAndSettle();
    expect(find.text('February 2027'), findsOneWidget);

    await tester.tap(find.byKey(const Key('wizard-prev-month')));
    await tester.pumpAndSettle();
    expect(find.text('January 2027'), findsOneWidget);
  });

  testWidgets('a department that has not answered cannot pass step two, and '
      'the step names what is missing', (tester) async {
    final store = await _store(null); // no department at all
    await _pump(tester, store, const MonthWizardPage(year: 2027, month: 1));

    await tester.tap(find.byKey(const Key('wizard-next')));
    await tester.pumpAndSettle();

    expect(find.text(en.t('wizardDepartmentMissing')), findsOneWidget);
    expect(find.text(en.t('stepHospital')), findsOneWidget,
        reason: 'the missing answer is named as the rule 64 step that asks it');
    expect(_next(tester).onPressed, isNull,
        reason: 'the third step stays closed until the department is answered');

    // And the door to the answers is on the step.
    expect(find.byKey(const Key('wizard-open-guided')), findsOneWidget);
  });

  testWidgets('an answered department passes, and the size step is the '
      'arithmetic with nothing changed', (tester) async {
    final store = await _store(_answered());
    final before = store.activeDepartment!.toJson().toString();
    await _pump(tester, store, const MonthWizardPage(year: 2027, month: 1));

    await tester.tap(find.byKey(const Key('wizard-next')));
    await tester.pumpAndSettle();
    expect(find.text(en.t('wizardDepartmentReady')), findsOneWidget);

    await tester.tap(find.byKey(const Key('wizard-next')));
    await tester.pumpAndSettle();

    // 31 posts asked, 20 owed, 11 short.
    expect(
        find.text(en
            .t('wizardSizeLine')
            .replaceAll('{asked}', '31')
            .replaceAll('{owed}', '20')),
        findsOneWidget);
    expect(
        find.text(en.t('wizardShortLine').replaceAll('{gap}', '11')),
        findsOneWidget);
    expect(find.text(en.t('wizardSizeNote')), findsOneWidget);

    expect(store.activeDepartment!.toJson().toString(), before,
        reason: 'the wizard reads the department, it does not rewrite it');
  });

  testWidgets('step four builds through the path it is given and reports what '
      'came out', (tester) async {
    final store = await _store(_answered());
    var opened = false;
    var built = 0;

    await _pump(
      tester,
      store,
      MonthWizardPage(
        year: 2027,
        month: 1,
        build: (year, month) async {
          built++;
          expect(year, 2027);
          expect(month, 1);
          return MonthGeneration(schedule: _month(year, month));
        },
        onOpenMonth: () => opened = true,
      ),
    );

    // Step one to step three: the month, the department, the size.
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(const Key('wizard-next')));
      await tester.pumpAndSettle();
    }

    // Step four is closed until the month has been built.
    expect(_next(tester).onPressed, isNull);

    await tester.tap(find.byKey(const Key('wizard-build')));
    await tester.pumpAndSettle();

    expect(built, 1);
    expect(
        find.text(en
            .t('wizardBuilt')
            .replaceAll('{filled}', '1')
            .replaceAll('{required}', '1')),
        findsOneWidget);
    expect(find.text(en.t('wizardDoneLine')), findsOneWidget);
    expect(_next(tester).onPressed, isNotNull,
        reason: 'the month exists, so the last step can be finished');

    await tester.tap(find.byKey(const Key('wizard-open-month')));
    await tester.pumpAndSettle();
    expect(opened, isTrue, reason: 'the last step hands him to the month screen');
  });

  testWidgets('a blocked build says why and does not pretend a month exists',
      (tester) async {
    final store = await _store(_answered());
    await _pump(
      tester,
      store,
      MonthWizardPage(
        year: 2027,
        month: 1,
        build: (year, month) async =>
            const MonthGeneration(blockedKey: 'generateBlockedNoDoctors'),
      ),
    );

    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(const Key('wizard-next')));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byKey(const Key('wizard-build')));
    await tester.pumpAndSettle();

    expect(find.text(en.t('generateBlockedNoDoctors')), findsOneWidget);
    expect(_next(tester).onPressed, isNull,
        reason: 'nothing was built, so the step is not finished');
    expect(store.monthFor(2027, 1), isNull,
        reason: 'a refused build writes no month');
  });
}
