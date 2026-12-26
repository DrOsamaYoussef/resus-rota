// Rule 15: the month's five inputs - the month itself, the doctors available,
// the number each doctor must achieve, their leave and special requests, and
// the last days of the month before.
//
// The assertion that fails if an input stops being read: move one input, hold
// the other four still, and the month changes in the way that input is supposed
// to change it.
//
// Leave needed splitting in two, and the split is worth knowing. The local
// engine reads `unavailableDates` only; a doctor's leave ranges are turned into
// unavailable dates by deviceSolveRequest (lib/src/engine/device_engine.dart)
// before anything is solved, which is the path the app uses. So this file
// asserts both halves - the expansion puts exactly the month's leave days in
// the request, and a date marked unavailable is a date the engine will not use
// - because asserting only the second would pass while leave never reached the
// request at all.
//
// The fifth input, the last days of the month before, is rule 16's subject and
// is asserted there rather than claimed twice.
//
// Written 22 December 2026 by the rules warden on branch warden/import-screens.
// NOT RUN: no Dart or Flutter toolchain in that lane; the probe runs it.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/device_engine.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department({List<Doctor>? doctors}) => DepartmentConfig(
      id: 'dept-five',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: const {
        1: ['A'],
        2: ['A'],
        3: ['A'],
        4: ['A'],
        5: ['A'],
        6: ['A'],
        7: ['A'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, label: 'Day'),
      ],
      doctors: doctors ??
          const [
            Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
            Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
          ],
    );

/// The days a doctor is on the rota, as yyyy-MM-dd.
Set<String> _daysOf(MonthSchedule s, String doctorId) => {
      for (final entry in s.days.entries)
        if (entry.value.any((slot) => slot.doctorId == doctorId)) entry.key,
    };

void main() {
  test('the month itself: January has 31 days and February 28', () {
    final january = RosterEngine(_department(), seed: 1).generate(2027, 1);
    final february = RosterEngine(_department(), seed: 1).generate(2027, 2);
    expect(january.days.length, 31);
    expect(february.days.length, 28);
  });

  test('the doctors available: a doctor who is not there is not placed', () {
    final alone = RosterEngine(
            _department(doctors: const [
              Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
            ]),
            seed: 1)
        .generate(2027, 2);
    final both = RosterEngine(_department(), seed: 1).generate(2027, 2);

    expect(_daysOf(alone, 'doc-two'), isEmpty,
        reason: 'a doctor who is not in the department cannot appear in it');
    expect(_daysOf(both, 'doc-two'), isNotEmpty,
        reason: 'and the same month with him in it does place him');
  });

  test('the number each doctor must achieve: it reaches the report', () {
    final schedule = RosterEngine(
            _department(doctors: const [
              Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 9),
              Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 19),
            ]),
            seed: 1)
        .generate(2027, 2);
    expect(schedule.report.targets['doc-one'], 9);
    expect(schedule.report.targets['doc-two'], 19);
    expect(schedule.report.capacity, 28,
        reason: 'capacity is the sum of the two numbers he set');
  });

  test('leave: his leave ranges become unavailable dates in the request', () {
    final config = _department(doctors: const [
      Doctor(
        id: 'doc-one',
        name: 'Dr One',
        targetShifts: 14,
        leave: [LeaveRange(from: '2027-02-08', to: '2027-02-14')],
      ),
      Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
    ]);

    final request = deviceSolveRequest(config, 2027, 2);
    // The request nests the department under 'config' (device_engine.dart
    // returns {'config': payload, 'year':..., 'month':..., 'seed':...}), so the
    // doctors are one level down. Reading request['doctors'] found null and the
    // cast threw before the assertion it was there to make could run.
    final rows = ((request['config'] as Map)['doctors'] as List).cast<Map>();
    final his = rows.firstWhere((r) => r['id'] == 'doc-one');
    final unavailable = (his['unavailableDates'] as List).cast<String>();

    for (var d = 8; d <= 14; d++) {
      final day = '2027-02-${d.toString().padLeft(2, '0')}';
      expect(unavailable, contains(day),
          reason: 'leave is one of the five inputs, so it has to reach the '
              'request as dates the solver can act on');
    }
    expect(unavailable.where((d) => !d.startsWith('2027-02')), isEmpty,
        reason: "a leave range outside the month is not sent as this month's "
            'unavailable date');
  });

  test('a date marked unavailable is a date the engine will not use', () {
    // The other half: the expansion is worthless if the engine ignores it.
    final schedule = RosterEngine(
            _department(doctors: const [
              Doctor(
                id: 'doc-one',
                name: 'Dr One',
                targetShifts: 14,
                unavailableDates: [
                  '2027-02-08',
                  '2027-02-09',
                  '2027-02-10',
                  '2027-02-11',
                  '2027-02-12',
                  '2027-02-13',
                  '2027-02-14',
                ],
              ),
              Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
            ]),
            seed: 1)
        .generate(2027, 2);

    final his = _daysOf(schedule, 'doc-one');
    for (var d = 8; d <= 14; d++) {
      final day = '2027-02-${d.toString().padLeft(2, '0')}';
      expect(his.contains(day), isFalse,
          reason: 'he is away on $day, so the rota cannot have him there');
    }
    expect(his, isNotEmpty,
        reason: 'and he is still placed on the days he is not away');
  });

  test('a special request: a pinned shift is where he asked for it', () {
    final schedule = RosterEngine(
            _department(doctors: const [
              Doctor(
                id: 'doc-one',
                name: 'Dr One',
                targetShifts: 14,
                pins: [Pin(date: '2027-02-06', code: 'A')],
              ),
              Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
            ]),
            seed: 1)
        .generate(2027, 2);

    final sixth = schedule.days['2027-02-06'] ?? const <Slot>[];
    expect(sixth.any((slot) => slot.doctorId == 'doc-one'), isTrue,
        reason: 'the pin is a hard constraint: he asked for that day and that '
            'code, and the month honours it');
  });
}
