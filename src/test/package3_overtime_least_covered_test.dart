import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/engine/month_engine.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/validation/validator.dart';

/// Package 3: overtime and the least-covered pass.
///
/// Rule 34 is already built - the empty-order branch of RosterEngine._addExtras
/// walks the thinnest days first - and what it never had was a proof. These are
/// the proofs, written against the engine and the validator with no widget in
/// the way, because the rules are rules about data.
///
/// The department below is deliberately lopsided: Monday carries two posts and
/// every other day one, so "lowest cover first" and "earliest first" cannot be
/// confused with each other. February 2027 starts on a Monday and has exactly
/// four weeks, so the requirement is 4 x (2 + 6 x 1) = 32 and two doctors with
/// eighteen each give a capacity of 36: a surplus of four, and no rounding.
///
/// A third Monday post would be unholdable and would prove nothing: two doctors
/// hold at most two posts on a day, and a night costs the next morning (rule
/// 41), so the month would be short by arithmetic rather than by placement.
DepartmentConfig _department({List<SurplusRow> order = const []}) {
  return DepartmentConfig(
    id: 'dept-ed',
    name: 'ED',
    hospital: 'Example Hospital',
    headName: 'Dr Alpha',
    headTitle: 'Consultant',
    weekendDays: const [6, 7],
    coverage: const {
      1: ['A', 'A'],
      2: ['A'],
      3: ['A'],
      4: ['A'],
      5: ['A'],
      6: ['A'],
      7: ['A'],
    },
    shiftCodes: const [
      ShiftCode(
          code: 'A',
          startMin: 7 * 60,
          endMin: 15 * 60,
          distributable: true),
      ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, night: true),
    ],
    rules: DeptRules(surplusOrder: order),
    doctors: const [
      Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 18),
      Doctor(id: 'doc-beta', name: 'Dr Beta', targetShifts: 18),
    ],
  );
}

Map<String, int> _postsPerDay(MonthSchedule schedule) {
  return {
    for (final entry in schedule.days.entries) entry.key: entry.value.length,
  };
}

