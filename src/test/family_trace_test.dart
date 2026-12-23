// PROBE, NOT A CHECK. This file asserts nothing about the switch counts: it
// builds the month the fairness tests build, prints the engine's family switch
// trace after each pass, and stops. A green here means only that it ran. The
// output is the finding, and a missing trace prints "TRACE MISSING" rather than
// failing, because an absent instrument and a working instrument that found
// nothing are different findings and only a reader can tell them apart.
//
// The four numbers are recorded by _Attempt.run() after each pass:
// afterFill, afterRepair, afterChain, afterBalance. A rise between two of them
// names the pass that made the switches.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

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

void main() {
  test('switch trace (probe: asserts nothing, prints the four counts)', () {
    final schedule = RosterEngine(_department(),
            seed: 202702, previousMonth: _previousNights())
        .generate(2027, 2);

    // The month generated at all; nothing here is about the counts.
    expect(schedule.days.isNotEmpty, isTrue,
        reason: 'the probe needs a month to read a trace from');

    final trace = schedule.report.familySwitchTrace;
    if (trace.isEmpty) {
      // ignore: avoid_print
      print('FAMILY TRACE: TRACE MISSING - the report field did not reach the '
          'test, which is the finding this probe exists to make visible');
    } else {
      final order = ['afterFill', 'afterRepair', 'afterChain', 'afterBalance'];
      final parts = <String>[];
      for (final key in order) {
        if (trace.containsKey(key)) parts.add('$key=${trace[key]}');
      }
      for (final entry in trace.entries) {
        if (!order.contains(entry.key)) parts.add('${entry.key}=${entry.value}');
      }
      // ignore: avoid_print
      print('FAMILY TRACE: ${parts.join(' ')}');
    }

    // Rule 44 diagnosis: the gathering pass's refusal counts, printed with the
    // switch counts because a pass that accepted nothing is only half a finding
    // without the reason. Seeded keys, so an all-zero line is still a line.
    // The tally carries only what happened, so the full line comes from the key
    // list. Whether the pass ran is read from the switch trace, not from the
    // tally: twelve zeros means it ran and refused nothing, nothing at all means
    // it did not run.
    final gather = schedule.report.gatherTrace;
    if (!trace.containsKey('afterGather')) {
      // ignore: avoid_print
      print('GATHER TRACE: TRACE MISSING - the pass did not run, or the report '
          'field did not reach the test; either way no tally can be read');
    } else {
      // ignore: avoid_print
      print('GATHER TRACE: '
          '${GenerationReport.gatherTraceKeys.map((k) => '$k=${gather[k] ?? 0}').join(' ')}');
    }

    final switches = <String>[];
    for (final entry in schedule.report.analysis.entries) {
      switches.add('${entry.key}=${entry.value.familySwitches}');
    }
    switches.sort();
    // ignore: avoid_print
    print('FAMILY SWITCHES PER DOCTOR: ${switches.join(' ')}');
  });
}
