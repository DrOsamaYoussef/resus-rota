// A drag that lands on a shift raises a swap request, not a saved edit.
//
// His decision of 29 December 2026, rule 3: a swap between two doctors needs the
// colleague first and then the head. So the grid's drag ends in a request with
// two legs, and the colleague is the one asked - not in a change to the month.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/model/review.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/slot_edit.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-swap',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {1: ['A'], 2: ['A'], 3: ['A'], 4: ['A'], 5: ['A'], 6: ['A'], 7: ['A']},
      shiftCodes: [
        ShiftCode(code: 'B', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
        ShiftCode(code: 'C', startMin: 15 * 60, endMin: 23 * 60, label: 'Late'),
      ],
      doctors: [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
      ],
    );

MonthSchedule _month() {
  final days = <String, List<Slot>>{};
  for (var d = 1; d <= 31; d++) {
    final key = '2026-12-${d.toString().padLeft(2, '0')}';
    days[key] = d == 1
        ? <Slot>[
            Slot(code: 'B', doctorId: 'doc-one'),
            Slot(code: 'C', doctorId: 'doc-two'),
          ]
        : const <Slot>[];
  }
  return MonthSchedule(
    year: 2026,
    month: 12,
    days: days,
    report: const GenerationReport(required: 31, filled: 2),
    terms: const MonthTerms(numbers: {'doc-one': 14, 'doc-two': 14}),
  );
}

void main() {
  testWidgets('the swap sheet raises a request with the colleague first',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveDepartment(_department());
    await store.saveMonth('dept-swap', _month());

    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(AppScope(
      store: store,
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => swapCellsOn(
                  context,
                  store: store,
                  schedule: store.monthFor(2026, 12)!,
                  config: _department(),
                  from: '2026-12-01#doc-one',
                  to: '2026-12-01#doc-two',
                ),
                child: const Text('drag'),
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();

    await tester.tap(find.text('drag'));
    await tester.pumpAndSettle();

    // The sheet names the colleague and asks him: no Save on it.
    expect(find.text('A swap · Dr Two agrees first'), findsOneWidget);
    expect(find.text('Save'), findsNothing,
        reason: 'a swap is not saved here; the colleague answers first');

    await tester.tap(find.text('Ask Dr Two'));
    await tester.pumpAndSettle();

    expect(store.requests.length, 1, reason: 'one request, and one only');
    final request = store.requests.first;
    expect(request.kind, RequestKind.swap);
    expect(request.state, RequestState.awaitingColleague,
        reason: 'the colleague is asked before the head');
    expect(request.byDoctorId, 'doc-one');
    expect(request.againstDoctorId, 'doc-two');
    expect(request.legs.length, 2);
    expect(request.legs[0].codes, ['B']);
    expect(request.legs[1].codes, ['C']);

    // And the month itself is untouched: a request is not an edit.
    final slots = store.monthFor(2026, 12)!.days['2026-12-01']!;
    expect(slots[0].code, 'B');
    expect(slots[0].doctorId, 'doc-one');
    expect(slots[1].code, 'C');
  });
}
