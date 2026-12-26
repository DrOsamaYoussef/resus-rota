// The actions panel must read the month from the store, not from the snapshot
// the page was opened with.
//
// Found on the served site: after approving over an objection the panel kept
// saying "Sent to the doctors, waiting for their answers" and the approve
// button stayed on screen, while storage already held the approved month. A
// head who presses and sees nothing change presses again, and a second approval
// on a closed month is the kind of thing that ends up in a history nobody can
// explain.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/model/review.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/month.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-ed',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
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
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
      ],
      doctors: [
        Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 1),
        Doctor(id: 'doc-beta', name: 'Dr Beta', targetShifts: 1),
      ],
    );

MonthSchedule _inReviewMonth() {
  final sentAt = DateTime.now()
      .subtract(const Duration(hours: 1))
      .toIso8601String();
  final review = MonthReview(
    revision: 1,
    deadlineHours: 72,
    sentAt: sentAt,
    sentBy: 'Dr Head',
    sentTo: const ['doc-alpha', 'doc-beta'],
    sentNames: const {'doc-alpha': 'Dr Alpha', 'doc-beta': 'Dr Beta'},
    responses: {
      'doc-alpha': ReviewResponse(
          doctorId: 'doc-alpha',
          answer: ReviewAnswer.objected,
          at: DateTime.now().toIso8601String()),
    },
    status: MonthStatus.inReview,
  );
  return MonthSchedule(
    year: 2026,
    month: 12,
    days: {
      '2026-12-01': [Slot(code: 'A', doctorId: 'doc-alpha')],
    },
    report: const GenerationReport(required: 1, filled: 1),
    state: MonthState.inReview,
    review: review,
  );
}

void main() {
  testWidgets('approving over an objection updates the panel on the same screen',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveDepartment(_department());
    await store.saveMonth('dept-ed', _inReviewMonth());
    final month = store.monthFor(2026, 12)!;

    await tester.pumpWidget(AppScope(
      store: store,
      child: MaterialApp(home: MonthPage(schedule: month)),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('Sent to the doctors'), findsOneWidget,
        reason: 'the review is open, so the panel says so');

    final force = find.text('Approve over the objection');
    await tester.ensureVisible(force);
    await tester.pumpAndSettle();
    await tester.tap(force);
    await tester.pumpAndSettle();

    await tester.enterText(
        find.byType(TextField), 'approved over the objection');
    await tester.tap(find.text('Approve and record'));
    await tester.pumpAndSettle();

    // The store has it...
    expect(store.monthFor(2026, 12)!.state, MonthState.approved);
    expect(store.monthFor(2026, 12)!.review!.path, ApprovalPath.forced);

    // ...and the screen must show the same thing, without leaving the page.
    expect(find.textContaining('Sent to the doctors'), findsNothing,
        reason: 'the open-review panel must not survive the approval');
    expect(find.text('Approve over the objection'), findsNothing,
        reason: 'the force button must not be pressable a second time');
    expect(find.textContaining('Approved over an objection'), findsOneWidget,
        reason: 'the closure record has to appear where the review was');
    expect(find.textContaining('approved over the objection'), findsWidgets,
        reason: 'and the reason it was approved over the objection is on it');
    expect(find.text('Never answered:'), findsOneWidget,
        reason: 'and the doctor who never answered is still named');
  });
}
