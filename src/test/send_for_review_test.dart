// Sending a month to the doctors, from inside the app.
//
// This is the first half: the app writes the record the doctor side will read on
// the 30th, and nobody can answer yet. So the test is about the record, not the
// round trip - the same MonthReview, the names written at the send, the window
// the department set, and the month moved to inReview.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/model/review.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/month.dart';

DepartmentConfig _department({int reviewHours = 72, String head = 'Dr Head'}) =>
    DepartmentConfig(
      id: 'dept-ed',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: head,
      headTitle: 'Consultant',
      reviewHours: reviewHours,
      weekendDays: const [5, 6],
      coverage: const {1: ['A'], 2: ['A'], 3: ['A'], 4: ['A'], 5: ['A'], 6: ['A'], 7: ['A']},
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
      ],
      doctors: const [
        Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 2),
        Doctor(id: 'doc-beta', name: 'Dr Beta', targetShifts: 1),
        Doctor(id: 'doc-zero', name: 'Dr Zero', targetShifts: 0),
      ],
    );

MonthSchedule _draft() => MonthSchedule(
      year: 2026,
      month: 12,
      days: {
        '2026-12-01': [
          Slot(code: 'A', doctorId: 'doc-alpha'),
          Slot(code: 'A', doctorId: 'doc-beta'),
        ],
      },
      report: const GenerationReport(required: 2, filled: 2),
      state: MonthState.saved,
      terms: const MonthTerms(numbers: {'doc-alpha': 2, 'doc-beta': 1}),
    );

void main() {
  test('the send writes the record the doctor side reads', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveDepartment(_department());
    await store.saveMonth('dept-ed', _draft());

    final refusal = await store.sendMonthForReview('dept-ed', _draft(),
        at: '2026-12-10T09:00:00.000');
    expect(refusal, isNull, reason: 'nothing refused it');

    final month = store.monthFor(2026, 12)!;
    final review = month.review!;
    expect(month.state, MonthState.inReview);
    expect(review.status, MonthStatus.inReview);
    expect(review.sentAt, '2026-12-10T09:00:00.000');
    expect(review.deadlineHours, 72, reason: 'the department default');
    expect(review.deadlineAt, '2026-12-13T09:00:00.000');
    expect(review.sentTo, ['doc-alpha', 'doc-beta'],
        reason: 'only doctors with a number in this month are asked; Dr Zero '
            'has none, so a window does not open for him');
    expect(review.sentNames,
        {'doc-alpha': 'Dr Alpha', 'doc-beta': 'Dr Beta'},
        reason: 'the names are written now, so a doctor renamed or departed '
            'later keeps the name he was sent under');
    expect(review.sentBy, 'Dr Head, Consultant',
        reason: 'the head signature is the identity the approval already uses');
    expect(review.history.map((h) => h.to), contains(MonthStatus.inReview));
  });

  test('the window is the department setting, not a constant', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveDepartment(_department(reviewHours: 24));
    await store.saveMonth('dept-ed', _draft());

    await store.sendMonthForReview('dept-ed', _draft(),
        at: '2026-12-10T09:00:00.000');
    final review = store.monthFor(2026, 12)!.review!;
    expect(review.deadlineHours, 24);
    expect(review.deadlineAt, '2026-12-11T09:00:00.000');
  });

  test('a month already with the doctors is not sent twice', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveDepartment(_department());
    await store.saveMonth('dept-ed', _draft());
    await store.sendMonthForReview('dept-ed', _draft(),
        at: '2026-12-10T09:00:00.000');

    final second = await store.sendMonthForReview('dept-ed', _draft(),
        at: '2026-12-11T09:00:00.000');
    expect(second, 'sendRefusedAlreadySent');
    expect(store.monthFor(2026, 12)!.review!.sentAt, '2026-12-10T09:00:00.000',
        reason: 'the first send stands; a second would rewrite the notice');
  });

  test('a department with no head identity cannot send', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveDepartment(_department(head: ''));
    await store.saveMonth('dept-ed', _draft());

    final refusal = await store.sendMonthForReview('dept-ed', _draft());
    expect(refusal, 'needHead');
    expect(store.monthFor(2026, 12)!.state, MonthState.saved,
        reason: 'nothing moved');
  });

  testWidgets('the button is on the month and the dialog says what it does',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveDepartment(_department());
    await store.saveMonth('dept-ed', _draft());
    final month = store.monthFor(2026, 12)!;

    await tester.pumpWidget(AppScope(
      store: store,
      child: MaterialApp(home: MonthPage(schedule: month)),
    ));
    await tester.pumpAndSettle();

    final send = find.text('Send to the doctors');
    await tester.ensureVisible(send);
    await tester.pumpAndSettle();
    await tester.tap(send);
    await tester.pumpAndSettle();

    expect(find.text('It goes to this many doctors: 2'), findsOneWidget,
        reason: 'the head sees how many people he is about to tell');
    expect(find.text('They have this many hours to answer: 72 hours'),
        findsOneWidget);
    expect(find.textContaining('No one can answer yet'), findsOneWidget,
        reason: 'the build has no doctor side and the dialog says so rather '
            'than implying a window is running');

    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(store.monthFor(2026, 12)!.state, MonthState.inReview);
  });
}
