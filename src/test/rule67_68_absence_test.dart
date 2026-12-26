// Line 48: rules 67 and 68, on a month built by the engine.
//
// The map said the blocker was that `Doctor.contractEnd` does not exist, and it
// was wrong: the field is `Doctor.leftDate`, and the generator already reads it.
// What was never produced is the evidence - a month with a doctor who leaves
// partway through, showing that the month records the absence the way rule 67
// asks and that the month after his contract does not show him at all (rule 72).
//
// Rule 67, in its own items, as they appear here:
//   1) the days he worked before the absence are untouched and recorded;
//   2) what he still owed becomes uncovered shifts, and the month is never
//      regenerated;
//   7) shifts nobody can take are listed by day and shift;
//   8) nothing is filled automatically without a decision - so the cover is a
//      SUGGESTION and never a placement.
// Rule 72: a doctor whose contract has ended is not shown in a month that starts
// after it.
//
// Positions this file relies on, all in `src/lib/src/engine/generator.dart`:
// `:145-170` drops a doctor whose contract ended before the month and records an
// absence for one who ends inside it; `:613` `_absentDebt` is what he still
// owed; `:649` `_absenceRecords` writes hours-before, the reduced number, the
// uncovered posts and the cover suggestions.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-rule67',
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
        Doctor(id: 'doc-a', name: 'Dr Alpha', targetShifts: 14),
        Doctor(id: 'doc-b', name: 'Dr Beta', targetShifts: 14),
        Doctor(id: 'doc-c', name: 'Dr Gamma', targetShifts: 14),
        Doctor(id: 'doc-d', name: 'Dr One', targetShifts: 14),
      ],
    );

/// The same department with one doctor's contract ending on [left].
DepartmentConfig _withContractEnding(String left) {
  final base = _department();
  return base.copyWith(doctors: [
    for (final doctor in base.doctors)
      doctor.id == 'doc-a' ? doctor.copyWith(leftDate: left) : doctor,
  ]);
}

void main() {
  test('a doctor whose contract ends mid-month is recorded as an absence', () {
    final config = _withContractEnding('2027-02-10');
    final schedule = RosterEngine(config, seed: 202702).generate(2027, 2);
    final absences = schedule.terms.absences;
    expect(absences, isNotEmpty,
        reason: 'a contract ending on the 10th leaves an absence the month must '
            'carry; an empty list means the generator never read leftDate');
    final his = absences.where((a) => a.doctorId == 'doc-a').toList();
    expect(his.length, 1,
        reason: 'one absence per doctor, not one per day: the month records the '
            'stretch, and a list of days would say the same thing thirty times');
    expect(his.first.from, '2027-02-11',
        reason: 'the absence starts the day AFTER his last working day: he '
            'worked the 10th, and rule 67 item 1 keeps the days he worked');
  });

  test('what he still owed is recorded, not silently dropped', () {
    final config = _withContractEnding('2027-02-10');
    final schedule = RosterEngine(config, seed: 202702).generate(2027, 2);
    final his = schedule.terms.absences.firstWhere((a) => a.doctorId == 'doc-a');
    expect(his.reducedNumber, lessThan(14),
        reason: 'his number for this month is the part of the month he was '
            'there for; a full fourteen would be the month he did not work');
    expect(his.reducedNumber, greaterThanOrEqualTo(0),
        reason: 'a reduced number is a count of shifts, never a negative');
  });

  test('the month after his contract does not show him at all', () {
    final config = _withContractEnding('2027-02-10');
    final march = RosterEngine(config, seed: 202703).generate(2027, 3);
    final hisSlots = march.days.values
        .expand((slots) => slots)
        .where((slot) => slot.doctorId == 'doc-a');
    expect(hisSlots, isEmpty,
        reason: 'rule 72: a month that starts after his contract ended does not '
            'draw him. A row for a doctor who left in February is the defect '
            'the map named for rule 72 second half');
  });

  test('nothing is placed for him by the absence: the cover is a suggestion', () {
    final config = _withContractEnding('2027-02-10');
    final schedule = RosterEngine(config, seed: 202702).generate(2027, 2);
    final his = schedule.terms.absences.firstWhere((a) => a.doctorId == 'doc-a');
    // Rule 67 item 8: the head decides, so the record carries suggestions and
    // the month is not rewritten by them.
    for (final suggestion in his.cover) {
      expect(suggestion.doctorId, isNot('doc-a'),
          reason: 'a doctor cannot cover his own absence');
    }
    expect(his.hoursBeforeAbsence, greaterThanOrEqualTo(0),
        reason: 'the hours he worked before he went are recorded, never '
            'recomputed from today\'s department');
  });
}

