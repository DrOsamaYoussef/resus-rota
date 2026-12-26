// Rules 31, 32, 18, 28 and 13, each with a test that names it.
//
// Written 26 December 2026 because the audit found these five had no test
// naming them. Rewritten the same evening: the first version of 32, 28 and 13
// passed without the rule being implemented, so each of them now names the
// change that would make it fail.
//
// 32 was asserting the feasibility verdict, not the arithmetic: the rule says
// what the month's size, surplus and shortfall are, and that the cover is never
// reduced. The test now measures those four numbers.
//
// 28 was asserting that two codes of the same length both read 480, which a
// constant would satisfy. The test now uses three lengths, two of them in the
// same month, so a fixed length cannot pass.
//
// 13 was asserting that the engine labels its output a draft, which says
// nothing about printing, exporting or carrying. The test now measures the
// three gates the rule names: export, the year's ledger, and the approval lock.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/feasibility.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/engine/ledger.dart';
import 'package:resus_rota/src/engine/repair.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/validation/validator.dart';

const _a = ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60);
const _b = ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, night: true);

/// Seven hours: 19:00 to 02:00. A code's length is its own.
const _b7 = ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 2 * 60, night: true);
const _c = ShiftCode(code: 'C', startMin: 8 * 60, endMin: 18 * 60);
const _s = ShiftCode(
    code: 'S', startMin: 480, endMin: 960, noHours: true, kind: 'supervision');

DepartmentConfig _department({
  Map<int, List<String>>? coverage,
  List<Doctor>? doctors,
  List<ShiftCode>? codes,
}) =>
    DepartmentConfig(
      id: 'dept-ed',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
      weekendDays: const [5, 6],
      coverage: coverage ?? const {1: ['A', 'B*']},
      shiftCodes: codes ?? const [_a, _b, _s],
      doctors: doctors ??
          const [
            Doctor(id: 'doc-a', name: 'Dr Alpha', targetShifts: 6),
            Doctor(id: 'doc-b', name: 'Dr Beta', targetShifts: 6),
          ],
    );

MonthSchedule _month(DepartmentConfig config,
    {Map<String, int>? numbers, int filled = 0}) {
  final days = <String, List<Slot>>{};
  for (var d = 1; d <= 28; d++) {
    final key = dateKey(DateTime(2027, 2, d));
    days[key] = d <= filled
        ? [Slot(code: 'A', doctorId: config.doctors.first.id)]
        : <Slot>[Slot(code: 'A')];
  }
  final posts = days.values.fold<int>(0, (s, v) => s + v.length);
  return MonthSchedule(
    year: 2027,
    month: 2,
    days: days,
    report: GenerationReport(
      required: posts,
      filled: filled,
      notes: const [],
      targets: {for (final d in config.doctors) d.id: d.targetShifts},
      capacity: config.doctors.fold(0, (s, d) => s + d.targetShifts),
      baseRequirement: posts,
      requirement: posts,
    ),
    seed: 1,
    solverVersion: 'test',
    terms: MonthTerms(
      numbers: numbers ?? {for (final d in config.doctors) d.id: d.targetShifts},
      settings: config.toJson(),
      settingsVersion: config.settingsVersion,
      takenAt: '2026-12-26T18:00:00+03:00',
    ),
  );
}

