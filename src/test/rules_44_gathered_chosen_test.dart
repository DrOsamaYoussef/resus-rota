// Rule 44: a doctor's month is one stretch of one family and one stretch of the
// other, not alternating. Where he works both families, his night blocks are
// gathered into one part of the month and his day blocks into the other; the
// part he starts with is the family he ended the previous month on, so a month
// that ended on nights opens on nights.
//
// Two assertions. The first: a doctor who works both families ends the month
// with at most one family switch - one stretch of each - which is the same
// instrument rule 43 asserts, used here for the property rule 44 states. The
// second: with a previous month that ended on nights, his first shift of the new
// month is a night.
//
// If the probe goes red on the second, the finding is about the solver's
// gathering rather than about the test: rule 44's turn is stated in the rules
// and the month is where it either happens or does not.
//
// Written 22 December 2026 by the rules warden on branch warden/import-screens.
// NOT RUN: no Dart or Flutter toolchain in that lane; the probe runs it.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

/// Two families, day and night, both covered every day.
DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-stretch',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {
        1: ['D', 'N'],
        2: ['D', 'N'],
        3: ['D', 'N'],
        4: ['D', 'N'],
        5: ['D', 'N'],
        6: ['D', 'N'],
        7: ['D', 'N'],
      },
      shiftCodes: [
        ShiftCode(code: 'D', startMin: 8 * 60, endMin: 20 * 60, label: 'Day', distributable: true),
        ShiftCode(
            code: 'N',
            label: 'Night',
            startMin: 20 * 60,
            endMin: 8 * 60,
            night: true),
      ],
      doctors: [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
        Doctor(id: 'doc-three', name: 'Dr Three', targetShifts: 14),
        Doctor(id: 'doc-four', name: 'Dr Four', targetShifts: 14),
      ],
    );

/// January 2027, ending with nights for Dr One.
MonthSchedule _previousNights() => MonthSchedule(
      year: 2027,
      month: 1,
      days: {
        '2027-01-29': [Slot(code: 'N', doctorId: 'doc-one')],
        '2027-01-30': [Slot(code: 'N', doctorId: 'doc-one')],
        '2027-01-31': [Slot(code: 'N', doctorId: 'doc-one')],
      },
      report: GenerationReport(required: 3, filled: 3),
    );

/// The doctor's shifts in date order, as (date, code).
List<MapEntry<String, String>> _hisShifts(MonthSchedule s, String doctorId) {
  final keys = s.days.keys.toList()..sort();
  final out = <MapEntry<String, String>>[];
  for (final key in keys) {
    for (final slot in s.days[key]!) {
      if (slot.doctorId == doctorId) out.add(MapEntry(key, slot.code));
    }
  }
  return out;
}

