// Rule 73 item 4, read beside rule 67: "the doctor's number of shifts is
// prorated over the days he is available". The month carries a number, and
// `numberForMonth` returns a month's own number untouched - right for reading a
// month, wrong for a leave landing on it, which is what left the number at 14
// after an approval.
//
// The proration therefore runs from a base the month records once
// (`MonthTerms.baseNumbers`) and never rewrites, so two leaves on the same
// month give the same answer as one leave covering both days.
//
// Written 29 December 2026, from the rule text quoted above.

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/model/review.dart';
import 'package:resus_rota/src/store/store.dart';

const _department = DepartmentConfig(
  id: 'dept-proration-base',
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

RosterRequest _leave(String id, String from, String to) => RosterRequest(
      id: id,
      kind: RequestKind.leave,
      byDoctorId: 'doc-one',
      month: '2026-12',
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
  await store.saveMonth(
      _department.id, RosterEngine(_department, seed: 9201).generate(2026, 12));
  return store;
}

/// A day in the month the doctor actually holds a shift on, so a test never
/// depends on the engine placing him on a date nobody checked.
String _aWorkedDay(MonthSchedule month, {String? after}) {
  for (final date in month.orderedDates) {
    if (after != null && date.compareTo(after) <= 0) continue;
    if ((month.days[date] ?? const <Slot>[])
        .any((slot) => slot.doctorId == 'doc-one')) {
      return date;
    }
  }
  fail('the month has no day with doc-one on it');
}

String _plus(String day, int days) =>
    dateKey(DateTime.parse(day).add(Duration(days: days)));

void main() {
  test('a month no leave touched keeps its number and records the base', () async {
    final store = await _store();
    final month = store.monthFor(2026, 12)!;
    expect(month.terms.numbers['doc-one'], 14,
        reason: 'nothing happened to this month, so nothing about it moved');
    expect(month.terms.baseNumbers['doc-one'], 14,
        reason: 'the number the month was built with is its base');
  });

  test('rule 73 item 4: an approval prorates the number from the base', () async {
    final store = await _store();
    final day = _aWorkedDay(store.monthFor(2026, 12)!);
    await store.addRequest(_leave('req-a', day, _plus(day, 4)));
    await store.answerRequest('req-a', accepted: true, reason: 'covered');

    final after = store.monthFor(2026, 12)!;
    final doctor = store.config!.doctorById('doc-one')!;
    expect(after.terms.numbers['doc-one'], lessThan(14),
        reason: 'five days away is a smaller number, not the same one');
    expect(after.terms.numbers['doc-one'],
        doctor.targetFor(2026, 12, prorate: _department.prorateTarget));
    expect(after.terms.baseNumbers['doc-one'], 14,
        reason: 'a proration writes the number, never the base');
  });

  test('a second leave prorates the base again, not the prorated number',
      () async {
    final store = await _store();
    final first = _aWorkedDay(store.monthFor(2026, 12)!);
    await store.addRequest(_leave('req-a', first, _plus(first, 2)));
    await store.answerRequest('req-a', accepted: true, reason: 'covered');
    final once = store.monthFor(2026, 12)!.terms.numbers['doc-one']!;

    final second = _aWorkedDay(store.monthFor(2026, 12)!, after: _plus(first, 2));
    await store.addRequest(_leave('req-b', second, _plus(second, 1)));
    await store.answerRequest('req-b', accepted: true, reason: 'covered');

    final after = store.monthFor(2026, 12)!;
    final doctor = store.config!.doctorById('doc-one')!;
    // One proration over every day he is away, not a proration of a proration:
    // the second answer is what a single leave covering both ranges gives.
    expect(after.terms.numbers['doc-one'],
        doctor.targetFor(2026, 12, prorate: _department.prorateTarget));
    expect(after.terms.numbers['doc-one'], lessThan(once),
        reason: 'more days away is a smaller number again');
    expect(after.terms.baseNumbers['doc-one'], 14);
  });

  test('the head\'s own number is the base a leave prorates', () async {
    final store = await _store();
    await store.setMonthNumber(
        schedule: store.monthFor(2026, 12)!, doctorId: 'doc-one', number: 10);
    final written = store.monthFor(2026, 12)!;
    expect(written.terms.numbers['doc-one'], 10);
    expect(written.terms.baseNumbers['doc-one'], 10,
        reason: 'a number the head set is a decision, and a decision is a base');

    final day = _aWorkedDay(written);
    await store.addRequest(_leave('req-a', day, _plus(day, 4)));
    await store.answerRequest('req-a', accepted: true, reason: 'covered');

    final after = store.monthFor(2026, 12)!;
    expect(after.terms.baseNumbers['doc-one'], 10);
    expect(after.terms.numbers['doc-one'], lessThan(10),
        reason: 'his number is prorated too, not replaced by the department\'s');
  });
}
