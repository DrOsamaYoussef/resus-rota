// The review field on a saved month: absent until the month is sent, and
// carried through storage key for key once it is. The shape is the one
// `lib/src/model/review.dart` already defines and the doctor-side lane writes
// to `rota_months.review_json`, so this test is about the wire, not the design.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/model/review.dart';

MonthSchedule _month({MonthReview? review}) => MonthSchedule(
      year: 2026,
      month: 12,
      days: {
        '2026-12-02': [Slot(code: 'A', doctorId: 'doc-alpha')],
      },
      report: const GenerationReport(required: 1, filled: 1),
      review: review,
    );

MonthReview _review() => MonthReview(
      revision: 2,
      deadlineHours: 72,
      sentAt: '2026-12-10T09:00:00.000',
      sentBy: 'head-1',
      sentTo: const ['doc-alpha', 'doc-beta'],
      responses: {
        'doc-alpha': const ReviewResponse(
          doctorId: 'doc-alpha',
          answer: ReviewAnswer.approved,
          at: '2026-12-10T11:00:00.000',
        ),
      },
      status: MonthStatus.inReview,
      history: const [
        StateChange(
          from: MonthStatus.draft,
          to: MonthStatus.inReview,
          at: '2026-12-10T09:00:00.000',
          actorId: 'head-1',
          reason: 'sent for review',
        ),
      ],
    );

void main() {
  test('a month that was never sent writes no review key at all', () {
    final json = _month().toJson();
    expect(json.containsKey('review'), isFalse,
        reason: 'a month nobody sent must not carry a review, so the key is '
            'absent rather than null: an old file and a never-sent month then '
            'read the same way');
    final back = MonthSchedule.fromJson(json);
    expect(back.review, isNull,
        reason: 'and it comes back as no review, not as a default one');
  });

  test('an old saved month with no review key reads as no review', () {
    // Exactly what is on disk for every month saved before this field existed.
    final json = _month().toJson();
    expect(json['review'], isNull);
    final back = MonthSchedule.fromJson(json);
    expect(back.review, isNull);
  });

  test('a sent month carries its review through storage key for key', () {
    final original = _review();
    final json = _month(review: original).toJson();
    final wire = json['review'] as Map<String, dynamic>;
    for (final key in const [
      'deadlineHours',
      'sentAt',
      'sentTo',
      'responses',
      'status',
      'history',
    ]) {
      expect(wire.containsKey(key), isTrue,
          reason: 'the doctor-side lane writes these keys; $key must survive '
              'the round trip or the two sides are not on one shape');
    }
    final back = MonthSchedule.fromJson(json).review!;
    expect(back.revision, 2);
    expect(back.deadlineHours, 72);
    expect(back.sentAt, original.sentAt);
    expect(back.sentBy, 'head-1');
    expect(back.sentTo, original.sentTo);
    expect(back.status, MonthStatus.inReview);
    expect(back.responses['doc-alpha']!.answer, ReviewAnswer.approved);
    expect(back.responses.containsKey('doc-beta'), isFalse,
        reason: 'beta has not answered; a missing response is not an answer');
    expect(back.history.length, 1);
    expect(back.deadlineAt, original.deadlineAt);
  });


  test('copyWith keeps the review when it is not named', () {
    final month = _month(review: _review());
    final revised = month.copyWith(revision: 3);
    expect(revised.review, isNotNull,
        reason: 'a revision bump is not a reason to lose the review');
    expect(revised.review!.sentAt, '2026-12-10T09:00:00.000');
  });
}
