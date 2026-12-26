import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/feasibility.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/validation/validator.dart';

/// Rules 67 and 68, and item 13 of the plan: a doctor absent mid-month, a doctor
/// joining mid-month, and who could cover what the absence left open.
///
/// Nothing here has been run: there is no Dart or Flutter toolchain in the
/// environment it was written in. CI runs `flutter test` and is the proof.
///
/// February 2027 starts on a Monday and has twenty weekdays, so a weekday cover
/// of one post is twenty posts and a cover of two is forty, with no rounding.
DepartmentConfig _config({
  Map<int, List<String>> coverage = const {
    1: ['A'],
    2: ['A'],
    3: ['A'],
    4: ['A'],
    5: ['A'],
  },
  List<Doctor>? doctors,
}) =>
    DepartmentConfig(
      id: 'dept-absence',
      name: 'Absence',
      hospital: 'Test',
      weekendDays: const [6, 7],
      coverage: coverage,
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'B', startMin: 15 * 60, endMin: 23 * 60),
      ],
      doctors: doctors ??
          const [
            Doctor(id: 'd1', name: 'Dr One', targetShifts: 10),
            Doctor(id: 'd2', name: 'Dr Two', targetShifts: 10),
          ],
    );

bool _worksOn(MonthSchedule schedule, String doctorId, String key) {
  final slots = schedule.days[key] ?? const <Slot>[];
  return slots.any((slot) => slot.doctorId == doctorId);
}

