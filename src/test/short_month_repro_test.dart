import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/validation/validator.dart';

/// The month the head found on the live site: eight doctors at 18, a four-code
/// daily core with five on Sunday, January 2027, built by the offline engine the
/// deployed bundle actually runs.
///
/// This test used to prove the defect: the cover was filled to the post and
/// every doctor ended short of his number, because nothing took the surplus.
/// Since the map became the record the surplus is placed, so the same month now
/// proves the fix instead - nobody is short, every post the month carries is
/// staffed, and every doctor is on his number. The history stays here because
/// the fixture is the same month: if the defect comes back, this test fails on
/// the same numbers it failed on in December.
///
/// What it asserts now, all on the month above: the cover the department asks
/// for is 129, the month carries 144 posts (cover plus the 15 surplus rule 33
/// line 83 counts as C - R), every one of them is staffed, no doctor is short,
/// and every doctor sits exactly on his number.
void main() {
  // OUTPUT RECORD - not a rule test. The numbers below are what this engine
  // produced for this fixture on 28 December 2026. They are expected to change
  // when the engine improves, and when they do this record is updated with the
  // new numbers: its failure is not a rule failure, and deleting it instead of
  // updating it is how a suite loses its history.
  test('eight doctors at eighteen all reach their number and the surplus is staffed',
      () {
    final names = [
      'Dr. Omar Farouk',
      'Dr. Samir Khoury',
      'Dr. Nadia Aziz',
      'Dr. Karim Mansour',
      'Dr. Rana Habib',
      'Dr. Yusuf Barakat',
      'Dr. Dina Saleh',
      'Dr. Maya Rahal',
    ];
    final doctors = [
      for (var i = 0; i < names.length; i++)
        Doctor(
          id: 'd${i + 1}',
          name: names[i],
          targetShifts: 18,
          allowedCodes: const ['A', 'B', 'C', 'A*', 'B*'],
        ),
    ];
    final config = DepartmentConfig(
      id: 'dept-repro',
      name: 'Accident and Emergency',
      hospital: 'Example Regional Hospital',
      shiftCodes: const [
        ShiftCode(code: 'A', label: 'Morning', startMin: 420, endMin: 900),
        ShiftCode(code: 'B', label: 'Evening', startMin: 900, endMin: 1380),
        ShiftCode(code: 'C', label: 'Night', startMin: 1380, endMin: 420, night: true),
        ShiftCode(code: 'A*', label: 'Morning long', startMin: 420, endMin: 1020),
        ShiftCode(code: 'B*', label: 'Evening long', startMin: 840, endMin: 1380),
      ],
      coverage: const {
        1: ['A', 'B', 'C', 'A*'],
        2: ['A', 'B', 'C', 'A*'],
        3: ['A', 'B', 'C', 'A*'],
        4: ['A', 'B', 'C', 'A*'],
        5: ['A', 'B', 'C', 'A*'],
        6: ['A', 'B', 'C', 'A*'],
        7: ['A', 'B', 'C', 'A*', 'B*'],
      },
      doctors: doctors,
    );

    final schedule = RosterEngine(config).generate(2027, 1);
    final counts = schedule.countByDoctor();
    final required = schedule.required;
    final filled = schedule.filled;
    final capacity = doctors.fold<int>(0, (s, d) => s + d.targetShifts);

    // ignore: avoid_print
    print('SOLVER ${schedule.solverVersion}');
    // ignore: avoid_print
    print('REQUIRED $required FILLED $filled OPEN ${required - filled} CAPACITY $capacity');
    for (final d in doctors) {
      // ignore: avoid_print
      print('DOCTOR ${d.name} ${counts[d.id] ?? 0} / ${d.targetShifts}');
    }
    // The assertions, not just the print: a diagnostic that cannot fail is
    // not a test. This month is the defect - the cover filled to the post with
    // every doctor short - and it fails the moment either half changes.
    expect(schedule.solverVersion, 'local-greedy-1');
    // The three numbers are not the same number, and this test used to assert
    // one of them twice. `required` is every post the month carries
    // (model.dart: `days.values.expand((s) => s).length`), which since the map
    // became the record is the cover PLUS the surplus the map places. The cover
    // is what the department's own pattern asks for, day by day.
    //
    // Rule 33, line 83: "العدد الزيادة = C − R" - the surplus is counted once
    // for the month, as the difference between capacity and requirement. Lines
    // 92 and 111 keep the day clause apart: a surplus on a short day is a
    // failure, and that is a per-day question, not this one.
    var cover = 0;
    for (final day in schedule.days.keys) {
      cover += config.coverage[DateTime.parse(day).weekday]?.length ?? 0;
    }
    expect(cover, 129,
        reason: 'the cover January 2027 asks for: 26 days x 4 + 5 Sundays x 5');
    expect(schedule.required, 144,
        reason: 'every post the month carries: the cover plus the surplus');
    expect(schedule.required - cover, 15,
        reason: 'rule 33 line 83: C - R, counted once for the month');
    expect(schedule.filled, schedule.required,
        reason: 'every post the month carries is staffed');
    // The old line here was `expect(short, doctors.length, reason: 'with
    // nothing flagged to take the surplus, every doctor ends short')`. It read
    // 8, and it reads 0 now: the surplus is placed, so nobody ends short. The
    // assertion is kept and inverted rather than deleted - a doctor below his
    // number is the defect this fixture was built to catch, and it must fail
    // again if it comes back.
    final short = doctors.where((d) => (counts[d.id] ?? 0) < d.targetShifts).length;
    expect(short, 0,
        reason: 'no doctor ends short: the surplus is placed, not left over');
    for (final d in doctors) {
      expect(counts[d.id] ?? 0, d.targetShifts,
          reason: '${d.name} is on his number exactly');
    }
    final placed = doctors.fold<int>(0, (sum, d) => sum + (counts[d.id] ?? 0));
    expect(placed, schedule.required,
        reason: 'the posts placed are every post the month carries');

    final report = Validator(config).run(schedule);
    final rule23 = report.rules.where((r) => r.rule == 23).first;
    expect(rule23.breaches, isEmpty,
        reason: 'every doctor reached his number, so there is no shortfall to '
            'state; when there was one, this rule named it once with both '
            'numbers');
    // 26 Dec 2026: this used to assert one rule-23 line per doctor, which was
    // the shape of the defect it was written against. The month is still short
    // by the same amount; what changed is that the shortfall is stated once with
    // both numbers instead of once per doctor, so this test asserts the amount
    // and the single line, not the per-doctor count. The count above - every
    // doctor below his number - is about the month and is untouched.
    // 26 Dec 2026 this asserted the single shortfall line, and before that one
    // line per doctor. There is no shortfall to name now, so the line above
    // asserts its absence; the shape it had is recorded in the comment there.
    for (final r in report.rules) {
      if (r.breaches.isEmpty) continue;
      // ignore: avoid_print
      print('RULE ${r.rule} ${r.title} breaches=${r.breaches.length}');
      for (final b in r.breaches.take(8)) {
        // ignore: avoid_print
        print('   ${b.doctor ?? ''} ${b.date ?? ''} ${b.detail}');
      }
    }
  });

  // Rule 51, as a rule: a month is never reported short by a search that never
  // tried a second arrangement. This asks the engine's own note - the count of
  // arrangements it walked and the posts it left open - and nothing about the
  // numbers this or any other fixture happens to produce.
  test('rule 51: a short month is never reported by a search that tried one '
      'arrangement', () {
    final config = DepartmentConfig(
      id: 'dept-rule51',
      name: 'Accident and Emergency',
      hospital: 'Example Regional Hospital',
      shiftCodes: const [
        ShiftCode(code: 'A', label: 'Morning', startMin: 420, endMin: 900),
        ShiftCode(code: 'B', label: 'Evening', startMin: 900, endMin: 1380),
        ShiftCode(code: 'C', label: 'Night', startMin: 1380, endMin: 420, night: true),
      ],
      coverage: const {
        1: ['A', 'B', 'C'],
        2: ['A', 'B', 'C'],
        3: ['A', 'B', 'C'],
        4: ['A', 'B', 'C'],
        5: ['A', 'B', 'C'],
        6: ['A', 'B', 'C'],
        7: ['A', 'B', 'C'],
      },
      // One doctor cannot cover three posts a day, so this month must be
      // reported short - which is the only case rule 51 is about.
      doctors: const [Doctor(id: 'd1', name: 'Dr One', targetShifts: 18)],
    );
    final schedule = RosterEngine(config).generate(2027, 1);
    final open = schedule.required - schedule.filled;
    expect(open, greaterThan(0),
        reason: 'the fixture must be short, or rule 51 has nothing to say');
    final note = schedule.report.notes
        .where((n) => n.code == 'arrangementsTried')
        .toList();
    expect(note, isNotEmpty,
        reason: 'a short month carries the arrangement count beside it');
    final tried = note.first.params['value'] as int;
    expect(tried, greaterThan(1),
        reason: 'rule 51: the search walked more than one arrangement before '
            'it left a post open (it walked $tried)');
  });
}
