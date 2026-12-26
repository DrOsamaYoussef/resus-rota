// Setting S41, `fairness_tolerance`: the rules document makes it a setting in
// AR16 - "the tolerance in rules 36 and 33 item 5, now a setting instead of the
// number one" - with 1 as its default. Until this test the code read no such
// setting at all: the engine scored a spread and the rule-36 test asserted the
// number one, so a department that changed the setting changed nothing.
//
// Rule 45 puts fairness last in the hard set, so the tolerance may not take a
// post from the cover: it filters a doctor only while someone else can take the
// post, and rule 33 item 5 asks for the difference that survives to be shown in
// the check with its reason.
import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department({required int tolerance}) => DepartmentConfig(
      id: 'dept-tolerance',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: const {
        1: ['A', 'C', 'A*', 'B*'],
        2: ['A', 'C', 'A*', 'B*'],
        3: ['A', 'C', 'A*', 'B*'],
        4: ['A', 'C', 'A*', 'B*'],
        5: ['A', 'C', 'A*', 'B*'],
        6: ['A', 'C', 'A*', 'B*'],
        7: ['B', 'C', 'A', 'A', 'B*'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, distributable: true),
        ShiftCode(code: 'C', startMin: 23 * 60, endMin: 7 * 60, distributable: true),
        ShiftCode(code: 'A*', startMin: 11 * 60, endMin: 19 * 60, distributable: true),
        ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, distributable: true),
        ShiftCode(code: 'B', startMin: 15 * 60, endMin: 23 * 60, distributable: true),
      ],
      rules: DeptRules(fairnessTolerance: tolerance),
      doctors: [
        for (var i = 1; i <= 8; i++)
          Doctor(
            id: 'doc-$i',
            name: 'Dr $i',
            targetShifts: 18,
            worksWeekends: true,
          ),
      ],
    );

/// The surplus posts per day, counted off the finished table: a day's posts
/// beyond the first of each code the coverage rule asks for.
Map<String, int> _surplusPerDay(DepartmentConfig config, MonthSchedule s) {
  final out = <String, int>{};
  for (final entry in s.days.entries) {
    final demand = <String, int>{};
    for (final code in config.postsFor(DateTime.parse(entry.key))) {
      demand[code] = (demand[code] ?? 0) + 1;
    }
    final seen = <String, int>{};
    var extra = 0;
    for (final slot in entry.value) {
      final left = (demand[slot.code] ?? 0) - (seen[slot.code] ?? 0);
      if (left > 0) {
        seen[slot.code] = (seen[slot.code] ?? 0) + 1;
      } else {
        extra++;
      }
    }
    out[entry.key] = extra;
  }
  return out;
}

void main() {
  test('the tolerance is read: zero spread allowed, and a wider one', () {
    final tight = _department(tolerance: 0);
    final loose = _department(tolerance: 3);
    final tightMonth = RosterEngine(tight, seed: 202701).generate(2027, 1);
    final looseMonth = RosterEngine(loose, seed: 202701).generate(2027, 1);

    final tightSpread = _surplusPerDay(tight, tightMonth);
    final looseSpread = _surplusPerDay(loose, looseMonth);
    final tightRange = tightSpread.values.reduce((a, b) => a > b ? a : b) -
        tightSpread.values.reduce((a, b) => a < b ? a : b);
    final looseRange = looseSpread.values.reduce((a, b) => a > b ? a : b) -
        looseSpread.values.reduce((a, b) => a < b ? a : b);

    // The numbers, printed whether this passes or fails: a test that speaks
    // only when it fails cannot answer "what did the setting do".
    print('tolerance 0: surplus carried ${tightMonth.report.surplus}, '
        'placed ${tightMonth.report.surplusPlaced}, '
        'unplaced ${tightMonth.report.surplusUnplaced}, day spread $tightRange');
    print('tolerance 3: surplus carried ${looseMonth.report.surplus}, '
        'placed ${looseMonth.report.surplusPlaced}, '
        'unplaced ${looseMonth.report.surplusUnplaced}, day spread $looseRange');

    // The tolerance is a ceiling on the spread of the surplus across the days
    // (rule 33 item 5), and both months keep to their own ceiling.
    expect(tightRange, lessThanOrEqualTo(0));
    expect(looseRange, lessThanOrEqualTo(3));

    // And the setting changes the month: a department that allows no spread
    // carries fewer of the posts its numbers paid for than one that allows
    // three, and the difference is reported rather than hidden.
    expect(looseMonth.report.surplusPlaced,
        greaterThan(tightMonth.report.surplusPlaced));
    // A department that allows no spread cannot place the posts its numbers
    // paid for, and the report carries them as unplaced rather than spending
    // the cover or the numbers to place them (rule 45: fairness comes last).
    expect(tightMonth.report.surplus, greaterThan(0));
    expect(tightMonth.report.surplusUnplaced, greaterThan(0));
  });

  test('the default is one, and it is the same number the document names', () {
    expect(const DeptRules().fairnessTolerance, 1);
    final config = _department(tolerance: 1);
    final back = DepartmentConfig.fromJson(config.toJson());
    expect(back.rules.fairnessTolerance, 1);
  });
}
