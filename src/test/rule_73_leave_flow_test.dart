// Rule 73: annual leave - the request, the decision, and the automatic entry.
//
// test/rule_73_leave_request_test.dart covers the request as a record: it edits
// no month, a refusal and a return keep the head's reason, and an approval lands
// on the doctor's own row. This file covers the rest of the rule - what the
// approval does to the months it covers (items 3 and 4), what happens to a month
// that is already approved (item 6), and the head's amendment afterwards
// (item 5) - and it covers the doctor's second attempt after a return.
//
// Written 27 December 2026, item 68 of the change map.

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/model/review.dart';
import 'package:resus_rota/src/store/store.dart';

const _department = DepartmentConfig(
  id: 'dept-leave-flow',
  name: 'Emergency Department',
  hospital: 'Example Hospital',
  headName: 'Dr Head',
  weekendDays: [6, 7],
  coverage: {
    1: ['A', 'N'], 2: ['A', 'N'], 3: ['A', 'N'], 4: ['A', 'N'],
    5: ['A', 'N'], 6: ['A', 'N'], 7: ['A', 'N'],
  },
  shiftCodes: [
    ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
    ShiftCode(code: 'N', startMin: 20 * 60, endMin: 8 * 60, label: 'Night'),
  ],
  doctors: [
    Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
    Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
    Doctor(id: 'doc-three', name: 'Dr Three', targetShifts: 14),
    Doctor(id: 'doc-four', name: 'Dr Four', targetShifts: 14),
  ],
);

RosterRequest _leaveRequest({
  required String id,
  required String from,
  required String to,
  String month = '2026-12',
}) =>
    RosterRequest(
      id: id,
      kind: RequestKind.leave,
      byDoctorId: 'doc-one',
      month: month,
      createdAt: '2026-12-01T09:00:00',
      targetFrom: from,
      targetTo: to,
      state: RequestState.awaitingHead,
    );

Future<AppStore> _store() async {
  SharedPreferences.setMockInitialValues({});
  final store = AppStore();
  await store.load();
  await store.saveDepartment(_department);
  await store.setActiveDepartment(_department.id);
  return store;
}

/// A day in the month the doctor actually holds a shift on, so a test never
/// depends on the engine placing him on a date nobody checked.
String _aWorkedDay(MonthSchedule month, String doctorId, {String? after}) {
  for (final date in month.orderedDates) {
    if (after != null && date.compareTo(after) <= 0) continue;
    if ((month.days[date] ?? const <Slot>[])
        .any((slot) => slot.doctorId == doctorId)) {
      return date;
    }
  }
  fail('the month has no day with $doctorId on it');
}

String _key(AppStore store, int year, int month) =>
    AppStore.monthKeyFor(store.activeDepartment!.id, year, month);

