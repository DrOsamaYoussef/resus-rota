// Rules 4, 9 and 11, each with a test that names it.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/validation/validator.dart';

const _a = ShiftCode(code: 'A', startMin: 420, endMin: 900);
const _b = ShiftCode(code: 'B*', startMin: 1140, endMin: 180);

DepartmentConfig _department({
  List<Doctor>? doctors,
  int maxConsecutive = 6,
  Map<int, List<String>>? coverage,
}) =>
    DepartmentConfig(
      id: 'dept-ed',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
      weekendDays: const [5, 6],
      coverage: coverage ?? const {1: ['A'], 2: ['A'], 3: ['A'], 4: ['A']},
      shiftCodes: const [_a, _b],
      rules: DeptRules(maxConsecutiveShifts: maxConsecutive),
      doctors: doctors ??
          const [
            Doctor(id: 'doc-a', name: 'Dr Alpha', targetShifts: 8),
            Doctor(id: 'doc-b', name: 'Dr Beta', targetShifts: 8),
          ],
    );

int _longestRun(MonthSchedule month, String doctorId) {
  var best = 0;
  var run = 0;
  for (final key in month.orderedDates) {
    final works = (month.days[key] ?? const <Slot>[])
        .any((s) => s.doctorId == doctorId);
    run = works ? run + 1 : 0;
    if (run > best) best = run;
  }
  return best;
}

void main() {
  test('rule 4 - every number that decides where a shift lands is the panel\'s',
      () {
    // Two halves, because the rule has two: each number is shown as a default,
    // and each decides where a shift lands.
    //
    // First the default: a department built without a consecutive limit still
    // carries one, and it is the number the panel shows.
    //
    // Then the deciding: one doctor, one post every day, ten shifts to place.
    // The limit is the only thing that changes between the three months, and
    // the longest run follows it - two, four, six. A month that ignored the
    // setting would give the same run all three times.
    //
    // The changes that make this fail: a default of zero or none for the
    // limit, or an engine that reads its own constant instead of the
    // department's number.
    const defaults = DeptRules();
    expect(defaults.maxConsecutiveShifts, 5,
        reason: 'the panel shows a default before the head changes it');
    expect(defaults.maxConsecutiveNights, 4);

    final everyDay = {for (var w = 1; w <= 7; w++) w: ['A']};
    final runs = <int>[];
    for (final limit in [2, 4, 6]) {
      final config = DepartmentConfig(
        id: 'dept-ed',
        name: 'ED',
        hospital: 'Example Hospital',
        headName: 'Dr Head',
        headTitle: 'Consultant',
        weekendDays: const [5, 6],
        coverage: everyDay,
        shiftCodes: const [_a],
        rules: DeptRules(maxConsecutiveShifts: limit),
        doctors: const [Doctor(id: 'doc-a', name: 'Dr Alpha', targetShifts: 10)],
      );
      final month = RosterEngine(config, seed: 202701).generate(2027, 1);
      expect(month.filled, 10,
          reason: 'the doctor still reaches his number at every limit, so the '
              'run is what changes and not the month\'s size');
      runs.add(_longestRun(month, 'doc-a'));
    }
    expect(runs, [2, 4, 6],
        reason: 'the panel\'s number is what stops the run, so the run is the '
            'number: 2, 4, 6');
  });

  test('rule 9 - the check reads the same numbers the plan used', () {
    // The plan records six for the doctor; the department is edited to nine
    // afterwards. The check must read the plan's six.
    final config = _department();
    final month = RosterEngine(config, seed: 202701).generate(2027, 1);
    final planned = month.terms.numbers;
    expect(planned, isNotEmpty);
    final edited = config.copyWith(doctors: [
      for (final d in config.doctors)
        Doctor(id: d.id, name: d.name, targetShifts: 9),
    ]);
    final byPlan = Validator(config, terms: month.terms).run(month);
    final byEdited = Validator(edited, terms: null).run(month);
    int numberBreaches(ValidationReport r) => r.rules
        .where((x) => x.rule == 23 || x.rule == 30 || x.rule == 58)
        .fold(0, (s, x) => s + x.breaches.length);
    expect(numberBreaches(byPlan), 0,
        reason: 'judged by the numbers it was planned with, the month is at '
            'its numbers');
    expect(numberBreaches(byEdited), greaterThan(0),
        reason: 'judged by numbers edited afterwards it is not, and that is '
            'the difference the rule exists to prevent');
  });

  test('rule 11 - a month that cannot meet its cover is reported short, not '
      'relaxed', () {
    // Two doctors at two shifts each is four; the cover asks for four posts a
    // day over a month. The month must be reported short with the cover it
    // asked for, never quietly given a smaller requirement.
    final config = _department(
      coverage: {for (var d = 1; d <= 7; d++) d: ['A']},
      doctors: const [
        Doctor(id: 'doc-a', name: 'Dr Alpha', targetShifts: 2),
        Doctor(id: 'doc-b', name: 'Dr Beta', targetShifts: 2),
      ],
    );
    final month = RosterEngine(config, seed: 202701).generate(2027, 1);
    expect(month.report.required, month.report.baseRequirement,
        reason: 'the requirement stays the cover; a short month does not '
            'lower it');
    expect(month.filled, lessThan(month.required),
        reason: 'the month is short and says so');
  });
}
