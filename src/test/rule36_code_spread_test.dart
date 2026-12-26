import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/validation/validator.dart';

/// Rule 36, second clause: "the counts of each code are balanced across doctors
/// within the window the panel sets".
///
/// The clause is per code, not on the total, and the difference is the whole
/// point of the test: a month can be level on every doctor's number and still
/// hand one doctor eight mornings and another six. Measured on this fixture
/// before the spread pass existed: A ran 6..9 and B 5..8 - a spread of three
/// against a window of one - while every doctor held exactly fourteen.
///
/// November 2026, the weekend on Friday (the department's own choice, rule 4):
/// twenty-six days carry two posts and four Fridays carry one, so the cover is
/// 56 against four doctors at fourteen - no surplus, no shortfall, and nothing
/// for the numbers clause to hide behind.
DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-spread',
      name: 'Spread',
      hospital: 'Test',
      weekendDays: [5],
      coverage: {
        1: ['A', 'B'],
        2: ['A', 'B'],
        3: ['A', 'B'],
        4: ['A', 'B'],
        5: ['A'],
        6: ['A', 'B'],
        7: ['A', 'B'],
      },
      shiftCodes: [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'B', startMin: 19 * 60, endMin: 3 * 60),
      ],
      doctors: [
        Doctor(id: 'd1', name: 'Dr Alpha', targetShifts: 14),
        Doctor(id: 'd2', name: 'Dr Beta', targetShifts: 14),
        Doctor(id: 'd3', name: 'Dr Gamma', targetShifts: 14),
        Doctor(id: 'd4', name: 'Dr Delta', targetShifts: 14),
      ],
    );

Map<String, int> _perCode(MonthSchedule schedule, String code) {
  final counts = <String, int>{};
  for (final slots in schedule.days.values) {
    for (final slot in slots) {
      if (slot.code != code) continue;
      final id = slot.doctorId;
      if (id == null) continue;
      counts[id] = (counts[id] ?? 0) + 1;
    }
  }
  return counts;
}

void main() {
  test('every code is balanced within the window, not just the totals', () {
    final config = _department();
    final schedule = RosterEngine(config, seed: 202611).generate(2026, 11);

    // The premise first: the numbers are right, so a spread below is a spread
    // and not a month that paid for it out of somebody's count.
    for (final doctor in config.doctors) {
      expect(schedule.report.perDoctor[doctor.id], 14,
          reason: '${doctor.name} is not on his number');
    }
    var open = 0;
    for (final slots in schedule.days.values) {
      for (final slot in slots) {
        if (slot.doctorId == null) open++;
      }
    }
    expect(open, 0, reason: 'the cover is 56 and the numbers reach it');

    final window = config.rules.fairnessTolerance;
    for (final code in ['A', 'B']) {
      final counts = _perCode(schedule, code);
      final values = [for (final d in config.doctors) counts[d.id] ?? 0];
      final most = values.reduce((a, b) => a > b ? a : b);
      final fewest = values.reduce((a, b) => a < b ? a : b);
      expect(most - fewest, lessThanOrEqualTo(window),
          reason: 'code $code runs from $fewest to $most, spread '
              '${most - fewest}, the window is $window');
    }
  });

  test('the validator reads the same clause off the month', () {
    final config = _department();
    final schedule = RosterEngine(config, seed: 202611).generate(2026, 11);
    final report = Validator(config).run(schedule);
    final rule = report.rules.firstWhere((r) => r.rule == 36);
    expect(
        rule.breaches
            .where((b) => b.key == 'codeSpreadOverTolerance')
            .toList(),
        isEmpty,
        reason: 'a month inside the window is not reported for it');
  });
}