void main() {
  test('rule 31 - the requirement is the cover summed over the days', () {
    // January 2027 has four Mondays (4, 11, 18, 25) and four Wednesdays
    // (6, 13, 20, 27). Two posts on Monday and one on Wednesday is 4*2 + 4*1.
    // The change that makes this fail: counting one post a day whatever the
    // cover holds, or reading the day of the month as the weekday.
    final config = _department(coverage: {
      1: ['A', 'B*'],
      3: ['A'],
    });
    final report = Feasibility(config).check(2027, 1);
    expect(report.requirement, 4 * 2 + 4 * 1,
        reason: 'the requirement is the cover of every day, added up');
  });

  test('rule 32 - the comparison, and the month\'s size', () {
    // Two doctors at six is twelve against a cover of eight: the numbers are
    // above the cover, so the surplus is the difference and there is no
    // shortfall. Two doctors at three is six against the same eight: the
    // shortfall is the difference, there is no surplus, and the cover stays
    // eight - it is never lowered to what the numbers can take.
    //
    // The changes that make this fail: forcing the surplus to zero, forcing
    // the shortfall to zero, or lowering the cover to capacity when the
    // numbers fall short.
    final above = _department(doctors: const [
      Doctor(id: 'doc-a', name: 'Dr Alpha', targetShifts: 6),
      Doctor(id: 'doc-b', name: 'Dr Beta', targetShifts: 6),
    ]);
    final below = _department(doctors: const [
      Doctor(id: 'doc-a', name: 'Dr Alpha', targetShifts: 3),
      Doctor(id: 'doc-b', name: 'Dr Beta', targetShifts: 3),
    ]);
    final big = RosterEngine(above, seed: 202701).generate(2027, 1).report;
    final small = RosterEngine(below, seed: 202701).generate(2027, 1).report;

    expect(big.capacity, 12);
    expect(big.baseRequirement, 8);
    expect(big.surplus, big.capacity - big.baseRequirement,
        reason: 'the numbers are above the cover, so the surplus is C - R');
    expect(big.shortfall, 0);

    expect(small.capacity, 6);
    expect(small.baseRequirement, 8);
    expect(small.shortfall, small.baseRequirement - small.capacity,
        reason: 'the numbers are under the cover, so the shortfall is R - C');
    expect(small.surplus, 0);
    expect(small.required, small.baseRequirement,
        reason: 'the cover is never reduced to what the numbers can reach');
    expect(small.filled, lessThan(small.required),
        reason: 'the posts nobody holds stay empty rather than disappearing');
  });

  test('rule 18 - a month\'s numbers belong to that month', () {
    // The department says six; the month's own record says three. The check
    // must judge the month by three, or a number changed after the month was
    // built would re-judge a month that was built on the old one.
    //
    // The change that makes this fail: reading the department's numbers
    // instead of the month's terms.
    final config = _department();
    final month = _month(config, numbers: {'doc-a': 3, 'doc-b': 6}, filled: 2);
    final report = Validator(config, terms: month.terms).run(month);
    final texts = [
      for (final rule in report.rules)
        for (final b in rule.breaches) b.detail
    ].join(' | ');
    expect(texts, contains('against a number of 3'),
        reason: 'the month is judged by the number it carries, not by the '
            'department\'s number today');
  });

  test('rule 28 - a code\'s length is its own, and the counts are shifts', () {
    // Three lengths: eight hours, seven hours (19:00 to 02:00) and ten hours.
    // Two of them sit in the same month, so a length read once for the whole
    // department cannot pass. A code with no hours fills a post, enters the
    // count, and gives no hours - the month's hour floor is the measure of
    // that, because the floor is the one place the hours are added up and
    // shown.
    //
    // The changes that make this fail: a fixed length for every code, a length
    // that ignores the midnight crossing, a cover counted in hours instead of
    // shifts, or an hour sum that stops skipping the no-hours code.
    expect(_a.durationMinutes, 480);
    expect(_b7.durationMinutes, 420,
        reason: 'a shift that ends after midnight is as long as its own times');
    expect(_c.durationMinutes, 600);
    expect(_s.durationMinutes, 0,
        reason: 'the field itself says a code with no hours has no length, so '
            'no caller has to remember it');

    final mixed = _department(
      codes: const [_a, _b7, _s],
      coverage: const {
        1: ['A', 'B*'],
        3: ['A', 'S'],
      },
      doctors: const [
        Doctor(id: 'doc-a', name: 'Dr Alpha', targetShifts: 6),
        Doctor(id: 'doc-b', name: 'Dr Beta', targetShifts: 6),
      ],
    );
    final report = Feasibility(mixed).check(2027, 1);
    expect(report.requirement, 4 * 2 + 4 * 2,
        reason: 'two posts a day on Monday and Wednesday, whatever their '
            'lengths: the count is shifts');

    // Five supervision posts and nothing else: five posts, no hours.
    final supervision = DepartmentConfig(
      id: 'dept-ed',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
      weekendDays: const [5, 6],
      coverage: const {1: ['S']},
      shiftCodes: const [_s],
      rules: const DeptRules(minHoursPerMonth: 40),
      doctors: const [Doctor(id: 'doc-a', name: 'Dr Alpha', targetShifts: 5)],
    );
    final days = <String, List<Slot>>{};
    for (var d = 1; d <= 5; d++) {
      days[dateKey(DateTime(2027, 1, d))] = [
        Slot(code: 'S', doctorId: d <= 5 ? 'doc-a' : null)
      ];
    }
    final month = MonthSchedule(
      year: 2027,
      month: 1,
      days: days,
      report: GenerationReport(
        required: 5,
        filled: 5,
        notes: const [],
        targets: const {'doc-a': 5},
        capacity: 5,
        baseRequirement: 5,
        requirement: 5,
      ),
      seed: 1,
      solverVersion: 'test',
    );
    final check = Validator(supervision).run(month);
    final texts = [
      for (final rule in check.rules)
        for (final b in rule.breaches) b.detail
    ].join(' | ');
    expect(texts, contains('0 hours in the month'),
        reason: 'five supervision posts give no hours at all, so the floor of '
            'forty is missed by every hour of it');
  });

  test('rule 13 - a draft does not export, does not carry, and approval locks',
      () {
    // The three gates the rule names, measured on the same month twice: as the
    // engine leaves it, and with an approval on it.
    //
    // The changes that make this fail: canExport answering true for a draft,
    // the year's ledger counting a draft, or the repair path editing an
    // approved month.
    final config = _department();
    final draft = RosterEngine(config, seed: 202701).generate(2027, 1);
    final approved = draft.copyWith(
        state: MonthState.approved,
        approvedBy: 'Dr Head',
        approvedAt: '2026-12-26T18:00:00+03:00');

    expect(draft.state, MonthState.draft);
    expect(draft.canExport, isFalse, reason: 'a draft does not export');
    expect(approved.canExport, isTrue, reason: 'an approved month exports');

    final fromDraft = const YearLedger(year: 2027).add(config, draft);
    expect(fromDraft.doctors, isEmpty, reason: 'a draft does not carry');
    expect(fromDraft.refused.map((r) => r.reason), contains('not approved'));

    final fromApproved = const YearLedger(year: 2027).add(config, approved);
    expect(fromApproved.doctors.length, config.doctors.length);
    expect(fromApproved.of('doc-a').nights, greaterThan(0),
        reason: 'only the approved month moves the year');

    expect(repairToNumbers(config, draft).refused, isFalse,
        reason: 'a draft is editable');
    final locked = repairToNumbers(config, approved);
    expect(locked.refused, isTrue, reason: 'an approved month is locked');
    expect(locked.notes.map((n) => n.code), contains('repairLocked'));
  });
}
