import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/model/month_inputs.dart';
import 'package:resus_rota/src/validation/validator.dart';

/// Package 5: a day's own posts (rule 21) and a month's inputs as a file
/// (rule 59), against the two proofs the tree owner was given.
///
/// Written against the model, the engine and the validator with no widget in
/// the way: both rules are rules about data, so a widget test would only prove
/// that a screen calls the data.

DepartmentConfig _department() {
  return DepartmentConfig(
    id: 'dept-ed',
    name: 'ED',
    hospital: 'Example Hospital',
    headName: 'Dr Alpha',
    headTitle: 'Consultant',
    weekendDays: const [5, 6],
    coverage: const {
      1: ['A', 'B*'],
      2: ['A', 'B*'],
      3: ['A', 'B*'],
      4: ['A', 'B*'],
      5: ['A', 'B*'],
      6: ['A', 'B*'],
      7: ['A', 'B*'],
    },
    shiftCodes: const [
      ShiftCode(code: 'A', label: 'Morning', startMin: 7 * 60, endMin: 15 * 60),
      ShiftCode(code: 'B*', label: 'Late', startMin: 19 * 60, endMin: 3 * 60),
      ShiftCode(code: 'C', label: 'Night', startMin: 23 * 60, endMin: 7 * 60),
    ],
    rules: const DeptRules(minRestHours: 11),
    doctors: const [
      Doctor(id: 'd1', name: 'Dr One', targetShifts: 12),
      Doctor(id: 'd2', name: 'Dr Two', targetShifts: 12),
      Doctor(id: 'd3', name: 'Dr Three', targetShifts: 12),
    ],
  );
}

List<String> _codes(MonthSchedule schedule, String date) =>
    [for (final slot in schedule.days[date] ?? const <Slot>[]) slot.code];

