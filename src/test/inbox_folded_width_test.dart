import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/model/review.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/requests.dart';

/// His phone folded is 344 dp, and the head's card grew from two answers to
/// three while a swap grew two of its own. This is the width that finds that
/// first: both cards on one page, at the folded size, with nothing spilling.
///
/// It asserts a shape, not a sentence: no overflow, and the three answers that
/// decide a request are all on the page.
void main() {
  testWidgets('both cards fit the folded width', (tester) async {
    tester.view.physicalSize = const Size(344, 882);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveConfig(const DepartmentConfig(
      id: 'dept-width',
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
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
      ],
    ));
    await store.addRequest(const RosterRequest(
      id: 'req-swap',
      kind: RequestKind.swap,
      byDoctorId: 'doc-one',
      againstDoctorId: 'doc-two',
      month: '2027-01',
      createdAt: '2026-12-25T20:00:00.000',
      legs: [
        SwapLeg(dates: ['2027-01-04'], codes: ['A']),
        SwapLeg(dates: ['2027-01-06'], codes: ['A']),
      ],
      reason: 'my sister is getting married',
    ));
    await store.addRequest(const RosterRequest(
      id: 'req-leave',
      kind: RequestKind.leave,
      byDoctorId: 'doc-two',
      month: '2027-01',
      createdAt: '2026-12-25T20:05:00.000',
      targetFrom: '2027-01-11',
      targetTo: '2027-01-12',
      state: RequestState.awaitingHead,
      reason: 'travel',
    ));

    await tester.pumpWidget(AppScope(
      store: store,
      child: const MaterialApp(home: RequestsPage()),
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull,
        reason: 'nothing on the card spills past the folded width');
    // The swap is with the other doctor: his two answers are there and the
    // head has none yet.
    expect(find.byKey(const Key('colleague-agreed-req-swap')), findsOneWidget);
    expect(find.byKey(const Key('accept-req-swap')), findsNothing);
    // The leave is waiting for the head: all three of his answers are there.
    expect(find.byKey(const Key('accept-req-leave')), findsOneWidget);
    expect(find.byKey(const Key('refuse-req-leave')), findsOneWidget);
    expect(find.byKey(const Key('return-req-leave')), findsOneWidget);
  });
}
