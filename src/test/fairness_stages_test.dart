import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/fairness_stages.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/engine/ledger.dart';
import 'package:resus_rota/src/model/model.dart';

/// Plan item 4: fairness as four ordered stages, replacing the weighted
/// objective.
///
/// Nothing in this file has been run: there is no Dart or Flutter toolchain in
/// the environment it was written in. CI runs `flutter test` and is the proof.
/// Every number below is written out by hand, so a failure names the stage that
/// moved rather than "the month changed".
DepartmentConfig _twoDoctors() => DepartmentConfig(
      id: 'dept-stages',
      name: 'Stages',
      hospital: 'Test',
      weekendDays: const [6, 7],
      coverage: const {
        1: ['A'],
        2: ['A'],
        3: ['A'],
        4: ['A'],
        5: ['A'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
      ],
      doctors: const [
        Doctor(id: 'd1', name: 'Dr One', targetShifts: 10),
        Doctor(id: 'd2', name: 'Dr Two', targetShifts: 10),
      ],
    );

void main() {
  group('the stages are applied in order, each fixing the one before it', () {
    // Rule 45: the cover, then the doctors' numbers, then leave, allowed codes,
    // rest, the run and night limits - then fairness, then gathering, then
    // preferences.

    test('a cover post nobody holds beats a better set of numbers', () {
      const filled = MonthStageValues(coverUnfilled: 0, numberGap: 3);
      const open = MonthStageValues(coverUnfilled: 1, numberGap: 0);
      final chosen = selectByStages<MonthStageValues>(
          const [open, filled], (v) => v);
      expect(chosen.chosen, filled);
      expect(chosen.decidedBy, FairnessStage.hardSet);
      expect(chosen.undecided, isFalse);
    });

    test('the doctors\' numbers beat fairness, because rule 45 says so', () {
      const onNumbers = MonthStageValues(
          coverUnfilled: 0, numberGap: 0, largestDeviation: 30);
      const fairButShort =
          MonthStageValues(coverUnfilled: 0, numberGap: 2, largestDeviation: 0);
      final chosen = selectByStages<MonthStageValues>(
          const [fairButShort, onNumbers], (v) => v);
      expect(chosen.chosen, onNumbers);
      expect(chosen.decidedBy, FairnessStage.numbers);
    });

    test('the largest deviation beats the sum: min-max, not an average', () {
      // The month with the worse total wins, because its worst doctor is
      // closer to the mean. A sum would have taken the other one.
      const lopsided =
          MonthStageValues(coverUnfilled: 0, largestDeviation: 30, totalDeviation: 10);
      const even =
          MonthStageValues(coverUnfilled: 0, largestDeviation: 12, totalDeviation: 90);
      final chosen = selectByStages<MonthStageValues>(
          const [lopsided, even], (v) => v);
      expect(chosen.chosen, even);
      expect(chosen.decidedBy, FairnessStage.largestDeviation);
    });

    test('the sum decides inside the min-max optimum', () {
      const wide =
          MonthStageValues(coverUnfilled: 0, largestDeviation: 12, totalDeviation: 90);
      const tight =
          MonthStageValues(coverUnfilled: 0, largestDeviation: 12, totalDeviation: 40);
      final chosen = selectByStages<MonthStageValues>(
          const [wide, tight], (v) => v);
      expect(chosen.chosen, tight);
      expect(chosen.decidedBy, FairnessStage.totalDeviation);
    });

    test('gathering decides only where fairness is equal (rule 12)', () {
      const scattered = MonthStageValues(
          coverUnfilled: 0,
          largestDeviation: 12,
          totalDeviation: 40,
          familySwitches: 8);
      const gathered = MonthStageValues(
          coverUnfilled: 0,
          largestDeviation: 12,
          totalDeviation: 40,
          familySwitches: 2);
      final chosen = selectByStages<MonthStageValues>(
          const [scattered, gathered], (v) => v);
      expect(chosen.chosen, gathered);
      expect(chosen.decidedBy, FairnessStage.gathering);
    });

    test('preferences decide last, and only on a tie', () {
      const missed = MonthStageValues(
          coverUnfilled: 0,
          largestDeviation: 12,
          totalDeviation: 40,
          familySwitches: 2,
          preferenceMisses: 9);
      const honoured = MonthStageValues(
          coverUnfilled: 0,
          largestDeviation: 12,
          totalDeviation: 40,
          familySwitches: 2,
          preferenceMisses: 1);
      final chosen = selectByStages<MonthStageValues>(
          const [missed, honoured], (v) => v);
      expect(chosen.chosen, honoured);
      expect(chosen.decidedBy, FairnessStage.preferences);
    });

    test('a month that is equal on every stage keeps the first, and says so',
        () {
      const a = MonthStageValues(coverUnfilled: 0, largestDeviation: 12);
      const b = MonthStageValues(coverUnfilled: 0, largestDeviation: 12);
      final chosen = selectByStages<MonthStageValues>(const [a, b], (v) => v);
      expect(chosen.chosenIndex, 0);
      expect(chosen.undecided, isTrue);
      expect(chosen.steps.length, FairnessStage.values.length);
    });
  });

  group('the two fixtures: before and after', () {
    test('FIXTURE 1 - the old order filled an extra post at fairness\'s '
        'expense; the stages refuse it', () {
      // One department, two months the search found. Both meet the cover and
      // both put every doctor on his number, so stage 0 cannot tell them apart
      // - and because every doctor is on his number, the totals are equal too.
      // What is not equal is the KIND of shift (rule 17: fairness between
      // months is in the kinds of shift, not in the count): the first month
      // places one more post out of the surplus and pays for it with a doctor
      // five shifts out of line on nights and weekends (30 / 6 doctors = 5);
      // the second leaves that surplus post open and keeps the largest gap at
      // two (12 / 6 = 2).
      //
      // What the old comparison did: `filled` was its first field, so 131 posts
      // beat 130 and the unfair month won - "a post can be filled by making the
      // distribution less fair". What the stages do: stage 0 ties, stage 1
      // takes the month with the smaller largest deviation, and the surplus
      // post is not placed. Rule 33 item 4 puts the condition on the extras
      // themselves: they are placed while the distribution stays fair.
      const fillsUnfairly = MonthStageValues(
        coverUnfilled: 0,
        numberGap: 0,
        otherBreaches: 0,
        largestDeviation: 30, // 5 shifts across 6 doctors
        totalDeviation: 90,
        familySwitches: 4,
      );
      const leavesTheExtraOpen = MonthStageValues(
        coverUnfilled: 0,
        numberGap: 0,
        otherBreaches: 0,
        largestDeviation: 12, // 2 shifts across 6 doctors
        totalDeviation: 40,
        familySwitches: 4,
      );
      final chosen = selectByStages<MonthStageValues>(
          const [fillsUnfairly, leavesTheExtraOpen], (v) => v);
      expect(chosen.chosen, leavesTheExtraOpen);
      expect(chosen.chosen.coverUnfilled, 0,
          reason: 'the post it leaves open is a surplus post, not cover');
      expect(chosen.decidedBy, FairnessStage.largestDeviation);
    });

    test('FIXTURE 2 - where fairness is equal the post is still filled', () {
      // Same two months, now with nothing between them on fairness, gathering
      // or preferences. The only difference is a cover post: one month fills
      // it, the other leaves it open. Stage 0 fills it, so the stages cannot
      // be read as "refuse posts to look fair".
      const fillsTheCover = MonthStageValues(
        coverUnfilled: 0,
        numberGap: 0,
        largestDeviation: 12,
        totalDeviation: 40,
        familySwitches: 4,
        preferenceMisses: 0,
      );
      const leavesTheCoverOpen = MonthStageValues(
        coverUnfilled: 1,
        numberGap: 0,
        largestDeviation: 12,
        totalDeviation: 40,
        familySwitches: 4,
        preferenceMisses: 0,
      );
      final chosen = selectByStages<MonthStageValues>(
          const [leavesTheCoverOpen, fillsTheCover], (v) => v);
      expect(chosen.chosen, fillsTheCover);
      expect(chosen.chosen.coverUnfilled, 0);
      expect(chosen.decidedBy, FairnessStage.hardSet);
    });
  });

  group('the deviation is measured exactly', () {
    test('the month alone, when there is no ledger', () {
      final config = DepartmentConfig(
        id: 'd',
        name: 'd',
        hospital: 'Test',
        coverage: const {1: ['A']},
        shiftCodes: const [
          ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ],
        doctors: const [
          Doctor(id: 'd1', name: 'One', targetShifts: 1),
          Doctor(id: 'd2', name: 'Two', targetShifts: 1),
          Doctor(id: 'd3', name: 'Three', targetShifts: 1),
        ],
      );
      final month = <String, Map<String, int>>{
        'd1': {FairnessMeasure.total: 5},
        'd2': {FairnessMeasure.total: 4},
        'd3': {FairnessMeasure.total: 3},
      };
      final deviation = deviationOf(config: config, month: month);
      // Counts 5, 4, 3 over three doctors: mean 4. Scaled by 3 the gaps are
      // +3, 0, -3, so the largest is 3 and the sum is 6.
      expect(deviation.ledgered, isFalse);
      expect(deviation.basis, FairnessBasis.monthOnly);
      expect(deviation.scale, 3);
      expect(deviation.largestScaled, 3);
      expect(deviation.totalScaled, 6);
      expect(deviation.largestShifts, 1.0);
    });

    test('the ledger is added to the month before the mean is taken', () {
      final config = DepartmentConfig(
        id: 'd',
        name: 'd',
        hospital: 'Test',
        coverage: const {1: ['A']},
        shiftCodes: const [
          ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ],
        doctors: const [
          Doctor(id: 'd1', name: 'One', targetShifts: 1),
          Doctor(id: 'd2', name: 'Two', targetShifts: 1),
          Doctor(id: 'd3', name: 'Three', targetShifts: 1),
        ],
      );
      final month = <String, Map<String, int>>{
        'd1': {FairnessMeasure.total: 5},
        'd2': {FairnessMeasure.total: 4},
        'd3': {FairnessMeasure.total: 3},
      };
      final ledger = YearLedger(year: 2027, doctors: const {
        'd1': DoctorLedger(doctorId: 'd1', total: 10),
      });
      final deviation =
          deviationOf(config: config, month: month, ledger: ledger);
      // The ledger adds ten to d1: 15, 4, 3 over three doctors, sum 22. Scaled
      // by 3 the gaps are 23, -10, -13, so the largest is 23 and the sum is 46.
      expect(deviation.ledgered, isTrue);
      // A ledger with counts and no denominators is its own state, not "a
      // ledger" and not "no ledger".
      expect(deviation.basis, FairnessBasis.ledgerCountsOnly);
      expect(deviation.largestScaled, 23);
      expect(deviation.totalScaled, 46);
      expect(deviation.byDoctorScaled['d1'], 23);
      expect(deviation.byDoctorScaled['d2'], 10);
      expect(deviation.byDoctorScaled['d3'], 13);
    });

    test('a ledger that exists and carries nobody is not history', () {
      // The one test for "no history yet" is the ledger's own emptiness, not a
      // null: a store that hands over an empty year must not make a month look
      // like it was measured against a year of work.
      final config = DepartmentConfig(
        id: 'd',
        name: 'd',
        hospital: 'Test',
        coverage: const {1: ['A']},
        shiftCodes: const [
          ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ],
        doctors: const [
          Doctor(id: 'd1', name: 'One', targetShifts: 1),
          Doctor(id: 'd2', name: 'Two', targetShifts: 1),
        ],
      );
      final month = <String, Map<String, int>>{
        'd1': {FairnessMeasure.total: 3},
        'd2': {FairnessMeasure.total: 1},
      };
      final empty = YearLedger(year: 2027);
      final deviation =
          deviationOf(config: config, month: month, ledger: empty);
      expect(deviation.ledgered, isFalse);
      expect(deviation.basis, FairnessBasis.monthOnly);
      // Two doctors at 3 and 1: mean 2, scaled by 2 the gaps are +2 and -2.
      expect(deviation.largestScaled, 2);
    });

    test('a code with no hours is in no family (rule 43)', () {
      final config = DepartmentConfig(
        id: 'd',
        name: 'd',
        hospital: 'Test',
        coverage: const {1: ['A']},
        shiftCodes: const [
          ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
          ShiftCode(code: 'S', startMin: 0, endMin: 0, noHours: true),
        ],
        doctors: const [Doctor(id: 'd1', name: 'One', targetShifts: 1)],
      );
      expect(familyOf(config, 'A'), 'morning');
      expect(familyOf(config, 'S'), isNull);
    });
  });

  group('the engine records which stage decided the month', () {
    test('without a ledger the month says it was measured on its own', () {
      final schedule = RosterEngine(_twoDoctors(), seed: 202702).generate(2027, 2);
      final fairness = schedule.report.fairness;
      expect(fairness, isNotNull);
      expect(fairness!.ledgered, isFalse);
      expect(fairness.basis, 'monthOnly');
      expect(fairness.steps, isNotEmpty);
      expect(fairness.candidates, greaterThanOrEqualTo(1));
      expect(fairness.coverUnfilled, 0);
      expect(fairness.numberGap, 0);
      expect(schedule.filled, schedule.required);
      // Rule 36: no doctor more than one ahead of another.
      expect(fairness.largestDeviation, lessThanOrEqualTo(1.0));
    });

    test('with a ledger the month says so, and carries each doctor\'s gap', () {
      final ledger = YearLedger(year: 2027, doctors: const {
        'd1': DoctorLedger(doctorId: 'd1', total: 40),
        'd2': DoctorLedger(doctorId: 'd2', total: 0),
      });
      final schedule =
          RosterEngine(_twoDoctors(), seed: 202702, ledger: ledger)
              .generate(2027, 2);
      final fairness = schedule.report.fairness;
      expect(fairness, isNotNull);
      expect(fairness!.ledgered, isTrue);
      expect(fairness.basis, 'ledgerCountsOnly',
          reason: 'counts only until the ledger carries denominators');
      expect(fairness.deviationByDoctorScaled.keys,
          containsAll(<String>['d1', 'd2']));
      expect(schedule.filled, schedule.required);
    });

    test('a report with no fairness block says so, and does not say nothing',
        () {
      // The month record is what a month is judged against later. A month built
      // by the server or the device solver has no stage record, and silence
      // there must never be readable as "a ledger was used".
      const report = GenerationReport(required: 4, filled: 4);
      expect(report.toJson()['fairnessRecorded'], isFalse);
      expect(report.toJson().containsKey('fairness'), isFalse);
      expect(GenerationReport.fromJson(report.toJson()).fairness, isNull);
    });

    test('a month built here says the record is there', () {
      final schedule = RosterEngine(_twoDoctors(), seed: 202702).generate(2027, 2);
      final json = schedule.toJson()['report'] as Map<String, dynamic>;
      expect(json['fairnessRecorded'], isTrue);
      expect(json.containsKey('fairness'), isTrue);
      final block = (json['fairness'] as Map).cast<String, dynamic>();
      expect(block['ledgered'], isFalse,
          reason: 'the flag is written when it is false, not left out');
      expect(block['basis'], 'monthOnly',
          reason: 'and the three-state basis is written beside it');
    });

    test('the stage record survives being written and read back', () {
      final schedule = RosterEngine(_twoDoctors(), seed: 202702).generate(2027, 2);
      final again = MonthSchedule.fromJson(schedule.toJson());
      final fairness = again.report.fairness;
      expect(fairness, isNotNull);
      expect(fairness!.decidedBy, schedule.report.fairness!.decidedBy);
      expect(fairness.largestDeviationScaled,
          schedule.report.fairness!.largestDeviationScaled);
      expect(fairness.steps.length, schedule.report.fairness!.steps.length);
    });
  });
}
