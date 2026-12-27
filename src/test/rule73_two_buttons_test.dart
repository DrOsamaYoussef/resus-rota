import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/model/review.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/requests.dart';

/// Rule 73's two doors that had no button.
///
/// The store could amend an approved leave (`amendLeave`) and could take a
/// returned request back for sending (`resubmitRequest`), and the requests page
/// showed neither: an approved leave was a row with no action, and a returned
/// one was a row that could only be answered by writing a new request, leaving
/// the head's note on a dead record.
void main() {
  DepartmentConfig department() => const DepartmentConfig(
        id: 'dept-r73',
        name: 'Emergency Department',
        hospital: 'Example Hospital',
        headName: 'Dr Head',
        weekendDays: [6, 7],
        coverage: {
          1: ['A'], 2: ['A'], 3: ['A'], 4: ['A'], 5: ['A'], 6: ['A'], 7: ['A'],
        },
        shiftCodes: [
          ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
        ],
        doctors: [
          Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
          Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
        ],
      );

  Future<AppStore> storeWith(List<RosterRequest> requests) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveConfig(department());
    for (final r in requests) {
      await store.addRequest(r);
    }
    return store;
  }

  RosterRequest leave(String id, RequestState state) => RosterRequest(
        id: id,
        kind: RequestKind.leave,
        byDoctorId: 'doc-one',
        month: '2027-01',
        createdAt: '2026-12-25T20:00:00.000',
        targetFrom: '2027-01-04',
        targetTo: '2027-01-06',
        state: state,
        reason: 'family',
      );

  testWidgets('an approved leave offers the head his amendment',
      (tester) async {
    final store = await storeWith([leave('req-approved', RequestState.approved)]);
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(AppScope(
        store: store, child: const MaterialApp(home: RequestsPage())));
    await tester.pumpAndSettle();

    final amend = find.byKey(const Key('amend-req-approved'));
    expect(amend, findsOneWidget,
        reason: 'an approved leave has to be amendable from its own row');

    await tester.tap(amend);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('amend-save')), findsOneWidget,
        reason: 'the amendment asks for the range and the reason');
  });

  testWidgets('a returned request offers the doctor sending it again',
      (tester) async {
    final store = await storeWith([
      leave('req-returned', RequestState.returnedForAmendment),
    ]);
    tester.view.physicalSize = const Size(390, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(AppScope(
        store: store, child: const MaterialApp(home: RequestsPage())));
    await tester.pumpAndSettle();

    final resend = find.byKey(const Key('resend-req-returned'));
    expect(resend, findsOneWidget,
        reason: 'a returned request stays open and can be sent again');

    await tester.tap(resend);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('resend-send')), findsOneWidget,
        reason: 'sending it again carries the changed range');
  });
}
