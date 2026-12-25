import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/model/review.dart';
import 'package:resus_rota/src/store/store.dart';

/// The head's inbox as behaviour, not as words on a screen.
///
/// Three things it asserts:
///   * a swap waits for the other doctor, and the head cannot decide it first;
///   * a request is answered once, and an answered request takes no second
///     answer;
///   * the head has a third answer that is neither an approval nor a refusal,
///     and it keeps the doctor's own words.
///
/// Nothing here reads a label off the page, so the screen can be reworded,
/// translated or redrawn without changing what these say.
void main() {
  Future<AppStore> freshStore() async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveConfig(const DepartmentConfig(
      id: 'dept-inbox',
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
    return store;
  }

  RosterRequest swap() => const RosterRequest(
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
      );

  RosterRequest leave() => const RosterRequest(
        id: 'req-leave',
        kind: RequestKind.leave,
        byDoctorId: 'doc-one',
        month: '2027-01',
        createdAt: '2026-12-25T20:05:00.000',
        targetFrom: '2027-01-11',
        targetTo: '2027-01-12',
        state: RequestState.awaitingHead,
        reason: 'travel',
      );

  test('a swap enters with the other doctor, and the head cannot decide it',
      () async {
    final store = await freshStore();
    final added = await store.addRequest(swap());

    expect(added.state, RequestState.awaitingColleague,
        reason: 'the two doctors answer each other before the head is asked');
    expect(added.canHeadDecide, isFalse);

    // A decision from the head while it is still with the other doctor is not
    // taken, and changes nothing.
    final after =
        await store.answerRequest(added.id, accepted: true, reason: '');
    expect(after, isNull);
    expect(store.requests.single.state, RequestState.awaitingColleague);
  });

  test('the other doctor agrees, and only then does it reach the head',
      () async {
    final store = await freshStore();
    final added = await store.addRequest(swap());

    final answered =
        await store.answerSwap(added.id, accepted: true, reason: '');
    expect(answered, isNotNull);
    final a = answered!;
    expect(a.state, RequestState.awaitingHead);
    expect(a.colleagueAt, isNotNull);
    expect(a.canHeadDecide, isTrue);
    expect(a.reason, 'my sister is getting married',
        reason: "the doctor's own words survive the other doctor's answer");
  });

  test('the other doctor refuses, and the head is never asked', () async {
    final store = await freshStore();
    final added = await store.addRequest(swap());

    final answered = await store.answerSwap(added.id,
        accepted: false, reason: 'I am on leave that week');
    expect(answered, isNotNull);
    final a = answered!;
    expect(a.state, RequestState.refusedByColleague);
    expect(a.canHeadDecide, isFalse);
    expect(a.decisionNote, 'I am on leave that week');

    expect(await store.answerRequest(added.id, accepted: true, reason: ''),
        isNull);
    expect(store.requests.single.state, RequestState.refusedByColleague);
  });

  test('the head sends a request back instead of answering it', () async {
    final store = await freshStore();
    final added = await store.addRequest(leave());
    expect(added.canHeadDecide, isTrue,
        reason: 'a leave goes straight to the head');

    final sentBack =
        await store.returnRequest(added.id, note: 'which two days exactly?');
    expect(sentBack, isNotNull);
    final back = sentBack!;
    expect(back.state, RequestState.returnedForAmendment);
    expect(back.canHeadDecide, isFalse,
        reason: 'the next move is the doctor, not the head');
    expect(back.headAt, isNotNull);
    // It is not a refusal: the doctor's own words are still there, and the
    // head's note is kept beside them rather than on top of them.
    expect(back.reason, 'travel');
    expect(back.decisionNote, 'which two days exactly?');
  });

  test('an answered request takes no second answer', () async {
    final store = await freshStore();
    final added = await store.addRequest(leave());
    await store.answerRequest(added.id, accepted: false, reason: 'no');

    expect(store.requests.single.state, RequestState.refusedByHead);
    await store.returnRequest(added.id, note: 'changed my mind');
    expect(store.requests.single.state, RequestState.refusedByHead,
        reason: 'a refusal stays a refusal');
  });

  test('a request keeps its state and its note across a reload', () async {
    final store = await freshStore();
    final added = await store.addRequest(leave());
    await store.returnRequest(added.id, note: 'which two days exactly?');

    final reloaded = AppStore();
    await reloaded.load();
    final back = reloaded.requests.single;
    expect(back.state, RequestState.returnedForAmendment);
    expect(back.reason, 'travel');
    expect(back.decisionNote, 'which two days exactly?');
  });
}
