// Rule 33 stage 4, and rule 36: every axis carries its number, and an axis whose
// doctors are further apart than the tolerance is a line.
//
// The committee's table: «٤.١ محور من غير رقم انحراف = فشل | أربع محاور: العدد،
// النوع، الويكند والأعياد، الليالي» and «٤.٢ انحراف فوق السماحية من غير سطر =
// فشل». The four axes are the count, each kind of shift, the weekend and holiday
// days, and the nights.
//
// The fixture is the case the clause exists for: two doctors whose allowed codes
// do not overlap - one may only work the night, the other only the day - so the
// month cannot balance the kinds of shift however it is drawn. The deviation is
// real, and the month has to say so instead of reporting a clean sheet.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _splitCodes() => DepartmentConfig(
      id: 'dept-split',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: const {
        1: ['A'],
        2: ['A'],
        3: ['A'],
        4: ['A'],
        5: ['C'],
        6: ['C'],
        7: ['C'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'C', startMin: 23 * 60, endMin: 7 * 60, night: true),
      ],
      doctors: const [
        Doctor(
            id: 'doc-alpha',
            name: 'Dr Alpha',
            targetShifts: 14,
            allowedCodes: ['C']),
        Doctor(
            id: 'doc-beta',
            name: 'Dr Beta',
            targetShifts: 14,
            allowedCodes: ['A']),
      ],
    );

DepartmentConfig _balanced() => DepartmentConfig(
      id: 'dept-bal',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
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
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, night: true),
      ],
      doctors: const [
        Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 14),
        Doctor(id: 'doc-beta', name: 'Dr Beta', targetShifts: 14),
        Doctor(id: 'doc-gamma', name: 'Dr Gamma', targetShifts: 14),
      ],
    );

void main() {
  test('4.2 an axis above the tolerance is a line, with both doctors and the gap',
      () {
    final config = _splitCodes();
    final s = RosterEngine(config, seed: 202702).generate(2027, 2);
    final lines =
        s.report.notes.where((n) => n.code == 'axisDeviation').toList();

    expect(lines, isNotEmpty,
        reason: 'two doctors who cannot work each other\'s codes are further '
            'apart than the tolerance, and the month must say it');

    // Measured on this fixture, every axis the split touches, with its gap:
    final axes = {
      for (final n in lines) n.params['axis'] as String: n.params['gap']
    };
    expect(axes, {
      'code:A': 14,
      'code:C': 12,
      'nights': 12,
      'total': 2,
      'weekends': 8,
    }, reason: 'the month names each axis it could not hold within S41');
    final nights = lines.firstWhere((n) => n.params['axis'] == 'nights');
    expect(nights.params['gap'], greaterThan(config.rules.fairnessTolerance));
    expect(nights.params['high'], 'doc-alpha');
    expect(nights.params['low'], 'doc-beta');
    expect(nights.params['tolerance'], config.rules.fairnessTolerance);
    for (final line in lines) {
      expect(line.params['high'], isNotNull,
          reason: 'a deviation with no doctor named is a number, not a line');
      expect(line.params['low'], isNotNull);
      expect(line.params['gap'], isNotNull);
    }
  });

  test('4.2 a month inside the tolerance carries no such line', () {
    final config = _balanced();
    final s = RosterEngine(config, seed: 202702).generate(2027, 2);
    final lines =
        s.report.notes.where((n) => n.code == 'axisDeviation').toList();
    expect(lines, isEmpty,
        reason: 'every axis of this month is within S41, so nothing is said');
  });
}