void main() {
  test('rule 21: a day set to a different cover builds against that day, and '
      'its weekday keeps the default', () {
    final base = _department();

    // 6 January 2027 is a Wednesday, like 13 and 20 January.
    final wednesday = DateTime(2027, 1, 6);
    expect(wednesday.weekday, 3);
    expect(base.postsFor(wednesday), ['A', 'B*']);

    final withDay = base.withDayCover(wednesday, ['A', 'A', 'C']);

    // The day itself, and only the day.
    expect(withDay.postsFor(wednesday), ['A', 'A', 'C']);
    expect(withDay.postsFor(DateTime(2027, 1, 13)), ['A', 'B*']);
    expect(withDay.postsFor(DateTime(2027, 1, 20)), ['A', 'B*']);
    expect(withDay.hasDayCover(wednesday), isTrue);
    expect(withDay.hasDayCover(DateTime(2027, 1, 13)), isFalse);
    expect(withDay.dayCoversIn(2027, 1), ['2027-01-06']);

    final schedule = RosterEngine(withDay, seed: 5).generate(2027, 1);

    // The month's own slots follow the day, not the weekday.
    expect(_codes(schedule, '2027-01-06'), ['A', 'A', 'C']);
    expect(_codes(schedule, '2027-01-13'), ['A', 'B*']);
    expect(_codes(schedule, '2027-01-20'), ['A', 'B*']);

    // The validator must ask the day, not the weekday. The check that proves it
    // without depending on how many posts the doctors could fill: lay the month
    // out as the cover asks for it - every post placed - and judge that.
    final days = <String, List<Slot>>{};
    for (var d = 1; d <= 31; d++) {
      final date = DateTime(2027, 1, d);
      days[dateKey(date)] = [
        for (final code in withDay.postsFor(date))
          Slot(code: code, doctorId: 'd1')
      ];
    }
    final perfect = MonthSchedule(
        year: 2027, month: 1, days: days, report: schedule.report);

    // Judged against the department's cover it is clean on rule 20: the day asks
    // for three posts and three are placed.
    final coverBreaches = Validator(withDay)
        .run(perfect)
        .rules
        .firstWhere((r) => r.rule == 20)
        .breaches;
    expect(coverBreaches, isEmpty,
        reason: 'the day asks for A, A and C, and all three are placed');

    // Judged by the weekday it is not: that day holds no B*, which the weekday
    // asks for. That difference is exactly what the date-first lookup makes.
    final weekdayBreaches = Validator(base)
        .run(perfect)
        .rules
        .firstWhere((r) => r.rule == 20)
        .breaches
        .where((b) => b.date == '2027-01-06');
    expect(weekdayBreaches, isNotEmpty,
        reason: 'the weekday asks for B* on that date; the day does not');
  });

  test('rule 21: a day set back to the weekday default stops being an '
      'exception', () {
    final base = _department();
    final wednesday = DateTime(2027, 1, 6);
    final withDay = base.withDayCover(wednesday, ['C']);
    expect(withDay.dayCover, isNotEmpty);

    final back = withDay.withDayCover(wednesday, ['B*', 'A']);
    expect(back.dayCover, isEmpty);
    expect(back.postsFor(wednesday), ['A', 'B*']);

    final cleared = withDay.withDayCover(wednesday, null);
    expect(cleared.dayCover, isEmpty);
  });

  test('rule 21: the day survives a round trip through the department JSON', () {
    final withDay = _department().withDayCover(DateTime(2027, 1, 6), ['A', 'A', 'C']);
    final back = DepartmentConfig.fromJson(withDay.toJson());
    expect(back.postsFor(DateTime(2027, 1, 6)), ['A', 'A', 'C']);
    expect(back.postsFor(DateTime(2027, 1, 13)), ['A', 'B*']);
  });

  test('rule 21: the weekly and the monthly totals count a day\'s own cover', () {
    final base = _department();
    final wednesday = DateTime(2027, 1, 6);
    final withDay = base.withDayCover(wednesday, ['A', 'A', 'C']);

    // The week of 6 January 2027 runs Monday 4 to Sunday 10.
    expect(base.postsInWeekOf(wednesday), 14);
    expect(withDay.postsInWeekOf(wednesday), 15,
        reason: 'two posts replaced by three on the Wednesday of that week');

    expect(base.postsInMonth(2027, 1), 62);
    expect(withDay.postsInMonth(2027, 1), 63);
  });

  test('rule 59: a month\'s inputs round-trip as a file and rebuild it '
      'identically', () {
    final base = _department();
    // Rule 15's five inputs, all supplied here rather than left to default:
    // one doctor carries leave, a request is filed, and the month before is
    // handed in so its tail can be kept. A capture that supplies none of them
    // is not complete, and asserting completeness from it tests the omission.
    final withLeave = base.copyWith(doctors: [
      for (final d in base.doctors)
        if (d.id == 'd1')
          d.copyWith(unavailableDates: const ['2027-01-11'])
        else
          d,
    ]);
    final config =
        withLeave.withDayCover(DateTime(2027, 1, 6), ['A', 'A', 'C']);
    final first = RosterEngine(config, seed: 9).generate(2027, 1);
    final december = RosterEngine(config, seed: 9).generate(2026, 12);

    final inputs = MonthInputs.capture(
      config: config,
      year: 2027,
      month: 1,
      numbers: {'d1': 13},
      requests: const [
        {'doctorId': 'd2', 'date': '2027-01-12'},
      ],
      previous: december,
    );

    // Rule 15's five inputs are all present, and the file says so.
    expect(inputs.isComplete, isTrue,
        reason: 'a complete file carries all five: ${inputs.completeness}');
    expect(inputs.key, '2027-01');

    final json = inputs.toJson();
    final loaded = MonthInputs.fromJson(json);

    expect(loaded.year, 2027);
    expect(loaded.month, 1);
    expect(loaded.numbers['d1'], 13);
    expect(loaded.doctors.length, config.doctors.length);
    expect(loaded.settingsVersion, config.settingsVersion);

    // The settings come back with the day's own cover intact.
    final rebuiltConfig = loaded.configForBuild();
    expect(rebuiltConfig, isNotNull);
    expect(rebuiltConfig!.postsFor(DateTime(2027, 1, 6)), ['A', 'A', 'C']);

    // Same inputs, same seed, same month.
    final second = RosterEngine(rebuiltConfig, seed: 9).generate(2027, 1);
    // List.sort() returns void, so the sort is applied to the list itself.
    String key(MonthSchedule s) => ([
          for (final date in s.orderedDates)
            for (final slot in s.days[date] ?? const <Slot>[])
              '$date|${slot.code}|${slot.doctorId ?? ''}',
        ]..sort())
            .join(',');

    expect(key(second), key(first),
        reason: 'a month rebuilt from its own inputs must be the same month');

    // Rule 59, the isolation half: the file names one month and only one.
    expect(loaded.belongsTo(first), isTrue);
    expect(
        loaded.belongsTo(MonthSchedule(
          year: 2027,
          month: 2,
          days: const {},
          report: first.report,
          state: MonthState.draft,
          revision: 1,
          exportCount: 0,
          exportSuperseded: false,
          audit: const [],
          overrides: const [],
          solverVersion: 'test',
          provisional: false,
          seed: 1,
          departedNames: const {},
        )),
        isFalse);
  });
}