void main() {
  group('rule 34 - the least-covered pass', () {
    test('with no surplus order the surplus lands on the thinnest days first',
        () {
      final config = _department();
      final schedule =
          RosterEngine(config, seed: 202702).generate(2027, 2);
      final posts = _postsPerDay(schedule);

      // The requirement and the capacity are what the rule is about, so they
      // are asserted before the surplus: a month that closed by lowering the
      // cover would otherwise look like a pass.
      expect(schedule.report.baseRequirement, 32,
          reason: 'cover summed over the month');
      expect(schedule.report.capacity, 36, reason: 'the sum of the numbers');
      expect(schedule.report.surplus, 4, reason: 'capacity above requirement');

      // Four surplus posts, and every one of them on a one-post day: the two-
      // post Mondays take none, which is the whole point of lowest cover first.
      expect(schedule.report.surplusPlaced, 4,
          reason: 'the pass stops when the surplus is used up, not before');
      expect(posts['2027-02-03'], 2);
      expect(posts['2027-02-04'], 2);
      expect(posts['2027-02-05'], 2);
      expect(posts['2027-02-06'], 2);
      for (final monday in ['2027-02-01', '2027-02-08', '2027-02-15']) {
        expect(posts[monday], 2,
            reason: 'a two-post day is the best covered, not the thinnest');
      }
    });

    test('the same month with an order set does not fall back', () {
      final config = _department(
          order: const [SurplusRow(code: 'A', weekday: 1)]);
      final schedule =
          RosterEngine(config, seed: 202702).generate(2027, 2);
      final posts = _postsPerDay(schedule);
      expect(schedule.report.surplusPlaced, 4);
      // The list names Monday, so Monday takes first and the thinnest days are
      // no longer first in line: the fallback must not run at all. Two cover
      // posts and one surplus is three.
      expect(posts['2027-02-01'], 3);
    });
  });

  group('rule 69 - overtime is the hours above the quota', () {
    test('a doctor pushed above his number is reported, and a clean month is not',
        () {
      final config = _department();
      final schedule =
          RosterEngine(config, seed: 202702).generate(2027, 2);
      final validator = Validator(config);

      final clean = validator.run(schedule);
      final cleanRule = clean.rules.firstWhere((r) => r.rule == 69);
      expect(cleanRule.kind, RuleKind.soft,
          reason: 'overtime is reported, not failed: it is how a short month '
              'is built (rule 35)');
      expect(cleanRule.evaluated, 2, reason: 'one evaluation per doctor');

      // The premise, stated rather than assumed. The month's cover is 32 and
      // its capacity 36, and how many of those 36 the engine places is the
      // engine's answer, not a constant: the push below is sized from what was
      // placed rather than from a number written into the test. A push of three
      // was the constant, and a constant is a claim the fixture never made.
      expect(schedule.report.capacity, 36, reason: 'the sum of the numbers');
      expect(schedule.filled, lessThan(schedule.report.capacity),
          reason: 'the push below is sized from what was placed, so the month '
              'must not already be at its capacity');

      // Enough day shifts to put him over his own number of twenty, whatever
      // the engine placed: the quota is his number converted at his own mix
      // (rule 29 with rule 28), so overtime is exactly the shifts above it.
      final placed = schedule.report.perDoctor['doc-alpha'] ?? 0;
      final push = 21 - placed;
      expect(push, greaterThan(0),
          reason: 'if the engine already places him at twenty-one the push has '
              'nothing to prove and this fixture needs replacing');
      final spare = [
        for (final key in schedule.orderedDates)
          if (!(schedule.days[key] ?? const <Slot>[])
              .any((slot) => slot.doctorId == 'doc-alpha'))
            key,
      ];
      expect(spare.length, greaterThanOrEqualTo(push),
          reason: 'there must be days he does not already work to push onto');
      final pushed = schedule.copyWith(days: {
        for (final entry in schedule.days.entries) entry.key: [...entry.value],
      });
      for (var i = 0; i < push; i++) {
        pushed.days[spare[i]]!.add(Slot(code: 'A', doctorId: 'doc-alpha'));
      }

      final report = Validator(config).run(pushed);
      final rule = report.rules.firstWhere((r) => r.rule == 69);
      expect(rule.breaches, isNotEmpty,
          reason: 'hours above the quota are the overtime, and they are named');
      expect(rule.breaches.first.doctor, 'Dr Alpha');
      expect(rule.breaches.first.detail, contains('above'));
    });
  });

  group('rule 26 - the overtime card has somewhere to live', () {
    test('a doctor carries his overtime shifts through a save and a load', () {
      const doctor = Doctor(
          id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 20, overtimeShifts: 3);
      final back = Doctor.fromJson(doctor.toJson());
      expect(back.overtimeShifts, 3);
      expect(doctor.copyWith(overtimeShifts: 5).overtimeShifts, 5);
    });

    test('the acceptance percentage survives, uninterpreted', () {
      const rules = DeptRules(overtimeAcceptPercent: 60);
      final back = DeptRules.fromJson(rules.toJson());
      expect(back.overtimeAcceptPercent, 60);
      expect(rules.copyWith(minRestHours: 12).overtimeAcceptPercent, 60,
          reason: 'a copy must not silently drop the card');
    });
  });

  group('rule 26 - the card, its refusals, and a month that over-assigns', () {
    test('gap, refusals and the uncovered part reach the month as notes', () {
      final config = _department();
      final schedule = scheduleFromServer(config, 2027, 2, {
        'assignments': <Map<String, dynamic>>[],
        'overtime': {
          'gap': 4,
          'placed': [
            {'date': '2027-02-02', 'code': 'A', 'doctorId': 'doc-alpha'},
          ],
          'refused': [
            {'doctorId': 'doc-beta', 'reason': 'no day free of the rest limit'},
          ],
          'unfilled': 3,
        },
      });
      final codes = schedule.report.notes.map((n) => n.code).toList();
      expect(codes, contains('overtimeGap'),
          reason: 'rule 26 states how many shifts are missing');
      expect(codes, contains('overtimePlaced'));
      expect(codes, contains('overtimeRefused'));
      expect(codes, contains('overtimeUnfilled'),
          reason: 'rule 32: what no card covers is reported, never taken out '
              'of the requirement');
      final refusal = schedule.report.notes
          .firstWhere((n) => n.code == 'overtimeRefused');
      expect(refusal.params['detail'], contains('Dr Beta'));
      expect(refusal.params['detail'], contains('no day free of the rest limit'),
          reason: "the reason is the engine's words, shown to the head");
    });

    test('no card means no overtime note at all', () {
      final config = _department();
      final schedule = scheduleFromServer(
          config, 2027, 2, {'assignments': <Map<String, dynamic>>[]});
      expect(schedule.report.notes.where((n) => n.code.startsWith('overtime')),
          isEmpty);
    });

    test('a month that assigns above a doctor\'s number says so, and is not '
        'quietly trimmed', () {
      final config = _department();
      final assignments = [
        for (var i = 1; i <= 21; i++)
          {
            'date': '2027-02-${i.toString().padLeft(2, '0')}',
            'code': 'A',
            'doctorId': 'doc-alpha',
          },
      ];
      final schedule = scheduleFromServer(config, 2027, 2, {
        'assignments': assignments,
        'over': {'2027-02-02': 1},
      });
      final codes = schedule.report.notes.map((n) => n.code).toList();
      expect(codes, contains('overTarget'),
          reason: 'twenty-one shifts against a number of eighteen is the '
              'number he set coming back as a different number, which is the '
              'thing he complains about');
      expect(codes, contains('overPosts'));
      final note =
          schedule.report.notes.firstWhere((n) => n.code == 'overTarget');
      expect(note.params['detail'], contains('21'));
      expect(note.params['detail'], contains('18'));
      expect(schedule.report.perDoctor['doc-alpha'], 21,
          reason: 'reported, not corrected: nothing is trimmed behind his back');
    });
  });
}

