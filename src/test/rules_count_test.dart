import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/build_stamp.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/validation/validator.dart';

/// The three places the rule count lives have to agree.
///
/// The document says 72, the shipped text carries 72, the stamp says 72, and
/// the validator must walk 72. On 21 December the first three were moved to 72
/// and the fourth was not: the report stopped at rule 71 and rule 72 appeared
/// nowhere in it - not as implemented, not as missing - while the asset in the
/// same build said there were seventy-two. Nothing caught it, because the stamp
/// tool compares the document against the asset and never looks at the
/// validator. This test is the missing comparison.

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-ed',
      name: 'ED',
      hospital: 'Example Hospital',
      coverage: {1: ['A']},
      shiftCodes: [ShiftCode(code: 'A', startMin: 420, endMin: 900)],
      doctors: [Doctor(id: 'd1', name: 'Dr One', targetShifts: 1)],
    );

void main() {
  test('the shipped rules text carries the rule count the stamp declares', () {
    final file = File(BuildStamp.rulesAsset);
    expect(file.existsSync(), isTrue,
        reason: 'the stamp names ${BuildStamp.rulesAsset} and it must ship');
    final text = file.readAsStringSync();
    // A rule heading is ASCII digits, a full stop and a space. The section-2
    // heading "2. Engine and verification mechanism" has the same shape and is
    // not a rule, so a number seen twice is not counted twice.
    final seen = <int>{};
    for (final line in text.split('\n')) {
      final match = RegExp(r'^([0-9]{1,2})\. ').firstMatch(line.trim());
      if (match == null) continue;
      if (line.startsWith('2. Engine and verification mechanism')) continue;
      seen.add(int.parse(match.group(1)!));
    }
    expect(seen.length, BuildStamp.ruleCount,
        reason: 'the text carries ${seen.length} rules, the stamp says '
            '${BuildStamp.ruleCount}');
  });

  test('the validator reports every rule the stamp names, with no gap', () {
    final report = Validator(_department()).run(MonthSchedule(
      year: 2027,
      month: 1,
      days: const {'2027-01-01': <Slot>[]},
      report: const GenerationReport(required: 0, filled: 0),
    ));
    final numbers = [for (final r in report.rules) r.rule];
    expect(numbers, isNotEmpty);
    expect(numbers.toSet().length, numbers.length,
        reason: 'a rule reported twice is a rule counted twice');
    expect(numbers.first, 1);
    expect(numbers.last, BuildStamp.ruleCount,
        reason: 'the report must reach the last rule the stamp names');
    expect(numbers.length, BuildStamp.ruleCount,
        reason: 'every rule from 1 to ${BuildStamp.ruleCount} appears exactly '
            'once, implemented or not');
  });

  test('every rule carries its own title, never the fallback', () {
    final report = Validator(_department()).run(MonthSchedule(
      year: 2027,
      month: 1,
      days: const {'2027-01-01': <Slot>[]},
      report: const GenerationReport(required: 0, filled: 0),
    ));
    for (final result in report.rules) {
      expect(result.title, isNot('rule ${result.rule}'),
          reason: 'rule ${result.rule} has no title of its own');
      expect(result.title.trim(), isNotEmpty);
    }
  });
}
