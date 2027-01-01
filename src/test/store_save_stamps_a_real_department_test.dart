import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/validation/validator.dart';

/// Main, 1 January 2027: `store.saveMonth` now runs the validator inside the
/// save, so a validator that throws becomes a month that cannot be saved.
///
/// This is the test for that failure mode, and it deliberately does not use the
/// one-breach fixture: that fixture is one code and four doctors, and a save
/// that only works on it proves nothing about a department a head would type in.
/// The department here has three codes with a night, a weekend, cover that
/// differs by weekday, eight doctors with their own allowed codes, and rules
/// with real numbers.
///
/// What it holds: the save returns, and what comes back is the validator's own
/// 81 rows - not fewer, not reordered - both in the store and after the store's
/// JSON.

DepartmentConfig _department() => DepartmentConfig.fromJson({
      'id': 'example-real-shape',
      'name': 'Emergency Department',
      'hospital': 'Example Hospital',
      'headName': 'Dr. Salma Al-Rashid',
      'headTitle': 'Head of Department',
      'weekendDays': [5, 6],
      'coverage': {
        for (var d = 1; d <= 7; d++) '$d': d <= 4 || d == 7 ? ['A', 'B', 'C'] : ['A', 'B'],
      },
      'shiftCodes': [
        {'code': 'A', 'label': 'Morning', 'start': '07:00', 'end': '15:00', 'distributable': true},
        {'code': 'B', 'label': 'Evening', 'start': '15:00', 'end': '23:00', 'distributable': true},
        {'code': 'C', 'label': 'Night', 'start': '23:00', 'end': '07:00', 'distributable': true},
      ],
      'rules': {
        'maxConsecutiveShifts': 6,
        'maxConsecutiveNights': 2,
        'minRestHours': 11,
        'noBackwardShiftWithoutDayOff': true,
        'targetTolerance': 0,
        'blockTarget': 0,
        'maxDaysOffInRow': 4,
      },
      'doctors': [
        for (final d in [
          ('d1', 'Dr. Salma Al-Rashid', 14, ['A', 'B']),
          ('d2', 'Dr. Layla Haddad', 12, ['A', 'B', 'C']),
          ('d3', 'Dr. Fadi Qasim', 12, ['B', 'C']),
          ('d4', 'Dr. Rana Habib', 12, ['A', 'C']),
          ('d5', 'Dr. Samir Khoury', 12, ['A', 'B']),
          ('d6', 'Dr. Huda Mansour', 10, ['A', 'B', 'C']),
          ('d7', 'Dr. Tarek Aziz', 12, ['B', 'C']),
          ('d8', 'Dr. Nour Fahmy', 10, ['A', 'B']),
        ])
          {
            'id': d.$1,
            'name': d.$2,
            'role': 'Consultant',
            'targetShifts': d.$3,
            'allowedCodes': d.$4,
            'preferredCodes': const <String>[],
            'worksWeekends': true,
            'pins': <Map<String, dynamic>>[],
          }
      ],
    });

void main() {
  test('a real department saves and comes back with every rule row', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    final config = _department();
    await store.saveDepartment(config);

    final month = RosterEngine(config, seed: 202701).generate(2027, 1);
    expect(month.report.rules, isEmpty,
        reason: 'the engine builds the month; the save is what records the '
            'check on it, so the input must be unstamped');

    // The failure mode this test exists for: a validator that throws would
    // take the save with it, and the head would have a month he cannot keep.
    await store.saveMonth(config.id, month);

    final saved = store.monthForDepartment(config.id, 2027, 1);
    expect(saved, isNotNull, reason: 'the save returned and the month is there');

    final expected = Validator(config).run(month).rules;
    expect(expected.length, greaterThan(80),
        reason: 'the validator reports the whole rule set, not a subset');
    expect([for (final r in saved!.report.rules) r['rule']],
        [for (final r in expected) r.rule],
        reason: 'the saved month carries the validator\'s rows, in its order');
    expect(saved.report.rules.any((r) => r['kind'] == 'hard'), isTrue);

    // The store persists JSON, and a row that does not survive its own writer
    // is not a record.
    final back = MonthSchedule.fromJson(
        (jsonDecode(jsonEncode(saved.toJson())) as Map).cast<String, dynamic>());
    expect([for (final r in back.report.rules) r['rule']],
        [for (final r in expected) r.rule]);
  });

  test('a month the check has something to say about still saves', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    final config = _department();
    await store.saveDepartment(config);
    final month = RosterEngine(config, seed: 202701).generate(2027, 1);
    final verdict = Validator(config).run(month);
    final fired = verdict.rules.where((r) => r.breaches.isNotEmpty).toList();

    await store.saveMonth(config.id, month);

    final saved = store.monthForDepartment(config.id, 2027, 1)!;
    for (final rule in fired) {
      final row = saved.report.rules.firstWhere((r) => r['rule'] == rule.rule);
      expect((row['breaches'] as List).length, rule.breaches.length,
          reason: 'a breach on the way in is a breach in the record');
    }
  });
}
