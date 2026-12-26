// When the head may force a review closed, and when the screen must not offer it.
// Requirement: no force action before the deadline, because silence counts as
// consent only after the window; but an objection freezes the clock, so force
// has to be there even before the deadline, because the window no longer governs.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/model/review.dart';

MonthReview _review({
  String? sentAt = '2026-12-10T09:00:00.000',
  Map<String, ReviewResponse> responses = const {},
}) =>
    MonthReview(
      revision: 1,
      deadlineHours: 72,
      sentAt: sentAt,
      sentBy: 'head-1',
      sentTo: const ['doc-alpha', 'doc-beta'],
      responses: responses,
      status: MonthStatus.inReview,
    );

const _answered = ReviewResponse(
  doctorId: 'doc-alpha',
  answer: ReviewAnswer.approved,
  at: '2026-12-10T11:00:00.000',
);

const _objected = ReviewResponse(
  doctorId: 'doc-alpha',
  answer: ReviewAnswer.objected,
  at: '2026-12-10T11:00:00.000',
);

void main() {
  test('not offered before the deadline when nobody objected', () {
    final r = _review(responses: {'doc-alpha': _answered});
    expect(r.canForceAt('2026-12-12T09:00:00.000'), isFalse,
        reason: 'the window is still governing; silence has not become consent');
    expect(r.canForceAt('2026-12-13T08:59:00.000'), isFalse,
        reason: 'one minute early is still early');
  });

  test('offered once the deadline has passed', () {
    final r = _review(responses: {'doc-alpha': _answered});
    expect(r.canForceAt('2026-12-13T09:00:00.000'), isTrue,
        reason: 'the deadline itself counts as passed: nothing is left to wait for');
    expect(r.canForceAt('2026-12-14T09:00:00.000'), isTrue);
  });

  test('offered at once when a doctor objected, before the deadline', () {
    final r = _review(responses: {'doc-alpha': _objected});
    expect(r.canForceAt('2026-12-10T12:00:00.000'), isTrue,
        reason: 'an objection freezes the clock, so the window cannot end it');
  });

  test('not offered on a review that is already closed', () {
    final approved = _review().force(
        headId: 'head-1', at: '2026-12-11T10:00:00.000', reason: 'objection');
    expect(approved.canForceAt('2026-12-20T09:00:00.000'), isFalse,
        reason: 'a closed review has nothing left to force');
  });

  test('an unknown deadline refuses rather than guesses', () {
    final r = _review(sentAt: null);
    expect(r.canForceAt('2027-01-01T00:00:00.000'), isFalse,
        reason: 'no sent time means no deadline, and an unknown deadline is not '
            'a passed one');
  });
}