void main() {
  group('rule 67 - a doctor absent mid-month', () {
    test('he is never placed on a day he is away', () {
      final config = _config();
      final schedule = RosterEngine(config, seed: 202702, absences: const [
        MonthAbsence(
          doctorId: 'd1',
          from: '2027-02-10',
          to: '2027-02-20',
          reason: 'sick',
        ),
      ]).generate(2027, 2);

      for (final key in schedule.orderedDates) {
        if (key.compareTo('2027-02-10') < 0) continue;
        if (key.compareTo('2027-02-20') > 0) continue;
        expect(_worksOn(schedule, 'd1', key), isFalse,
            reason: 'rule 67: the days he is away are not his to work');
      }
      // And the days before the absence are his as usual.
      expect(schedule.orderedDates.any((k) => _worksOn(schedule, 'd1', k)),
          isTrue);
    });

    test('the month records what he worked, in hours, and what was left open',
        () {
      final config = _config();
      final schedule = RosterEngine(config, seed: 202702, absences: const [
        MonthAbsence(doctorId: 'd1', from: '2027-02-10', reason: 'sick'),
      ]).generate(2027, 2);

      final terms = schedule.terms;
      expect(terms.absences, hasLength(1));
      final absence = terms.absences.first;
      expect(absence.doctorId, 'd1');
      expect(absence.from, '2027-02-10');
      expect(absence.to, isNull,
          reason: 'no last day means to the end of the month');

      // Item 1 and item 22: the hours before he went, counted the way rule 29
      // counts them. Every code here is eight hours, so the two numbers agree.
      final placed = schedule.report.perDoctor['d1'] ?? 0;
      expect(absence.reducedNumber, placed);
      expect(absence.hoursBeforeAbsence, placed * 8);

      // Item 2: what he still owed is uncovered shifts, and they are named by
      // day and code with the reason each is open. They are the month's open
      // posts, not necessarily on his own days: the month is built forwards, so
      // the gap his absence leaves shows at the end of it.
      expect(absence.uncovered, isNotEmpty);
      var listed = 0;
      for (final post in absence.uncovered) {
        expect(post.date, startsWith('2027-02-'));
        expect(post.code, 'A');
        expect(post.reason, 'absence');
        expect(post.count, greaterThanOrEqualTo(1));
        listed += post.count;
      }
      // What is listed is what he still owed, and no more.
      final owed = 10 - placed;
      expect(listed, lessThanOrEqualTo(owed));
    });

    test('the month is judged against its own record, not today\'s department',
        () {
      final config = _config();
      final schedule = RosterEngine(config, seed: 202702, absences: const [
        MonthAbsence(doctorId: 'd1', from: '2027-02-10', reason: 'sick'),
      ]).generate(2027, 2);
      final again = MonthSchedule.fromJson(schedule.toJson());
      expect(again.terms.absences, hasLength(1));
      expect(again.terms.absences.first.from, '2027-02-10');
      expect(again.terms.absences.first.hoursBeforeAbsence,
          schedule.terms.absences.first.hoursBeforeAbsence);
      expect(again.terms.absences.first.uncovered.length,
          schedule.terms.absences.first.uncovered.length);
    });

    test('the pre-build check knows about the absence too', () {
      // Rule 67 item 3: capacity over the remaining days, and the minimum
      // checked day by day. A check that does not know about the absence
      // promises a month the engine cannot build.
      final config = _config(doctors: const [
        Doctor(id: 'd1', name: 'Dr One', targetShifts: 10),
      ]);
      final report = Feasibility(config, absences: const [
        MonthAbsence(doctorId: 'd1', from: '2027-02-01'),
      ]).check(2027, 2);
      expect(report.feasible, isFalse);
      expect(report.issues.where((i) => i.kind == 'day'), isNotEmpty);
      expect(report.issues.firstWhere((i) => i.kind == 'day').date,
          '2027-02-01');
    });
  });

  group('rule 68 - a doctor joining mid-month', () {
    test('he is never placed before his start date, and the month records it',
        () {
      final config = _config(
        coverage: const {
          1: ['A', 'B'],
          2: ['A', 'B'],
          3: ['A', 'B'],
          4: ['A', 'B'],
          5: ['A', 'B'],
        },
        doctors: const [
          Doctor(id: 'd1', name: 'Dr One', targetShifts: 10),
          Doctor(id: 'd2', name: 'Dr Two', targetShifts: 10),
          Doctor(
              id: 'd3',
              name: 'Dr Three',
              targetShifts: 10,
              startDate: '2027-02-15'),
        ],
      );
      final schedule = RosterEngine(config, seed: 202702).generate(2027, 2);

      for (final key in schedule.orderedDates) {
        if (key.compareTo('2027-02-15') >= 0) continue;
        expect(_worksOn(schedule, 'd3', key), isFalse,
            reason: 'rule 68 item 5: the days before he arrived are untouched');
      }

      final joins = schedule.terms.joins;
      expect(joins, hasLength(1));
      final join = joins.first;
      expect(join.doctorId, 'd3');
      expect(join.startDate, '2027-02-15');
      // 15 to 26 February, weekdays only: ten days.
      expect(join.daysAvailable, 10);
      expect(join.capacityAdded, 10);
      expect(join.reReviewed, isNotEmpty);
      for (final entry in join.reReviewed) {
        final key = entry.split('|').first;
        expect(key.compareTo('2027-02-15'), greaterThanOrEqualTo(0));
      }
      expect(schedule.terms.startDateFor('d3'), '2027-02-15');
      // Rule 68 item 1, as main ruled on 22 December: his number times the
      // average length of the codes he may work, weighted by the department's
      // cover for them. Both codes here are eight hours, so the average is 480
      // minutes and ten shifts is eighty hours.
      expect(join.averageShiftMinutes, 480);
      expect(join.quotaHours, 80);
      expect(join.weightedBy, 'cover');
    });

    test('the quota follows the codes he may work, not the whole department',
        () {
      // A is eight hours, B is four. Allowed everything, the average is the
      // department's own mix (6 hours here, because the cover asks the same of
      // each); allowed only A, it is eight. That difference is the reason the
      // average is weighted by the cover rather than taken as a mode.
      DepartmentConfig build({List<String> allowed = const []}) => _config(
            coverage: const {
              1: ['A', 'B'],
              2: ['A', 'B'],
              3: ['A', 'B'],
              4: ['A', 'B'],
              5: ['A', 'B'],
            },
            doctors: [
              const Doctor(id: 'd1', name: 'Dr One', targetShifts: 10),
              const Doctor(id: 'd2', name: 'Dr Two', targetShifts: 10),
              Doctor(
                  id: 'd3',
                  name: 'Dr Three',
                  targetShifts: 10,
                  startDate: '2027-02-15',
                  allowedCodes: allowed),
            ],
          );
      // B is four hours in this department.
      DepartmentConfig withShortB(DepartmentConfig c) => c.copyWith(
            shiftCodes: const [
              ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
              ShiftCode(code: 'B', startMin: 15 * 60, endMin: 19 * 60),
            ],
          );

      final all = RosterEngine(withShortB(build()), seed: 202702)
          .generate(2027, 2)
          .terms
          .joins
          .first;
      expect(all.averageShiftMinutes, 360,
          reason: 'equal cover of an eight-hour and a four-hour code');
      expect(all.quotaHours, 60);

      final onlyDays =
          RosterEngine(withShortB(build(allowed: const ['A'])), seed: 202702)
              .generate(2027, 2)
              .terms
              .joins
              .first;
      expect(onlyDays.averageShiftMinutes, 480);
      expect(onlyDays.quotaHours, 80);
    });

    test('he covers the open shifts first, inside his own number', () {
      // Two posts a day on twenty weekdays is forty posts against a capacity of
      // twenty-four, so the month is short. The joiner arrives on the 15th with
      // three shifts to do and does them: a joiner who arrives and is not put on
      // the open posts is the thing rule 68 item 3 exists to stop.
      //
      // His number is six, not three, because the number a joiner must reach is
      // pro-rated over the days his contract covers the month (item 9, his rule
      // of 22 December): six over half of February is three, and three is what
      // "inside his own number" means here.
      final config = _config(
        coverage: const {
          1: ['A', 'B'],
          2: ['A', 'B'],
          3: ['A', 'B'],
          4: ['A', 'B'],
          5: ['A', 'B'],
        },
        doctors: const [
          Doctor(id: 'd1', name: 'Dr One', targetShifts: 10),
          Doctor(id: 'd2', name: 'Dr Two', targetShifts: 10),
          Doctor(
              id: 'd3',
              name: 'Dr Three',
              targetShifts: 6,
              startDate: '2027-02-15'),
        ],
      );
      final schedule = RosterEngine(config, seed: 202702).generate(2027, 2);
      expect(schedule.filled, lessThan(schedule.required),
          reason: 'the month is short by construction');
      expect(schedule.report.perDoctor['d3'], 3,
          reason: 'the joiner covers his own number out of the open posts');
      for (final key in schedule.orderedDates) {
        if (!_worksOn(schedule, 'd3', key)) continue;
        expect(key.compareTo('2027-02-15'), greaterThanOrEqualTo(0));
      }
    });

    test('a doctor with no start date is not a joiner', () {
      final config = _config();
      final schedule = RosterEngine(config, seed: 202702).generate(2027, 2);
      expect(schedule.terms.joins, isEmpty);
      expect(schedule.terms.startDates, isEmpty);
    });
  });

  group('the absence reaches the engine from the month, not from a setting', () {
    test('an absence recorded on the month is what the rebuild uses', () {
      // Rule 67 and plan item 21: the record lives on the month. The screen
      // writes it there, the engine reads it back off the month, and no
      // setting carries it - so an old month keeps the absence it was built
      // with however the department changes afterwards.
      final config = _config();
      final first = RosterEngine(config, seed: 202702).generate(2027, 2);
      final recorded = first.copyWith(
        terms: first.terms.withAbsence(
          const MonthAbsence(doctorId: 'd1', from: '2027-02-10'),
        ),
      );
      expect(recorded.terms.absences, hasLength(1));

      final rebuilt =
          RosterEngine(config, seed: 202702, existing: recorded).generate(2027, 2);
      expect(rebuilt.terms.absences, hasLength(1));
      expect(rebuilt.terms.absences.first.from, '2027-02-10');
      for (final key in rebuilt.orderedDates) {
        if (key.compareTo('2027-02-10') < 0) continue;
        expect(_worksOn(rebuilt, 'd1', key), isFalse);
      }
    });

    test('a second absence for the same doctor replaces the first', () {
      const one = MonthAbsence(doctorId: 'd1', from: '2027-02-10');
      const two = MonthAbsence(doctorId: 'd1', from: '2027-02-15', to: '2027-02-20');
      const other = MonthAbsence(doctorId: 'd2', from: '2027-02-01');
      final terms = const MonthTerms()
          .withAbsence(one)
          .withAbsence(other)
          .withAbsence(two);
      expect(terms.absences, hasLength(2),
          reason: 'one record per doctor, and nobody else\'s touched');
      expect(terms.absenceFor('d1')!.from, '2027-02-15');
      expect(terms.absenceFor('d2')!.from, '2027-02-01');
      expect(terms.withoutAbsence('d1').absences, hasLength(1));
    });

    test('a start date can be cleared, not only set', () {
      const doctor = Doctor(
          id: 'd1', name: 'One', targetShifts: 10, startDate: '2027-02-15');
      expect(doctor.copyWith(startDate: '2027-02-20').startDate, '2027-02-20');
      expect(doctor.copyWith(clearStartDate: true).startDate, isNull);
      expect(doctor.copyWith(name: 'Two').startDate, '2027-02-15');
    });
  });

  group('a rule that evaluated nothing is not a rule that passed', () {
    test('with no absence, rule 67 reports as not evaluated', () {
      final config = _config();
      final schedule = RosterEngine(config, seed: 202702).generate(2027, 2);
      final report = Validator(config, terms: schedule.terms).run(schedule);
      final rule67 = report.rules.firstWhere((r) => r.rule == 67);
      expect(rule67.kind, RuleKind.notEvaluated);
      expect(rule67.evaluated, 0);
      expect(rule67.breaches, isEmpty);
      expect(report.notEvaluated.map((r) => r.rule), contains(67));
    });

    test('with an absence, rule 67 reports as a hard rule and counts its days',
        () {
      final config = _config();
      final schedule = RosterEngine(config, seed: 202702, absences: const [
        MonthAbsence(doctorId: 'd1', from: '2027-02-10', to: '2027-02-20'),
      ]).generate(2027, 2);
      final report = Validator(config, terms: schedule.terms).run(schedule);
      final rule67 = report.rules.firstWhere((r) => r.rule == 67);
      expect(rule67.kind, RuleKind.hard);
      // Eleven calendar days, the 10th to the 20th.
      expect(rule67.evaluated, 11);
      expect(rule67.breaches, isEmpty,
          reason: 'the placer never puts him on a day he is away');
    });
  });

  group('item 13 - who could cover what the absence left open', () {
    test('every suggestion is a doctor who could take it under the hard set',
        () {
      final config = _config(
        coverage: const {
          1: ['A', 'B'],
          2: ['A', 'B'],
          3: ['A', 'B'],
          4: ['A', 'B'],
          5: ['A', 'B'],
        },
        // Five doctors at eight each is forty shifts against forty posts, and
        // two posts a day leaves three doctors free on every day of the month.
        // That slack is deliberate: the question here is whether the candidate
        // filter lets anyone through, and a department with no spare doctor
        // would answer "nobody" for a reason that is not the filter's fault.
        doctors: const [
          Doctor(id: 'd1', name: 'Dr One', targetShifts: 8),
          Doctor(id: 'd2', name: 'Dr Two', targetShifts: 8),
          Doctor(id: 'd3', name: 'Dr Three', targetShifts: 8),
          Doctor(id: 'd4', name: 'Dr Four', targetShifts: 8),
          Doctor(id: 'd5', name: 'Dr Five', targetShifts: 8),
        ],
      );
      // The absence runs from the 3rd to the end of the month, with no last
      // day. That matters: an absence that ended on the 20th would leave him the
      // week of the 22nd, twelve available weekdays for eight shifts, and the
      // month would fill with nothing open to suggest anybody for. The test
      // wants open posts, so it removes the days he could have used.
      final schedule = RosterEngine(config, seed: 202702, absences: const [
        MonthAbsence(doctorId: 'd1', from: '2027-02-03', reason: 'sick'),
      ]).generate(2027, 2);

      final absence = schedule.terms.absences.first;
      expect(absence.uncovered, isNotEmpty,
          reason: 'two weekdays for eight shifts leaves the month short');
      expect(absence.cover, isNotEmpty,
          reason: 'four doctors are left for two posts a day, so somebody is '
              'free on the day of an open post');

      final numbers = {
        for (final doctor in config.doctors) doctor.id: doctor.targetShifts,
      };
      for (final suggestion in absence.cover) {
        expect(suggestion.doctorId, isNot('d1'),
            reason: 'the absent doctor cannot cover his own shift');
        expect(suggestion.date, startsWith('2027-02-'));
        expect(suggestion.number, numbers[suggestion.doctorId]);
        // Not already working that day: a suggestion is a doctor who is free.
        expect(_worksOn(schedule, suggestion.doctorId, suggestion.date), isFalse);
      }
      // Inside their number first: for each open post, once an overtime
      // suggestion appears no suggestion inside a number may follow it. The
      // order is per post - the list is the posts one after another - so the
      // check is grouped by date and code rather than run across the whole list.
      final byPost = <String, List<CoverSuggestion>>{};
      for (final suggestion in absence.cover) {
        byPost
            .putIfAbsent('${suggestion.date}|${suggestion.code}', () => [])
            .add(suggestion);
      }
      for (final entry in byPost.entries) {
        var seenOvertime = false;
        for (final suggestion in entry.value) {
          if (!suggestion.withinNumber) seenOvertime = true;
          if (seenOvertime) {
            expect(suggestion.withinNumber, isFalse,
                reason: 'inside a number first, for ${entry.key}');
          }
        }
      }
    });

    test('the suggestions travel with the month', () {
      final config = _config(
        coverage: const {
          1: ['A', 'B'],
          2: ['A', 'B'],
          3: ['A', 'B'],
          4: ['A', 'B'],
          5: ['A', 'B'],
        },
        doctors: const [
          Doctor(id: 'd1', name: 'Dr One', targetShifts: 10),
          Doctor(id: 'd2', name: 'Dr Two', targetShifts: 10),
          Doctor(id: 'd3', name: 'Dr Three', targetShifts: 10),
        ],
      );
      final schedule = RosterEngine(config, seed: 202702, absences: const [
        MonthAbsence(doctorId: 'd1', from: '2027-02-10', reason: 'sick'),
      ]).generate(2027, 2);
      final again = MonthSchedule.fromJson(schedule.toJson());
      expect(again.terms.absences.first.cover.length,
          schedule.terms.absences.first.cover.length);
      if (schedule.terms.absences.first.cover.isNotEmpty) {
        expect(again.terms.absences.first.cover.first.doctorId,
            schedule.terms.absences.first.cover.first.doctorId);
      }
    });
  });
}
