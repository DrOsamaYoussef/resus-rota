// How a review closed is a fact about the department, not a status word.
//
// Everyone answering and nobody objecting are different things, and a month
// that reads as if the department agreed when what happened is that nobody
// objected is a false record of consent. So the closed review says which it
// was, and when it was by silence it names the people who never answered.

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

const _approvedAnswer = ReviewResponse(
  doctorId: 'doc-alpha',
  answer: ReviewAnswer.approved,
  at: '2026-12-10T11:00:00.000',
);

MonthReview _closed(ApprovalPath path,
        {Map<String, ReviewResponse> responses = const {},
        String? forcedBy,
        String? forcedReason}) =>
    MonthReview(
      revision: 1,
      deadlineHours: 72,
      sentAt: '2026-12-10T09:00:00.000',
      sentBy: 'head-1',
      sentTo: const ['doc-alpha', 'doc-beta'],
      sentNames: const {'doc-alpha': 'Dr Alpha', 'doc-beta': 'Dr Beta'},
      responses: responses,
      status: MonthStatus.approved,
      path: path,
      closedAt: '2026-12-13T09:00:00.000',
      forcedBy: forcedBy,
      forcedReason: forcedReason,
    );

Future<void> _pump(WidgetTester tester, MonthReview review) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: MonthReviewPanel(review: review, config: _department()),
    ),
  ));
}

void main() {
  testWidgets('a month approved by silence says so and names who never answered',
      (tester) async {
    await _pump(
      tester,
      _closed(ApprovalPath.deemed, responses: {'doc-alpha': _approvedAnswer}),
    );

    expect(find.textContaining('Approved by silence'), findsOneWidget,
        reason: 'the fact of the approval is stated as silence, not agreement');
    expect(find.text('Never answered:'), findsOneWidget);
    expect(find.text('Dr Beta'), findsOneWidget,
        reason: 'the person who never answered is named on the month itself');
    expect(find.textContaining('everyone answered'), findsNothing,
        reason: 'nobody said the department agreed, so it must not read that way');
    expect(find.text('1 of 2 answered'), findsOneWidget);
  });

  testWidgets('a month everyone answered says that instead', (tester) async {
    await _pump(
      tester,
      _closed(ApprovalPath.allApproved, responses: {
        'doc-alpha': _approvedAnswer,
        'doc-beta': const ReviewResponse(
            doctorId: 'doc-beta',
            answer: ReviewAnswer.approved,
            at: '2026-12-11T09:00:00.000'),
      }),
    );

    expect(find.textContaining('everyone answered'), findsOneWidget);
    expect(find.textContaining('Approved by silence'), findsNothing);
    expect(find.text('Never answered:'), findsNothing);
    expect(find.text('Dr Beta'), findsNothing,
        reason: 'he answered, so he is not on a list of people who did not');
  });

  testWidgets('a forced month carries who approved it and why', (tester) async {
    await _pump(
      tester,
      _closed(ApprovalPath.forced,
          responses: {'doc-alpha': _approvedAnswer},
          forcedBy: 'Dr Head',
          forcedReason: 'the objection was about a day already worked'),
    );

    expect(find.textContaining('Approved over an objection'), findsOneWidget);
    expect(find.textContaining('Dr Head'), findsOneWidget,
        reason: 'a forced approval that leaves no name is a silent edit');
    expect(find.textContaining('the objection was about a day already worked'),
        findsOneWidget,
        reason: 'the reason travels with the month afterwards');
    expect(find.text('Dr Beta'), findsOneWidget,
        reason: 'and the month still names the doctor who never answered');
  });
}
