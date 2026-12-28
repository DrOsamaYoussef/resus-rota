// The month carries its own number per doctor, and the head sets it there.
//
// His rule, and the one that decides a part-time contract: a doctor's quota is
// pro-rated by the days of the month he works - «هتكون نصابة بنسبتها» - not a
// full month's quota. The engine already pro-rates by the contract window and by
// the days a doctor is away; what was missing was a way to say, in the month
// itself, how many shifts this doctor carries here.
//
// Rule 18 is why the number lives on the month and not on the department: a
// number set on one month cannot move the next one.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/month_table.dart';

void main() {
  test('a number set on the month is what the month reports, and clearing it '
      'puts the row back', () {
    const terms = MonthTerms();
    final set = terms.withNumber('doc-one', 8);
    expect(set.numberFor('doc-one'), 8);
    expect(terms.numberFor('doc-one'), isNull,
        reason: 'the record is not changed in place');

    final cleared = set.withoutNumber('doc-one');
    expect(cleared.numberFor('doc-one'), isNull,
        reason: 'an empty field means "as it was", not "zero shifts"');
    expect(cleared.isEmpty, isTrue,
        reason: 'nothing else is left behind on the record');
  });

  test('a written zero is a number, not an empty field', () {
    // His decision of 28 December 2026: a doctor away for the whole month is
    // written as 0 and the month gives him 0 shifts. The dialog used to read
    // "0" as "no number" and put the department's number back, so the month
    // asked him for shifts he could not work.
    const terms = MonthTerms();
    final zero = terms.withNumber('doc-one', 0);
    expect(zero.numberFor('doc-one'), 0,
        reason: 'zero is a stored number');
    expect(terms.numberFor('doc-one'), isNull,
        reason: 'and an empty field is still the absence of a number');
    expect(numberForMonth(
            const Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 18),
            zero,
            2026,
            12,
            prorate: true),
        0,
        reason: 'the build takes the written zero, not the default 18');
  });

  Future<AppStore> freshStore() async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    return store;
  }

  DepartmentConfig department() => const DepartmentConfig(
        id: 'dept-number',
        name: 'Emergency Department',
        hospital: 'Example Hospital',
        headName: 'Dr Head',
        weekendDays: [6, 7],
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
        doctors: [
          Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
        ],
      );

  MonthSchedule month({int? number}) {
    final days = <String, List<Slot>>{};
    for (var d = 1; d <= 31; d++) {
      days['2026-12-${d.toString().padLeft(2, '0')}'] = const <Slot>[];
    }
    return MonthSchedule(
      year: 2026,
      month: 12,
      days: days,
      report: const GenerationReport(required: 31, filled: 0),
      terms: number == null
          ? const MonthTerms()
          : const MonthTerms().withNumber('doc-one', number),
      solverVersion: 'test',
    );
  }

  Widget host(AppStore store, {void Function(String doctorId)? onEditNumber}) =>
      AppScope(
        store: store,
        child: MaterialApp(
          home: Scaffold(
            body: MonthTable(
              schedule: month(),
              config: department(),
              dates: [
                for (final key in month().orderedDates) parseDateKey(key),
              ],
              onEditNumber: onEditNumber,
            ),
          ),
        ),
      );

  testWidgets('a tap on a doctor name opens his number for this month',
      (tester) async {
    final store = await freshStore();
    String? doctor;
    await tester.pumpWidget(host(store, onEditNumber: (id) => doctor = id));
    await tester.pump();

    // One doctor and no editable cell, so the name is the only door on the
    // table and the tap cannot land anywhere else.
    final door = find.descendant(
        of: find.byType(MonthTable), matching: find.byType(GestureDetector));
    expect(door, findsOneWidget);
    await tester.tap(door);
    await tester.pump();

    expect(doctor, 'doc-one');
  });

  testWidgets('the number the month carries is printed beside the name',
      (tester) async {
    final store = await freshStore();
    await tester.pumpWidget(host(store));
    await tester.pump();
    // The total column prints the doctor's count against his target, so "14" is
    // on the table whether or not a month number is set. The number this test is
    // about is the one beside the name, and the middle dot is what carries it.
    // (The build lane found the one element still holding 14: it was the total,
    // not a stale number - the assertion was reading the wrong cell.)
    expect(find.textContaining('\u00b7'), findsNothing,
        reason: 'with no number set the row reads as it always did');

    await tester.pumpWidget(AppScope(
      store: store,
      child: MaterialApp(
        home: Scaffold(
          body: MonthTable(
            schedule: month(number: 8),
            config: department(),
            dates: [
              for (final key in month().orderedDates) parseDateKey(key),
            ],
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(find.textContaining('\u00b7 8'), findsOneWidget,
        reason: 'the number set on the month is printed beside his name, on the '
            'row it belongs to - and beside nothing else');
  });
}
