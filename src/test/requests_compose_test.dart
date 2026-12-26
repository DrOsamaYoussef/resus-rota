import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/model/review.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/requests.dart';

/// The head's own way into the requests page.
///
/// Map line 60: the page had one door, a doctor's code, so a head whose doctors
/// had sent nothing could put nothing in it. These assertions name that: a
/// request entered from the department's own doctors, with no code pasted, and
/// the record it makes being the record a pasted code makes.
void main() {
  Future<AppStore> freshStore(DepartmentConfig department) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveConfig(department);
    return store;
  }

  DepartmentConfig department() => const DepartmentConfig(
        id: 'dept-requests',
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
      );

  Widget host(AppStore store) => AppScope(
        store: store,
        child: const MaterialApp(home: RequestsPage()),
      );

  testWidgets('a head puts the first request in himself, with no code pasted',
      (tester) async {
    final store = await freshStore(department());
    await tester.pumpWidget(host(store));
    await tester.pumpAndSettle();

    // Nothing has arrived from a doctor, and the page still offers a way in.
    expect(find.text('No requests are waiting.'), findsOneWidget);
    expect(find.byKey(const Key('new-request')), findsOneWidget);

    await tester.tap(find.byKey(const Key('new-request')));
    await tester.pumpAndSettle();

    // The doctor is chosen from the department's list, not from a pasted code.
    expect(find.text('Dr One'), findsWidgets);

    // The month this request points at is not on the device yet, and the form
    // says so instead of hiding the days. The ask is recorded either way.
    expect(find.textContaining('Not generated yet'), findsOneWidget);

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(store.requests.length, 1);
    final request = store.requests.single;
    expect(request.byDoctorId, 'doc-one');
    expect(request.kind, RequestKind.leave);
    expect(request.state, RequestState.awaitingHead);
    final now = DateTime.now();
    expect(request.month, '${now.year}-${now.month.toString().padLeft(2, '0')}');
    expect(request.targetFrom, dateKey(DateTime(now.year, now.month, now.day)));
  });

  testWidgets('the form fits the folded width without overflowing',
      (tester) async {
    // His phone folded is 344 dp, and a dialog with a dropdown, three chips,
    // two day buttons and a note is the shape that overflows there first.
    tester.view.physicalSize = const Size(344, 882);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final store = await freshStore(department());
    await tester.pumpWidget(host(store));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('new-request')));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('Save'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
  });

  testWidgets('the empty page offers both doors, and neither is hidden',
      (tester) async {
    final store = await freshStore(department());
    await tester.pumpWidget(host(store));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('new-request-empty')), findsOneWidget);
    expect(find.text("Paste a doctor's code"), findsWidgets);
  });
}

