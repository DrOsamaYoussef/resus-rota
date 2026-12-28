import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

/// Rule 36's first clause when the numbers ask for more than the cover has.
///
/// Root cause: the fill gives a doctor his number until the posts run out, so
/// with six doctors owed 18 against a cover of 62 the month came out 12, 11, 9,
/// 12, 9, 9 - a spread of three. Nothing balanced the count of shifts a doctor
/// actually works: the per-code pass balances the codes and the weekend pass
/// balances weekend days, and neither looks at totals. 62 posts over six doctors
/// is ten or eleven each, a spread of one, so the spread was a distribution
/// defect and not a limit of the arithmetic.
///
/// Affected: every month whose numbers exceed its cover - which is the normal
/// shape of a department that has set 18-shift numbers against two posts a day.
void main() {
  DepartmentConfig department() => DepartmentConfig(
        id: 'dept-totals',
        name: 'Emergency Department',
        hospital: 'Example Hospital',
        headName: 'Dr Head',
        weekendDays: const [6, 7],
        coverage: <int, List<String>>{
          for (var d = 1; d <= 7; d++) d: const ['A', 'N'],
        },
        shiftCodes: const [
          ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
          ShiftCode(code: 'N', startMin: 20 * 60, endMin: 8 * 60, label: 'Night'),
        ],
        doctors: [
          for (var i = 1; i <= 6; i++)
            Doctor(id: 'doc-$i', name: 'Dr $i', targetShifts: 18),
        ],
        rules: const DeptRules(
            maxConsecutiveShifts: 5, fairnessTolerance: 1, fairnessWindow: 1),
      );

  test('totals and every code are within one of each other', () {
    final config = department();
    final month = RosterEngine(config, seed: 202702).generate(2026, 12);
    final per = <String, Map<String, int>>{};
    for (final entry in month.days.entries) {
      for (final slot in entry.value) {
        final id = slot.doctorId;
        if (id == null) continue;
        per.putIfAbsent(id, () => <String, int>{});
        per[id]![slot.code] = (per[id]![slot.code] ?? 0) + 1;
      }
    }

    final totals = <int>[
      for (final doctor in config.doctors)
        per[doctor.id]!.values.fold<int>(0, (a, b) => a + b)
    ]..sort();
    // The numbers are rule 33's, not this rule's: since the surplus is placed,
    // the month is 108 posts and every doctor works exactly his number. Before
    // that it was 62 posts over six doctors, ten or eleven each, and these two
    // expectations said 10 and 11. Rule 36 itself asks for the equal count -
    // "Every doctor works exactly n(d) shifts" - so the spread is what this
    // test is about, and it is 0 here.
    expect(totals.first, 18);
    expect(totals.last, 18);
    expect(totals.last - totals.first, lessThanOrEqualTo(1),
        reason: '108 posts over six doctors at eighteen each: $totals');

    for (final code in ['A', 'N']) {
      final counts = <int>[
        for (final doctor in config.doctors) per[doctor.id]?[code] ?? 0
      ]..sort();
      expect(counts.last - counts.first, lessThanOrEqualTo(1),
          reason: 'code $code: $counts');
    }
  });
}
