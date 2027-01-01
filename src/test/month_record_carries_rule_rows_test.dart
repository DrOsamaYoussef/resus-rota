import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/validation/validator.dart';

import '../tool/make_one_breach.dart' as fixture;

/// Main, 1 January 2027: the rules were computed on every save and the result
/// went nowhere. A stored month said what the generator believed and never what
/// the validator measured, so nobody opening a month could see which rules ran,
/// how many times, or what fired.
///
/// The fix is serialization and nothing else: no rule is added, no threshold is
/// moved. These tests hold it to that - the row set is exactly the validator's
/// own, in its own order, with the breach it reported.

/// The fixture's own department, so the test and the shipped file cannot
/// drift apart.
DepartmentConfig _config() => fixture.config(17);

/// The stamp the store and the fixture tool both apply before a month is
/// written. Kept in one place here so a test cannot pass on a different one.
MonthSchedule _stamped(MonthSchedule month, DepartmentConfig config) =>
    month.copyWith(
      report: month.report.withRuleRows(
          [for (final r in Validator(config).run(month).rules) r.toJson()]),
    );

void main() {
  test('a generated month carries one row per rule the validator reports',
      () {
    final config = _config();
    final generated = RosterEngine(config, seed: 202701).generate(2027, 1);
    final verdict = Validator(config).run(generated);
    final month = _stamped(generated, config);

    final json = month.toJson();
    final report = (json['report'] as Map).cast<String, dynamic>();
    final rows = (report['rules'] as List).cast<Map>();

    expect(rows.length, verdict.rules.length,
        reason: 'the record must carry the validator\'s own row set, '
            'not a filtered or padded copy of it');
    expect([for (final r in rows) r['rule']],
        [for (final r in verdict.rules) r.rule],
        reason: 'same rules, same order');
    expect([for (final r in rows) r['kind']],
        [for (final r in verdict.rules) r.kind.name]);
    expect([for (final r in rows) r['evaluated']],
        [for (final r in verdict.rules) r.evaluated]);
  });

  test('a rule that fired carries its breach in the record', () {
    final config = _config();
    final generated = RosterEngine(config, seed: 202701).generate(2027, 1);
    final verdict = Validator(config).run(generated);
    final month = _stamped(generated, config);
    final fired = verdict.rules.where((r) => r.breaches.isNotEmpty).toList();
    expect(fired, isNotEmpty,
        reason: 'this fixture is the one-breach month; if nothing fires the '
            'test proves nothing about breaches');

    final rows = ((month.toJson()['report'] as Map)['rules'] as List).cast<Map>();
    for (final rule in fired) {
      final row = rows.firstWhere((r) => r['rule'] == rule.rule);
      final breaches = (row['breaches'] as List).cast<Map>();
      expect(breaches.length, rule.breaches.length);
      expect(breaches.first['detail'], rule.breaches.first.detail);
    }
  });

  test('the rows survive the round trip through JSON and through a recount',
      () {
    final config = _config();
    final month = RosterEngine(config, seed: 202701).generate(2027, 1);
    final verdict = Validator(config).run(month);
    final stamped = _stamped(month, config);

    final json = jsonDecode(jsonEncode(stamped.toJson())) as Map;
    final back = MonthSchedule.fromJson(json.cast<String, dynamic>());
    expect(back.report.rules.length, verdict.rules.length);

    // The numbers are recounted on several paths; a recount that drops the rows
    // would put the record back where it started.
    final recounted = recountMonth(config, back);
    expect(recounted.report.rules.length, verdict.rules.length,
        reason: 'a recount must carry the rows, not clear them');
  });

  test('the store stamps the rows when it saves a month', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    final config = _config();
    await store.saveDepartment(config);
    final month = RosterEngine(config, seed: 202701).generate(2027, 1);
    expect(month.report.rules, isEmpty,
        reason: 'the engine builds the month; the store is what records the '
            'check on it, so an unstamped month is the input here');

    await store.saveMonth(config.id, month);

    final saved = store.monthForDepartment(config.id, 2027, 1);
    expect(saved, isNotNull);
    expect(saved!.report.rules.length, Validator(config).run(month).rules.length,
        reason: 'every rule the validator reports is on the saved month');
    expect(saved.report.rules.any((r) => r['kind'] == 'hard'), isTrue);
    expect(saved.report.rules.any((r) => r['kind'] == 'notImplemented'), isTrue,
        reason: 'a rule that was not implemented is stated, not dropped: the '
            'record must not look covered where nothing ran');
  });
}