void main() {
  test('rule 73 item 3: an approval takes him off the month and moves it',
      () async {
    final store = await _store();
    await store.saveMonth(
        _department.id, RosterEngine(_department, seed: 9101).generate(2026, 12));
    final before = store.monthFor(2026, 12)!;
    final day = _aWorkedDay(before, 'doc-one');
    final last = DateTime.parse(day).add(const Duration(days: 4));
    final to = dateKey(last);

    await store.addRequest(_leaveRequest(id: 'req-a', from: day, to: to));
    final answer =
        await store.answerRequest('req-a', accepted: true, reason: 'covered');

    expect(answer, isNotNull);
    expect(answer!.entry, isNotNull,
        reason: 'an approval reports what it did to the months');
    final after = store.monthFor(2026, 12)!;
    expect(
        (after.days[day] ?? const <Slot>[])
            .where((slot) => slot.doctorId == 'doc-one'),
        isEmpty,
        reason: 'an approved leave enters the month without being entered by hand');
    expect(after.revision, before.revision + 1,
        reason: 'the month changed, so its revision says so');
    expect(after.audit.where((e) => e.date == day), isNotEmpty,
        reason: 'every day taken off him is on the month\'s record');
    expect(answer.entry!.cleared[_key(store, 2026, 12)], contains(day));

    // Rule 73 item 4: it is counted with the month it enters - his number is
    // the prorated one rule 68 already computes, not a second arithmetic.
    final doctor = store.config!.doctorById('doc-one')!;
    expect(after.terms.numbers['doc-one'],
        doctor.targetFor(2026, 12, prorate: _department.prorateTarget));
    expect(after.terms.numbers['doc-one'], lessThan(14),
        reason: 'five days of leave is a smaller number, not the same one');

    // The decision is a record of its own, not only the days on his row.
    final record = store.leaveRecords.single;
    expect(record.doctorId, 'doc-one');
    expect(record.from, day);
    expect(record.requestId, 'req-a');
    expect(record.approvedBy, isNotEmpty);
  });

  test('rule 73 item 2: a refusal changes nothing at all', () async {
    final store = await _store();
    await store.saveMonth(
        _department.id, RosterEngine(_department, seed: 9102).generate(2026, 12));
    final before = store.monthFor(2026, 12)!;
    final day = _aWorkedDay(before, 'doc-one');
    final hash = before.rotaHash;

    await store.addRequest(_leaveRequest(id: 'req-b', from: day, to: day));
    final answer =
        await store.answerRequest('req-b', accepted: false, reason: 'no cover');

    expect(answer, isNull, reason: 'a refusal applies no leave');
    final after = store.monthFor(2026, 12)!;
    expect(after.rotaHash, hash);
    expect(after.revision, before.revision);
    expect(store.config!.doctorById('doc-one')!.leave, isEmpty);
    expect(store.leaveRecords, isEmpty);
    expect(store.requests.single.reason, 'no cover');
  });

  test('rule 73 item 2: a return reaches the doctor, he amends it, and it comes back',
      () async {
    final store = await _store();
    await store.saveMonth(
        _department.id, RosterEngine(_department, seed: 9103).generate(2026, 12));
    final month = store.monthFor(2026, 12)!;
    final first = _aWorkedDay(month, 'doc-one');
    final second = month.orderedDates
        .firstWhere((d) => d != first && d.compareTo(first) > 0,
            orElse: () => first);

    await store.addRequest(_leaveRequest(id: 'req-c', from: first, to: first));
    final returned = await store.returnRequest('req-c', note: 'move it a week later');

    expect(returned!.state, RequestState.returnedForAmendment);
    expect(returned.decisionNote, 'move it a week later');
    expect(returned.targetFrom, first, reason: 'what he asked for is still there');

    final again = await store.resubmitRequest('req-c',
        from: second, to: second, note: 'moved to $second');

    expect(again!.state, RequestState.awaitingHead,
        reason: 'the amended request is the head\'s to answer again');
    expect(again.targetFrom, second);
    expect(again.targetTo, second);
    expect(again.decisionNote, 'move it a week later',
        reason: 'the head\'s reason for returning it is not overwritten');
    expect(again.resubmittedAt, isNotNull);

    // And the head can now approve the amended one.
    await store.answerRequest('req-c', accepted: true, reason: 'fine now');
    final after = store.monthFor(2026, 12)!;
    expect(
        (after.days[second] ?? const <Slot>[])
            .where((slot) => slot.doctorId == 'doc-one'),
        isEmpty);
  });

  test('rule 73 item 3: a leave that crosses two months enters both', () async {
    final store = await _store();
    await store.saveMonth(
        _department.id, RosterEngine(_department, seed: 9104).generate(2026, 12));
    await store.saveMonth(
        _department.id, RosterEngine(_department, seed: 9105).generate(2027, 1));

    final decBefore = store.monthFor(2026, 12)!;
    final janBefore = store.monthFor(2027, 1)!;
    final decRevision = decBefore.revision;
    final janRevision = janBefore.revision;

    await store.addRequest(_leaveRequest(
        id: 'req-d', from: '2026-12-30', to: '2027-01-02', month: '2026-12'));
    final answer =
        await store.answerRequest('req-d', accepted: true, reason: 'booked');

    expect(answer!.entry!.touchedAnything, isTrue);
    expect(store.monthFor(2026, 12)!.revision, decRevision + 1,
        reason: 'the December half enters December');
    expect(store.monthFor(2027, 1)!.revision, janRevision + 1,
        reason: 'the January half enters January, with nobody typing it there');

    for (final day in ['2026-12-30', '2026-12-31', '2027-01-01', '2027-01-02']) {
      final month = store.monthFor(
          int.parse(day.substring(0, 4)), int.parse(day.substring(5, 7)))!;
      expect(
          (month.days[day] ?? const <Slot>[])
              .where((slot) => slot.doctorId == 'doc-one'),
          isEmpty,
          reason: 'he is on approved leave on $day');
    }
    // Rule 73 item 4: counted with both months, each by its own prorating.
    final doctor = store.config!.doctorById('doc-one')!;
    expect(store.monthFor(2026, 12)!.terms.numbers['doc-one'],
        doctor.targetFor(2026, 12, prorate: _department.prorateTarget));
    expect(store.monthFor(2027, 1)!.terms.numbers['doc-one'],
        doctor.targetFor(2027, 1, prorate: _department.prorateTarget));
  });

  test('rule 73 item 6: an approved month keeps every shift it holds', () async {
    final store = await _store();
    await store.saveMonth(
        _department.id, RosterEngine(_department, seed: 9106).generate(2026, 12));
    final draft = store.monthFor(2026, 12)!;
    final day = _aWorkedDay(draft, 'doc-one');
    final outcome = await store.approveMonth(_department.id, draft,
        overrideReason: 'the test signs the month to check the guard');
    expect(outcome.approved, isTrue, reason: 'the month has to be approved first');
    final signed = store.monthFor(2026, 12)!;
    final hash = signed.rotaHash;
    final revision = signed.revision;

    await store.addRequest(_leaveRequest(id: 'req-e', from: day, to: day));
    final answer =
        await store.answerRequest('req-e', accepted: true, reason: 'approved leave');

    final entry = answer!.entry!;
    expect(entry.held[_key(store, 2026, 12)], contains(day),
        reason: 'the head is told the leave landed on a signed month');
    final after = store.monthFor(2026, 12)!;
    expect(after.rotaHash, hash, reason: 'no shift anyone has worked moves');
    expect(after.revision, revision);
    expect(store.leaveRecords.single.heldMonths, contains(_key(store, 2026, 12)),
        reason: 'the telling survives a restart');
  });

  test('rule 73 item 5: the head\'s amendment is a record with its own date',
      () async {
    final store = await _store();
    await store.saveMonth(
        _department.id, RosterEngine(_department, seed: 9107).generate(2026, 12));
    final month = store.monthFor(2026, 12)!;
    final day = _aWorkedDay(month, 'doc-one');

    await store.addRequest(_leaveRequest(id: 'req-f', from: day, to: day));
    await store.answerRequest('req-f', accepted: true, reason: 'covered');
    final record = store.leaveRecords.single;

    final refused = await store.amendLeave(record.id,
        from: day, to: '2026-12-14', reason: '  ');
    expect(refused, isNull,
        reason: 'an amendment with no reason is a silent change to a record');

    final entry = await store.amendLeave(record.id,
        from: day, to: '2026-12-14', reason: 'his flight changed');

    expect(entry, isNotNull);
    final amended = store.leaveRecords.single;
    expect(amended.from, day);
    expect(amended.to, '2026-12-14');
    expect(amended.amendments, hasLength(1));
    final amendment = amended.amendments.single;
    expect(amendment.reason, 'his flight changed');
    expect(amendment.previousTo, day);
    expect(amendment.at, isNotEmpty, reason: 'the record carries its own date');
    expect(amendment.by, isNotEmpty);

    // The days he holds are his own row's, so the new range is on it.
    final doctor = store.config!.doctorById('doc-one')!;
    expect(
        doctor.leave.any((r) => r.from == day && r.to == '2026-12-14'), isTrue);
    expect(doctor.unavailableDates, contains('2026-12-14'));
  });
}
