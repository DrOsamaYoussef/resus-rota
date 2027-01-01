import 'dart:convert';
import 'dart:io';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/validation/validator.dart';

/// Builds the Arabic check fixture: a department whose id starts with
/// `example-`, and a month the engine solved on which exactly one rule reports
/// exactly one breach.
///
/// The month is the engine's own and the breach is one setting: the ceiling on
/// days off in a row. The tool scans the ceiling, and the validator - not this
/// file - says which ceiling costs exactly one rule, one breach.
DepartmentConfig config(int offCeiling) => DepartmentConfig.fromJson({
      'id': 'example-one-breach',
      'name': 'Emergency Department',
      'hospital': 'Example Hospital',
      'headName': 'Dr. Salma Al-Rashid',
      'headTitle': 'Head of Department',
      'weekendDays': [5, 6],
      'coverage': {for (var d = 1; d <= 7; d++) '$d': ['A']},
      'shiftCodes': [
        {'code': 'A', 'label': 'Morning', 'start': '07:00', 'end': '15:00', 'distributable': true},
      ],
      'rules': {
        'maxConsecutiveShifts': 10,
        'maxConsecutiveNights': 2,
        'minRestHours': 11,
        'noBackwardShiftWithoutDayOff': true,
        'targetTolerance': 0,
        'blockTarget': 0,
        'maxDaysOffInRow': offCeiling,
      },
      'doctors': [
        for (final d in [
          ('d1', 'Dr. Layla Haddad', 9),
          ('d2', 'Dr. Fadi Qasim', 8),
          ('d3', 'Dr. Rana Habib', 8),
          ('d4', 'Dr. Samir Khoury', 6),
        ])
          {
            'id': d.$1,
            'name': d.$2,
            'role': 'Consultant',
            'targetShifts': d.$3,
            'allowedCodes': ['A'],
            'preferredCodes': ['A'],
            'worksWeekends': true,
            'pins': <Map<String, dynamic>>[],
          }
      ],
    });

void main() {
  final base = config(40);
  final schedule = RosterEngine(base, seed: 202701).generate(2027, 1);
  final clean = Validator(base).run(schedule);
  final cleanFailing = clean.rules.where((r) => r.breaches.isNotEmpty).toList();
  stdout.writeln('clean month: failing rules ${cleanFailing.length} '
      '(${cleanFailing.map((r) => r.rule).join(",")})');
  for (final r in cleanFailing) {
    stdout.writeln('   rule ${r.rule}: ${r.breaches.map((b) => b.detail).join(" | ")}');
  }

  for (var ceiling = 8; ceiling <= 26; ceiling++) {
    final c = config(ceiling);
    final month = RosterEngine(c, seed: 202701).generate(2027, 1);
    final rep = Validator(c).run(month);
    final fail = rep.rules.where((r) => r.breaches.isNotEmpty).toList();
    final total = fail.fold<int>(0, (a, x) => a + x.breaches.length);
    stdout.writeln('built with ceiling $ceiling: rules ${fail.length} '
        '(${fail.map((x) => x.rule).join(",")}) breaches $total '
        '${fail.expand((x) => x.breaches).map((b) => '${b.doctor ?? "-"}: ${b.detail}').join(" | ")}');
    if (fail.length == 1 && total == 1) {
      // The month carries the check that was run on it: one row per rule the
      // validator reports, with the breach it found. Written here because this
      // tool writes the month straight to a file, without the store that stamps
      // every saved month the same way.
      final monthJson = month.toJson();
      (monthJson['report'] as Map)['rules'] = [
        for (final r in rep.rules) r.toJson()
      ];
      final out = {
        'departments': [c.toJson()],
        'months': {'example-one-breach|2027-01': monthJson},
        'active': 'example-one-breach',
      };
      File('assets/fixtures/one_breach.json')
          .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(out));
      stdout.writeln('WROTE assets/fixtures/one_breach.json  ceiling $ceiling');
      return;
    }
  }
  stdout.writeln('no ceiling gave exactly one rule with one breach');
}
