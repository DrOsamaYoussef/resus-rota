// Rule 73: annual leave - the request, the decision, and the automatic entry.
//
// The leave path in this tree is a DoctorMessage of kind leave that becomes a
// RosterRequest in the head's inbox, and the head answers it through
// store.answerRequest. This file asserts the parts of rule 73 that path can
// carry:
//   * the request is a record of its own: adding it does not touch the month;
//   * a refusal and a return are recorded with their reason;
//   * an approval is recorded, and the days land on the doctor's own record, so
//     a month built afterwards does not put him on them.
// What is not asserted here: the head being notified, and the rebuild of an
// already-approved month. Both are the review screen's job and need a widget
// test; this file says so rather than passing them by default.
//
// Written 27 December 2026 on branch rule36-share, for the rule-numbered suite.

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/model/review.dart';
import 'package:resus_rota/src/store/store.dart';

const _department = DepartmentConfig(
  id: 'dept-leave',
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

RosterRequest _leaveRequest(String id) => RosterRequest(
      id: id,
      kind: RequestKind.leave,
      byDoctorId: 'doc-one',
      month: '2026-12',
      createdAt: '2026-12-01T09:00:00',
      targetFrom: '2026-12-10',
      targetTo: '2026-12-12',
      state: RequestState.awaitingHead,
    );

Future<AppStore> _storeWithMonth() async {
  SharedPreferences.setMockInitialValues({});
  final store = AppStore();
  await store.load();
  await store.saveDepartment(_department);
  await store.setActiveDepartment(_department.id);
  await store.saveMonth(_department.id, RosterEngine(_department, seed: 7301).generate(2026, 12));
  return store;
}

void main() {
  test('rule 73: the request is a record; the month does not move until it is answered',
      () async {
    final store = await _storeWithMonth();
    final before = store.monthFor(2026, 12)!.revision;
    final daysBefore = {
      for (final e in store.monthFor(2026, 12)!.days.entries)
        e.key: e.value.map((s) => '${s.code}:${s.doctorId}').join(',')
    };

    await store.addRequest(_leaveRequest('req-1'));

    expect(store.requests.single.state, RequestState.awaitingHead);
    expect(store.monthFor(2026, 12)!.revision, before,
        reason: 'a request is not a change to the month');
    final daysAfter = {
      for (final e in store.monthFor(2026, 12)!.days.entries)
        e.key: e.value.map((s) => '${s.code}:${s.doctorId}').join(',')
    };
    expect(daysAfter, daysBefore);
  });

  test('rule 73: a refusal is recorded with its reason', () async {
    final store = await _storeWithMonth();
    await store.addRequest(_leaveRequest('req-2'));

    // A refusal returns no LeaveAnswer - the answer object is the leave that was
    // applied, and a refusal applies nothing. The record is the state below.
    await store.answerRequest('req-2', accepted: false, reason: 'no cover that week');

    final recorded = store.requests.single;
    expect(recorded.state, RequestState.refusedByHead);
    expect(recorded.reason, 'no cover that week',
        reason: 'a refusal without a reason is not a decision');
  });

  test('rule 73: a return for amendment keeps the reason and stays open', () async {
    final store = await _storeWithMonth();
    await store.addRequest(_leaveRequest('req-3'));

    await store.returnRequest('req-3', note: 'move it a week later');

    final recorded = store.requests.single;
    expect(recorded.state, RequestState.returnedForAmendment);
    expect(recorded.decisionNote, 'move it a week later');
  });

  test('rule 73: an approval lands on the doctor, and a month built after it leaves those days', () async {
    final store = await _storeWithMonth();
    await store.addRequest(_leaveRequest('req-4'));

    await store.answerRequest('req-4', accepted: true, reason: 'covered');

    final approved = store.requests.single;
    expect(approved.state, RequestState.approved);
    final doctor = store.config!.doctorById('doc-one')!;
    final covered = doctor.leave.any((range) =>
        range.from == '2026-12-10' || range.from.startsWith('2026-12-10'));
    expect(covered, isTrue,
        reason: 'an approved leave is on the doctor\'s own record, not only in the inbox');

    final rebuilt = RosterEngine(store.config!, seed: 7302).generate(2026, 12);
    for (final day in ['2026-12-10', '2026-12-11', '2026-12-12']) {
      final on = (rebuilt.days[day] ?? const <Slot>[])
          .where((s) => s.doctorId == 'doc-one')
          .toList();
      expect(on, isEmpty, reason: 'he is on approved leave on $day');
    }
  });
}