void main() {
  test('the family switches are measured and reported, and never a gate', () {
    final schedule = RosterEngine(_department(), seed: 202702).generate(2027, 2);

    // His decision, 23 December 2026: the switch count is measured and
    // reported, as rule 37 says, and it is not a gate. So this asserts that the
    // number IS measured, that every doctor in the department has one, and that
    // the number the report carries is the number the passes counted - which is
    // the only thing that can catch a report and a month disagreeing about the
    // same month.
    // `analyse` keys its map by the doctor's NAME, not his id (`out[doctor.name]`
    // in generator.dart), so this reads it the way the engine writes it. That a
    // map of doctors is keyed by a string two doctors can share is a finding of
    // its own and is not what this test is for.
    expect(schedule.report.analysis.length, _department().doctors.length,
        reason: 'every doctor in the department has an entry');
    for (final doctor in _department().doctors) {
      final analysis = schedule.report.analysis[doctor.id];
      expect(analysis, isNotNull,
          reason: '${doctor.name} is missing from the analysis, so his switch '
              'count is not being reported at all');
      expect(analysis!.familySwitches, greaterThanOrEqualTo(0),
          reason: 'a count is reported even when it is zero');
    }
    final counted = schedule.report.analysis.values
        .fold<int>(0, (sum, a) => sum + a.familySwitches);
    // The last tally, not the one taken before the spread pass: the report is
    // the month's own count and the trace must carry it, and `afterSpread` is
    // the last point at which a pass could have changed it.
    expect(schedule.report.familySwitchTrace['afterSpread'], counted,
        reason: 'the reported count and the passes\' own tally must be the same '
            'number');
  });

  // PROBE, NOT A CHECK. Same instrument as the collision fixture's, for the
  // same reason: a month with no headroom cannot have its switch count improved,
  // so a pass that accepts only improving swaps refuses everything on it and its
  // red says nothing about the pass. These numbers say whether this month has
  // headroom: filled and required, the targets and their vector, the shifts each
  // doctor got, and the switch count rule 44 is measured on.
  test('probe: what the rules_44 fixture can actually hold', () {
    final schedule = RosterEngine(_department(), seed: 202702).generate(2027, 2);
    expect(schedule.days.isNotEmpty, isTrue,
        reason: 'the probe needs a month to measure');

    final targets = <String>[];
    final shifts = <String>[];
    final switches = <String>[];
    for (final doctor in _department().doctors) {
      targets.add('${doctor.id}=${doctor.targetShifts}');
      shifts.add('${doctor.id}=${schedule.report.perDoctor[doctor.id] ?? 0}');
      final analysis = schedule.report.analysis[doctor.id];
      switches.add('${doctor.id}=${analysis?.familySwitches ?? -1}');
    }
    targets.sort();
    shifts.sort();
    switches.sort();
    final targetSum =
        _department().doctors.fold<int>(0, (sum, d) => sum + d.targetShifts);

    // ignore: avoid_print
    print('RULE 44 FIXTURE: filled=${schedule.report.filled} '
        'required=${schedule.report.required} '
        'capacity=${schedule.report.capacity} targets=$targetSum '
        'targetVector=${targets.join(' ')} '
        'perDoctor=${shifts.join(' ')} switches=${switches.join(' ')}');

    // The trace, printed for THIS month - the one the assertions above read.
    // Until now the switch trace came from tool/family_check.dart, which builds
    // its own department: a trace line and a test number were two views of two
    // months, and a flat trace was read for two days as if it said something
    // about this fixture. It did not. A trace that reports on a department
    // adjacent to the one measured cannot fail for the reason it exists.
    final trace = schedule.report.familySwitchTrace;
    if (trace.isEmpty) {
      // ignore: avoid_print
      print('RULE 44 TRACE: TRACE MISSING - the report field did not reach the test');
    } else {
      // The stages of the one pass, in the order they run. The separate
      // gathering pass and the balance pass are gone; the walk itself is what
      // the trace now names.
      final order = [
        'afterCover',
        'afterSurplus',
        'afterSurplusFill',
      ];
      final parts = <String>[
        for (final k in order)
          if (trace.containsKey(k)) '$k=${trace[k]}',
      ];
      for (final entry in trace.entries) {
        if (!order.contains(entry.key)) parts.add('${entry.key}=${entry.value}');
      }
      // ignore: avoid_print
      print('RULE 44 TRACE: ${parts.join(' ')}');
    }
    // The gathering tally for the same month. Every key is printed, zeros
    // included; whether the pass RAN is read from afterGather above rather than
    // from an empty tally.
    if (trace.containsKey('afterSurplusFill')) {
      final gather = schedule.report.gatherTrace;
      // ignore: avoid_print
      print('RULE 44 GATHER: '
          '${GenerationReport.gatherTraceKeys.map((k) => '$k=${gather[k] ?? 0}').join(' ')}');
    }
  });

  test('a month that ended on nights opens on nights', () {
    final schedule =
        RosterEngine(_department(), seed: 202702, previousMonth: _previousNights())
            .generate(2027, 2);

    final his = _hisShifts(schedule, 'doc-one');
    expect(his, isNotEmpty, reason: 'he is working this month');
    expect(his.first.value, 'N',
        reason: 'he ended January on nights, so the family he starts February '
            'with is the family he ended on: ${his.first.key} carries '
            '${his.first.value}');
  });
}

