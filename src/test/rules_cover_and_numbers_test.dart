import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/validation/validator.dart';

/// Rules 20 and 23/30 - the cover a day asks for, and every doctor at his
/// number - and rules 51 and 58, the two checks the repair work leans on.
///
/// Every test here breaks the rule on purpose and proves the check says so.
/// A month that is simply fine proves the month, not the check: the validator
/// could stop reporting rule 20 tomorrow and a clean month would stay green.
/// So each test builds the month that breaks one rule, and one test per rule
/// builds the same month unbroken to show the check stays quiet.

const int _year = 2027;
const int _monthNo = 2;

/// The department these tests measure. Two doctors, two clinical codes on every
/// day, and S for the case rule 20 names: a supervision shift fills a cell and
/// never covers a day.
DepartmentConfig _department({
  Map<int, List<String>>? coverage,
  List<Doctor>? doctors,
}) =>
    DepartmentConfig(
      id: 'dept-ed',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Alpha',
      headTitle: 'Consultant',
      weekendDays: const [5, 6],
      coverage: coverage ??
          const {
            1: ['A', 'B*'],
            2: ['A', 'B*'],
            3: ['A', 'B*'],
            4: ['A', 'B*'],
            5: ['A', 'B*'],
            6: ['A', 'B*'],
            7: ['A', 'B*'],
          },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, night: true),
        ShiftCode(
            code: 'S',
            startMin: 8 * 60,
            endMin: 14 * 60,
            noHours: true,
            kind: 'supervision'),
      ],
      doctors: doctors ??
          const [
            Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 28),
            Doctor(id: 'doc-beta', name: 'Dr Beta', targetShifts: 28),
          ],
    );

int _lastDay() => DateTime(_year, _monthNo + 1, 0).day;

/// A fixed grid, so a test measures the check and not the engine: every day
/// carries one A and one B*, alternating between the two doctors, which gives
/// each of them twenty-eight shifts in February.
///
/// [edit] lets a test change one day's posts; [numbers] overrides the numbers
/// the month records for itself, which is how the snapshot tests put a number
/// in the month that today's settings do not carry.
MonthSchedule _month(
  DepartmentConfig config, {
  List<Slot> Function(DateTime date, List<Slot> slots)? edit,
  Map<String, int>? numbers,
  List<ReportNote> notes = const [],
}) {
  final days = <String, List<Slot>>{};
  for (var d = 1; d <= _lastDay(); d++) {
    final date = DateTime(_year, _monthNo, d);
    final even = d.isEven;
    var slots = <Slot>[
      Slot(code: 'A', doctorId: even ? 'doc-alpha' : 'doc-beta'),
      Slot(code: 'B*', doctorId: even ? 'doc-beta' : 'doc-alpha'),
    ];
    if (edit != null) slots = edit(date, slots);
    days[dateKey(date)] = slots;
  }
  return _schedule(config, days, numbers: numbers, notes: notes);
}

/// One open post on the tenth, and nothing else worked all month. Rule 51 and
/// rule 58 are about a single post and a single doctor, so the month carries one
/// of each: a busy month would make the reason for the open post the block
/// limits rather than a free doctor, which is a different test.
MonthSchedule _oneOpenPost(
  DepartmentConfig config, {
  Map<String, int>? numbers,
  List<ReportNote> notes = const [],
}) {
  final target = dateKey(DateTime(_year, _monthNo, 10));
  final days = <String, List<Slot>>{};
  for (var d = 1; d <= _lastDay(); d++) {
    final key = dateKey(DateTime(_year, _monthNo, d));
    days[key] = key == target
        ? [Slot(code: 'B*', doctorId: 'doc-alpha'), Slot(code: 'A')]
        : <Slot>[];
  }
  return _schedule(config, days, numbers: numbers, notes: notes);
}

MonthSchedule _schedule(
  DepartmentConfig config,
  Map<String, List<Slot>> days, {
  Map<String, int>? numbers,
  List<ReportNote> notes = const [],
}) {
  final posts = days.values.fold<int>(0, (sum, slots) => sum + slots.length);
  final filled =
      days.values.fold<int>(0, (sum, slots) => sum + slots.where((s) => s.filled).length);
  return MonthSchedule(
    year: _year,
    month: _monthNo,
    days: days,
    report: GenerationReport(
      required: posts,
      filled: filled,
      notes: notes,
      targets: {for (final doc in config.doctors) doc.id: doc.targetShifts},
      capacity: config.doctors.fold(0, (sum, d) => sum + d.targetShifts),
      baseRequirement: posts,
      requirement: posts,
    ),
    seed: _year * 100 + _monthNo,
    solverVersion: 'test',
    terms: MonthTerms(
      numbers: numbers ??
          {for (final doc in config.doctors) doc.id: doc.targetShifts},
      settings: config.toJson(),
      settingsVersion: config.settingsVersion,
      takenAt: '2026-12-21T17:00:00+03:00',
    ),
  );
}

