// The in-review panel: what a head sees while the doctors are answering.
// He has to be able to name the people who have not answered, because that is
// the only action the screen leaves him - chasing them.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/model/review.dart';
import 'package:resus_rota/src/ui/month.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-ed',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
      weekendDays: [5, 6],
      coverage: {1: ['A']},
      shiftCodes: [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
      ],
      doctors: [
        Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 10),
        Doctor(id: 'doc-beta', name: 'Dr Beta', targetShifts: 10),
      ],
    );

MonthReview _review({
  Map<String, ReviewResponse> responses = const {},
  List<String> sentTo = const ['doc-alpha', 'doc-beta'],
  Map<String, String> sentNames = const {},
}) =>
    MonthReview(
      revision: 1,
      deadlineHours: 72,
      sentAt: '2026-12-10T09:00:00.000',
      sentBy: 'head-1',
      sentTo: sentTo,
      sentNames: sentNames,
      responses: responses,
      status: MonthStatus.inReview,
    );

Future<void> _pump(WidgetTester tester, MonthReview review,
    {DepartmentConfig? config, Map<String, String> departedNames = const {}}) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: MonthReviewPanel(
        review: review,
        config: config ?? _department(),
        departedNames: departedNames,
      ),
    ),
  ));
}

void main() {
  testWidgets('a half-answered review names the doctor who has not answered',
      (tester) async {
    await _pump(
      tester,
      _review(responses: {
        'doc-alpha': const ReviewResponse(
          doctorId: 'doc-alpha',
          answer: ReviewAnswer.approved,
          at: '2026-12-10T11:00:00.000',
        ),
      }),
    );

    expect(find.text('1 of 2 answered'), findsOneWidget,
        reason: 'how many have answered is the first thing he reads');
    expect(find.text('Dr Beta'), findsOneWidget,
        reason: 'the one who has not answered is named, not just counted');
    expect(find.text('Dr Alpha'), findsNothing,
        reason: 'a doctor who answered is not on the chase list');
    expect(find.textContaining('2026-12-10 09:00'), findsOneWidget,
        reason: 'when it was sent');
    expect(find.textContaining('2026-12-13 09:00'), findsOneWidget,
        reason: 'the deadline is sentAt plus the deadline hours, 72 here');
    expect(find.text('Everyone has answered.'), findsNothing);
  });

  testWidgets('a fully answered review says so and lists nobody',
      (tester) async {
    await _pump(
      tester,
      _review(responses: {
        'doc-alpha': const ReviewResponse(
            doctorId: 'doc-alpha',
            answer: ReviewAnswer.approved,
            at: '2026-12-10T11:00:00.000'),
        'doc-beta': const ReviewResponse(
            doctorId: 'doc-beta',
            answer: ReviewAnswer.approved,
            at: '2026-12-10T12:00:00.000'),
      }),
    );

    expect(find.text('2 of 2 answered'), findsOneWidget);
    expect(find.text('Everyone has answered.'), findsOneWidget);
    expect(find.text('Not yet answered:'), findsNothing);
    expect(find.text('Dr Beta'), findsNothing);
  });

  testWidgets('a departed doctor is named by what the month recorded for him',
      (tester) async {
    // He left the department, so the live list no longer holds him. The month
    // carries the name he was known by, and that is the person the head was
    // told about when it was sent - not an id he cannot act on.
    await _pump(
      tester,
      _review(sentTo: const ['doc-alpha', 'doc-gone']),
      departedNames: const {'doc-gone': 'Dr Gone'},
    );

    expect(find.text('0 of 2 answered'), findsOneWidget);
    expect(find.text('Dr Gone'), findsOneWidget,
        reason: 'the name the month recorded is what the head can act on');
    expect(find.text('doc-gone'), findsNothing,
        reason: 'an id is not a person he can chase');
  });

  testWidgets('a person the app can name nowhere is still listed, by id',
      (tester) async {
    // Neither the month nor the department can name him. He is still somebody
    // the month is waiting on, so he is shown rather than dropped: hiding him
    // would make the count and the list disagree about how many are silent.
    await _pump(tester, _review(sentTo: const ['doc-alpha', 'doc-gone']));

    expect(find.text('0 of 2 answered'), findsOneWidget);
    expect(find.text('doc-gone'), findsOneWidget);
  });


  testWidgets('the name recorded at the send beats every later reconstruction',
      (tester) async {
    // He was sent the month as "Dr Beta", left, and the department now holds
    // the same id under another name. The notice said "Dr Beta", so that is
    // who the head is chasing - the send is the record, the rest are guesses.
    await _pump(
      tester,
      _review(
        sentTo: const ['doc-alpha', 'doc-gone'],
        sentNames: const {'doc-gone': 'Dr Beta'},
      ),
      departedNames: const {'doc-gone': 'Dr Left-Under-Another-Name'},
    );

    expect(find.text('Dr Beta'), findsOneWidget,
        reason: 'the name written at the send is what the notice meant');
    expect(find.text('Dr Left-Under-Another-Name'), findsNothing,
        reason: 'a name reconstructed later does not override the one sent');
    expect(find.text('doc-gone'), findsNothing);
  });

  testWidgets('an objection is still just an answer on this panel',
      (tester) async {
    // Step 2 shows the state of the window. What an objection does to the
    // clock and to the force action is step 3, and it is not claimed here.
    await _pump(
      tester,
      _review(responses: {
        'doc-alpha': const ReviewResponse(
            doctorId: 'doc-alpha',
            answer: ReviewAnswer.objected,
            at: '2026-12-10T11:00:00.000'),
        'doc-beta': const ReviewResponse(
            doctorId: 'doc-beta',
            answer: ReviewAnswer.approved,
            at: '2026-12-10T12:00:00.000'),
      }),
    );

    expect(find.text('2 of 2 answered'), findsOneWidget);
  });
}
