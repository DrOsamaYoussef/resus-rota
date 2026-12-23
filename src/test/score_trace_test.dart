import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

/// PROBE, NOT A CHECK.
///
/// This file prints the components of every candidate score on the month's
/// opening days and wherever a family switch is being decided, plus the pool
/// each post was offered from. It asserts nothing about any of those values -
/// its only assertion is that the month generates - because it exists to answer
/// one question: where the alternation is decided. A probe that also judged the
/// values would be a check pretending to be a diagnosis.
///
/// Read it like this: a doctor missing from a `CAND` line's `pool` was never
/// offered the post, and no weight can fix that. A `SCORE` line with
/// `fired=0` means the family term did not vote at all; `fired=1` with a
/// `family=` smaller than `jitter=` means it voted and lost.
///
/// If the trace is empty the field did not reach the report, and that is a
/// finding in its own right - the same defect as a note that is never written.
///
/// Nothing in this file has been run: there is no Dart or Flutter toolchain in
/// the environment it was written in.
DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-trace',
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
        ShiftCode(
            code: 'D',
            startMin: 8 * 60,
            endMin: 20 * 60,
            label: 'Day',
            distributable: true),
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

/// January 2027, ending with nights for Dr One - the same month
/// `rules_44_one_stretch_test` uses, so the trace describes the fixture whose
/// numbers we are arguing about.
MonthSchedule _previousNights() => MonthSchedule(
      year: 2027,
      month: 1,
      days: {
        '2027-01-29': [Slot(code: 'N', doctorId: 'doc-one')],
        '2027-01-30': [Slot(code: 'N', doctorId: 'doc-one')],
        '2027-01-31': [Slot(code: 'N', doctorId: 'doc-one')],
      },
      report: const GenerationReport(required: 3, filled: 3),
    );

void main() {
  test('the score trace prints, and asserts nothing about what it prints', () {
    final schedule = RosterEngine(_department(),
            seed: 202702, previousMonth: _previousNights(), traceScores: true)
        .generate(2027, 2);
    final trace = schedule.report.scoreTrace;
    if (trace.isEmpty) {
      print('SCORE TRACE: MISSING');
    } else {
      print('SCORE TRACE: ${trace.length} lines');
      for (final line in trace) {
        print(line);
      }
    }
    // The only assertion: the month is still a month. A tree carrying this
    // patch must produce the same one it produced before it.
    expect(schedule.days, isNotEmpty);
    expect(schedule.report.filled, greaterThan(0));
  });
}
