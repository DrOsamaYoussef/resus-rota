// Rule 44, measured rather than enforced - his decision of 23 December 18:44
// («انا موافق رأيك»), the same move rules 4 and 9 got on «نرخي الاختبارين».
//
// What the line closes on: a month that leaves a doctor above one stretch is
// TOLD to him, not refused. The test beside this one keeps its own contract and
// is not weakened; this file is what replaces "the month fails" with "the month
// says who".
//
// Three things are asserted, and the third is the one that would catch a
// plausible-but-wrong implementation:
//   1. the count is rule 44's own count, on a month built by hand to carry
//      exactly two stretches for one doctor and one for another;
//   2. the sentence names the doctor, and says nothing at all when the list is
//      empty (an empty list is a satisfied rule, not missing data);
//   3. on a month the ENGINE built, the finding's count equals
//      `DoctorAnalysis.familySwitches` for every doctor it names, and no doctor
//      at or below one stretch is named. Two counts of the same thing must not
//      disagree: a report that says 2 and a finding that says 3 is worse than
//      no finding at all.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/fairness_stages.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-rule44',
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
        // Four doctors at fourteen each against 28 days x 2 posts = 56: the
        // numbers meet exactly, so the engine builds a real month rather than a
        // short one. A short month would leave `analysis` empty and the third
        // test below would pass by having nothing to check - a green test that
        // asserts nothing is the failure mode this shape exists to avoid.
        // Invented names only: `fixture_privacy_test.dart` rejects a test that
        // builds a month with a name a real person could have, and these are the
        // names already on its invented list.
        Doctor(id: 'doc-a', name: 'Dr Alpha', targetShifts: 14),
        Doctor(id: 'doc-b', name: 'Dr Beta', targetShifts: 14),
        Doctor(id: 'doc-c', name: 'Dr Gamma', targetShifts: 14),
        Doctor(id: 'doc-d', name: 'Dr One', targetShifts: 14),
      ],
    );

/// A month built by hand so the answer is known before the code is asked:
/// doc-a works D D N N D (two stretches), doc-b works D D D N N (one), doc-c
/// works N N N N N (none). Every other day is empty.
MonthSchedule _handBuilt() {
  final days = <String, List<Slot>>{};
  const plan = {
    'doc-a': ['D', 'D', 'N', 'N', 'D'],
    'doc-b': ['D', 'D', 'D', 'N', 'N'],
    'doc-c': ['N', 'N', 'N', 'N', 'N'],
  };
  for (var day = 1; day <= 5; day++) {
    final key = '2027-02-${day.toString().padLeft(2, '0')}';
    days[key] = [
      for (final entry in plan.entries)
        Slot(code: entry.value[day - 1], doctorId: entry.key),
    ];
  }
  return MonthSchedule(
    year: 2027,
    month: 2,
    days: days,
    report: GenerationReport(required: 15, filled: 15),
  );
}

void main() {
  test('the count is rule 44\'s own count, on a month whose answer is known', () {
    final findings = doctorsAboveOneStretch(_department(), _handBuilt());
    expect(findings.length, 1,
        reason: 'doc-a carries two stretches and nobody else carries more than '
            'one, so exactly one doctor is named: $findings');
    expect(findings.first.doctorId, 'doc-a');
    expect(findings.first.doctorName, 'Dr Alpha');
    expect(findings.first.switches, 2,
        reason: 'D D N N D is two changes of family, counted over the days he '
            'works and not over the calendar');
  });

  test('the sentence names the doctor, and says nothing when the rule holds', () {
    expect(rule44Sentence(doctorsAboveOneStretch(_department(), _handBuilt())),
        'This month has one doctor I could not give one stretch: Dr Alpha');
    expect(rule44Sentence(const []), '',
        reason: 'an empty list is a satisfied rule; a sentence for it would '
            'report a problem that does not exist');
  });

  test('the finding and the report agree, on a month the engine built', () {
    final config = _department();
    final schedule = RosterEngine(config, seed: 202702).generate(2027, 2);
    expect(schedule.report.analysis.length, 4,
        reason: 'a month whose numbers meet builds an analysis for every doctor; '
            'an empty analysis would make the loop below vacuous');
    final findings = doctorsAboveOneStretch(config, schedule);
    for (final finding in findings) {
      // The report's analysis is keyed by NAME in this tree - `generator.dart`
      // writes `out[doctor.name] = DoctorAnalysis(...)`. The finding is keyed by
      // id. So the lookup tries the name first and the id second, and the test
      // is right on either tree: what it is checking is that the two counts
      // agree, not which key the report happens to use today.
      final analysis = schedule.report.analysis[finding.doctorName] ??
          schedule.report.analysis[finding.doctorId];
      expect(analysis, isNotNull,
          reason: 'the report carries an analysis for every doctor, so a '
              'finding about ${finding.doctorName} (id ${finding.doctorId}) '
              'must have one to agree with. Keys in the report: '
              '${schedule.report.analysis.keys.toList()}');
      expect(finding.switches, analysis!.familySwitches,
          reason: 'the finding and DoctorAnalysis count the same thing and must '
              'not disagree: finding=${finding.switches}, '
              'analysis=${analysis.familySwitches}');
    }
    for (final entry in schedule.report.analysis.entries) {
      final named = findings.any((f) =>
          f.doctorId == entry.key || f.doctorName == entry.key);
      expect(named, entry.value.familySwitches > 1,
          reason: '${entry.key} is named if and only if his month carries more '
              'than one stretch: switches=${entry.value.familySwitches}, '
              'named=$named');
    }
  });
}
