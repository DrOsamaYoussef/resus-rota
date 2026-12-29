// The sheet offers what the person may do, and nothing else.
//
// His decision of 29 December 2026, the part the screen carries: the head edits
// a draft directly; a doctor asks the head; an approved month goes through the
// head and the cell is marked; a swap asks the colleague first. The engine's
// verdict is not on this screen - rule 5 keeps the two apart.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/model/slot_approval.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/slot_edit.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-rights',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {1: ['A'], 2: ['A'], 3: ['A'], 4: ['A'], 5: ['A'], 6: ['A'], 7: ['A']},
      shiftCodes: [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, label: 'Day'),
        ShiftCode(code: 'B', startMin: 15 * 60, endMin: 23 * 60, label: 'Evening'),
      ],
      doctors: [
        Doctor(id: 'doc-a', name: 'Dr Alpha', targetShifts: 14),
        Doctor(id: 'doc-b', name: 'Dr Beta', targetShifts: 14),
      ],
    );

Future<void> _pumpSheet(
  WidgetTester tester, {
  required EditSeat seat,
  required bool monthApproved,
  String slotDoctorId = 'doc-a',
}) async {
  SharedPreferences.setMockInitialValues({});
  final store = AppStore();
  await store.load();
  tester.view.physicalSize = const Size(390, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AppScope(
    store: store,
    child: MaterialApp(
      locale: const Locale('en'),
      home: Scaffold(
        body: SlotEditSheet(
          date: DateTime(2027, 1, 4),
          slot: Slot(code: 'A', doctorId: slotDoctorId),
          config: _department(),
          seat: seat,
          monthApproved: monthApproved,
        ),
      ),
    ),
  ));
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  testWidgets('the head on a draft month gets Save, and is told nothing else',
      (tester) async {
    await _pumpSheet(tester, seat: const EditSeat.head(), monthApproved: false);
    expect(find.text('Save'), findsOneWidget);
    expect(find.text('Send to the head'), findsNothing);
    expect(find.text('Approved month · heads only'), findsNothing);
  });

  testWidgets('the head on an approved month gets Save and the mark is named',
      (tester) async {
    await _pumpSheet(tester, seat: const EditSeat.head(), monthApproved: true);
    expect(find.text('Save'), findsOneWidget);
    expect(find.text('Approved month · heads only'), findsOneWidget);
    expect(find.text('This cell will be marked as edited.'), findsOneWidget);
  });

  testWidgets('a doctor on his own shift on a draft month sends it to the head',
      (tester) async {
    await _pumpSheet(
        tester, seat: const EditSeat.doctor('doc-a'), monthApproved: false);
    expect(find.text('Send to the head'), findsOneWidget);
    expect(find.text('Save'), findsNothing,
        reason: 'he does not hold the save');
    expect(find.text('Your shift · the head approves'), findsOneWidget);
  });

  testWidgets('a doctor on his own shift on an approved month asks the head too',
      (tester) async {
    await _pumpSheet(
        tester, seat: const EditSeat.doctor('doc-a'), monthApproved: true);
    expect(find.text('Send to the head'), findsOneWidget);
    expect(find.text('Approved month · the head approves'), findsOneWidget);
  });

  testWidgets('a doctor on someone else\'s cell has no button at all',
      (tester) async {
    await _pumpSheet(
        tester, seat: const EditSeat.doctor('doc-b'), monthApproved: false,
        slotDoctorId: 'doc-a');
    expect(find.text('Save'), findsNothing);
    expect(find.text('Send to the head'), findsNothing);
    expect(find.text('Only the head changes this cell.'), findsOneWidget);
  });

  testWidgets('a doctor\'s sheet does not offer the doctor picker',
      (tester) async {
    await _pumpSheet(
        tester, seat: const EditSeat.doctor('doc-a'), monthApproved: false);
    expect(find.text('Dr Beta'), findsNothing,
        reason: 'handing a shift to another doctor is a swap, not this sheet');
  });
}
