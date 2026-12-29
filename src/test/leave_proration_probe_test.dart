// What an approved leave does to a month's numbers, as a measurement.
//
// The corpus dump is written inside `generate()`, before any leave exists, so
// it can never show what an approval did. This probe is the other half: it
// builds a month, approves a leave on it through the store, and records the
// month's numbers before and after - beside a month no leave touched, so the
// two cases are two numbers and not one.
//
//     flutter test test/leave_proration_probe_test.dart \
//         --dart-define=ROTA_PROBE_OUT=/tmp/leave-probe.json
//
// Run it on the tree before a change and the tree after it and compare the two
// files: a change that is supposed to move a leave month and does not has not
// reached the place that matters.
//
// Written 29 December 2026.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/model/review.dart';
import 'package:resus_rota/src/store/store.dart';

const _department = DepartmentConfig(
  id: 'dept-leave-probe',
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

String _workedDay(MonthSchedule month) {
  for (final date in month.orderedDates) {
    if ((month.days[date] ?? const <Slot>[])
        .any((slot) => slot.doctorId == 'doc-one')) {
      return date;
    }
  }
  fail('the month has no day with doc-one on it');
}

void main() {
  test('an approved leave on a month, and a month without one', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveDepartment(_department);
    await store.setActiveDepartment(_department.id);

    // A month no leave touches.
    await store.saveMonth(_department.id,
        RosterEngine(_department, seed: 9301).generate(2026, 11));
    final quiet = store.monthFor(2026, 11)!;

    // A month with an approved leave on it.
    await store.saveMonth(_department.id,
        RosterEngine(_department, seed: 9302).generate(2026, 12));
    final before = store.monthFor(2026, 12)!;
    final day = _workedDay(before);
    final to = dateKey(
        DateTime.parse(day).add(const Duration(days: 4)));
    await store.addRequest(RosterRequest(
      id: 'probe-leave',
      kind: RequestKind.leave,
      byDoctorId: 'doc-one',
      month: '2026-12',
      createdAt: '2026-12-01T09:00:00',
      targetFrom: day,
      targetTo: to,
      state: RequestState.awaitingHead,
    ));
    await store.answerRequest('probe-leave', accepted: true, reason: 'covered');
    final after = store.monthFor(2026, 12)!;

    final out = {
      'department': _department.id,
      'no_leave': {'month': '2026-11', 'numbers': quiet.terms.numbers},
      'leave': {
        'month': '2026-12',
        'days': 5,
        'before': before.terms.numbers,
        'after': after.terms.numbers,
      },
      'leaveRecords': store.leaveRecords.length,
    };
    final path = const String.fromEnvironment('ROTA_PROBE_OUT',
        defaultValue: '/tmp/leave-probe.json');
    File(path).writeAsStringSync(
        const JsonEncoder.withIndent(' ').convert(out));
    stdout.writeln('probe written: $path');
    stdout.writeln(jsonEncode(out));

    // The probe records; it does not judge. A probe that asserted here would be
    // a second copy of the rule's test and would fail on the old tree, where
    // the point is to record the old answer.
  });
}