RuleResult _rule(ValidationReport report, int rule) =>
    report.rules.firstWhere((r) => r.rule == rule);

void main() {
  group('rule 20 - the cover per day', () {
    test('a day one post short of its cover is reported, with the count', () {
      final config = _department();
      final month = _month(config, edit: (date, slots) {
        if (date.day != 3) return slots;
        // The third asks for one A and one B*, and only the B* is held.
        return slots.where((s) => s.code != 'A').toList();
      });
      final r20 = _rule(Validator(config, terms: month.terms).run(month), 20);

      expect(r20.breaches, hasLength(1));
      final breach = r20.breaches.single;
      expect(breach.key, 'coverShort');
      expect(breach.date, '2027-02-03');
      expect(breach.args['code'], 'A');
      expect(breach.args['placed'], '0');
      expect(breach.args['want'], '1');
      // Every day is evaluated on each code it asks for: 28 days, two codes.
      expect(r20.evaluated, 56);
    });

    test('a supervision post fills a cell and never covers a day', () {
      // Every Monday asks for a supervision post as well as the two clinical
      // ones, and the post is filled: rule 20 still says the day is not covered.
      final config = _department(coverage: {
        for (var weekday = 1; weekday <= 7; weekday++)
          weekday: weekday == DateTime.monday
              ? const ['A', 'B*', 'S']
              : const ['A', 'B*'],
      });
      final month = _month(config, edit: (date, slots) {
        if (date.weekday != DateTime.monday) return slots;
        return [...slots, Slot(code: 'S', doctorId: 'doc-beta')];
      });
      final r20 = _rule(Validator(config, terms: month.terms).run(month), 20);

      expect(r20.breaches, hasLength(4), reason: 'four Mondays in February');
      for (final breach in r20.breaches) {
        expect(breach.key, 'coverNonClinical');
        expect(breach.args['code'], 'S');
        expect(breach.args['kind'], 'supervision');
      }
    });

    test('a month that carries the cover it asks for is clean', () {
      final config = _department();
      final month = _month(config);
      final r20 = _rule(Validator(config, terms: month.terms).run(month), 20);
      expect(r20.breaches, isEmpty);
      expect(r20.evaluated, 56);
    });
  });

  group('rule 23/30 - every doctor achieves his number', () {
    test('a doctor above his number and one below are both reported', () {
      final config = _department();
      // One shift moved from Osama to Hashim: the cover is untouched, and the
      // two numbers are not.
      final month = _month(config, edit: (date, slots) {
        if (date.day != 3) return slots;
        return [
          for (final slot in slots)
            Slot(
                code: slot.code,
                doctorId: slot.code == 'B*' ? 'doc-beta' : slot.doctorId),
        ];
      });
      final r23 = _rule(Validator(config, terms: month.terms).run(month), 23);

      expect(r23.breaches, hasLength(2));
      final alpha = r23.breaches.firstWhere((b) => b.doctor == 'Dr Alpha');
      final beta = r23.breaches.firstWhere((b) => b.doctor == 'Dr Beta');
      expect(alpha.key, 'numberOff');
      expect(alpha.args['got'], '27');
      expect(alpha.args['target'], '28');
      expect(beta.args['got'], '29');
      expect(beta.args['target'], '28');
      expect(r23.evaluated, 2, reason: 'one evaluation per doctor');
    });

    test("the number judged is the month's own, not today's setting", () {
      // The month was built when Osama's number was thirty. The department now
      // says twenty-eight. The month is judged by thirty, and it says so.
      final config = _department();
      final month = _month(config, numbers: {'doc-alpha': 30, 'doc-beta': 28});
      final report = Validator(config, terms: month.terms).run(month);
      final r23 = _rule(report, 23);

      expect(report.againstSnapshot, isTrue);
      // One line, and it is the aggregate. What this test is about has not
      // changed - the month is judged by the numbers it was built with - but
      // the line that carries them changed on 26 December: when the numbers add
      // up to more than the month holds, rule 23 says it once with both numbers
      // instead of once per doctor. So the proof that the MONTH's numbers were
      // read is the sum: thirty for Dr Alpha and twenty-eight for Dr Beta is 58
      // against 56 posts, where today's settings would be 28 + 28 = 56 and
      // would not raise the line at all.
      expect(r23.breaches, hasLength(1));
      final aggregate = r23.breaches.single;
      expect(aggregate.key, 'targetsExceedPosts');
      expect(aggregate.args['targets'], '58',
          reason: "the month's numbers, not the department's current ones");
      expect(aggregate.args['posts'], '56');
    });

    test('a month where every doctor is at his number is clean', () {
      final config = _department();
      final month = _month(config);
      final r23 = _rule(Validator(config, terms: month.terms).run(month), 23);
      expect(r23.breaches, isEmpty);
      expect(r23.evaluated, 2);
    });
  });

  group('rule 51 - an open post carries the reason it is open', () {
    test('a post left open with an eligible doctor free is reported', () {
      // Osama holds the night post, Hashim is free, under his number, and takes
      // the A post. The month called the day short anyway: that is the failure
      // the rule names, and it is not the same as a day nobody could take.
      final config = _department();
      final month = _oneOpenPost(config, numbers: {'doc-alpha': 1, 'doc-beta': 1});
      final r51 = _rule(Validator(config, terms: month.terms).run(month), 51);

      expect(r51.breaches, hasLength(1));
      final breach = r51.breaches.single;
      expect(breach.key, 'openFreeDoctor');
      expect(breach.date, '2027-02-10');
      expect(breach.args['code'], 'A');
      expect(r51.evaluated, 1);
    });

    test('a post nobody could take is open with a reason, and is not reported',
        () {
      // Both doctors are away that day, so the open post has a reason the rule
      // accepts. The check must stay quiet: it reports a month that reports
      // itself short without saying why, not a month that is short.
      final config = _department(doctors: const [
        Doctor(
            id: 'doc-alpha',
            name: 'Dr Alpha',
            targetShifts: 1,
            unavailableDates: ['2027-02-10']),
        Doctor(
            id: 'doc-beta',
            name: 'Dr Beta',
            targetShifts: 1,
            unavailableDates: ['2027-02-10']),
      ]);
      final month = _oneOpenPost(config, numbers: {'doc-alpha': 1, 'doc-beta': 1});
      final r51 = _rule(Validator(config, terms: month.terms).run(month), 51);

      expect(r51.breaches, isEmpty);
      expect(r51.evaluated, 1);
    });
  });

  group('rule 58 - a month wrong per doctor is repaired, or says why not', () {
    test('a doctor under his number with nothing saying why is reported', () {
      final config = _department();
      // Osama holds one shift against a number of two, no leave, no repair
      // named: the gap is real and unexplained.
      final month = _oneOpenPost(config, numbers: {'doc-alpha': 2, 'doc-beta': 0});
      final r58 = _rule(Validator(config, terms: month.terms).run(month), 58);

      expect(r58.breaches, hasLength(1));
      final breach = r58.breaches.single;
      expect(breach.key, 'numberUnrepaired');
      expect(breach.doctor, 'Dr Alpha');
      expect(breach.args['got'], '1');
      expect(breach.args['target'], '2');
      expect(r58.evaluated, 1);
    });

    test('the same gap, named with its reason, is not reported', () {
      // The month tried to repair him and could not, and says so in its own
      // notes, with the reason. Rule 58 asks for the name and the reason.
      final config = _department();
      final month = _oneOpenPost(config,
          numbers: {'doc-alpha': 2, 'doc-beta': 0},
          notes: const [
            ReportNote('repairShort', {
              'doctorId': 'doc-alpha',
              'reason': 'noDayFree',
            }),
          ]);
      final r58 = _rule(Validator(config, terms: month.terms).run(month), 58);

      expect(r58.breaches, isEmpty);
      expect(r58.evaluated, 1);
    });

    test('a note that names the doctor without a reason does not satisfy it',
        () {
      // The rule's words are "named with the reason". A note carrying only the
      // doctor's id is a name with no reason, so the gap stays reported.
      final config = _department();
      final month = _oneOpenPost(config,
          numbers: {'doc-alpha': 2, 'doc-beta': 0},
          notes: const [
            ReportNote('repairShort', {'doctorId': 'doc-alpha'}),
          ]);
      final r58 = _rule(Validator(config, terms: month.terms).run(month), 58);

      expect(r58.breaches, hasLength(1));
      expect(r58.breaches.single.key, 'numberUnrepaired');
      expect(r58.breaches.single.doctor, 'Dr Alpha');
    });
  });
}

