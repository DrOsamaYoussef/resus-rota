// His department's shape, as a fixture, for rule 36.
//
// Asked for on 27 December after the allowed-set fixture turned out to be
// over-constrained: eight doctors, Sunday covered A·A·B·B*·C with no A*, two
// doctors on eight shifts whose codes are restricted (one of them on A or A*
// only), and the rest on 17-18.
//
// This file MEASURES. It does not assert that the month is clean, because on the
// build of 27 December it is not, and a test that asserted cleanliness would
// either be red for ever or be silenced. What it holds is the shape of the
// fixture and the honest record of what the engine does with it: every count is
// printed, so the number in the report can be checked against a run.
//
// The rule's own verdict lives in the corpus gate (`tool/rule_corpus.dart`),
// which reads the same month and reports this department as dirty or clean.

import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

/// Eight doctors, the department's own shape: the two on eight shifts are
/// restricted to the codes they actually work, and one of them is on A or A*
/// only - which is the case that made the rule impossible to satisfy across
/// everybody.
DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-real-shape',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {
        // Sunday: A, A, B, B*, C - no A*.
        7: ['A', 'A', 'B', 'B*', 'C'],
        1: ['A', 'A*', 'B*', 'C'],
        2: ['A', 'A*', 'B*', 'C'],
        3: ['A', 'A*', 'B*', 'C'],
        4: ['A', 'A*', 'B*', 'C'],
        5: ['A', 'A*', 'B*', 'C'],
        6: ['A', 'A*', 'B*', 'C'],
      },
      shiftCodes: [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, label: 'Morning'),
        ShiftCode(code: 'A*', startMin: 11 * 60, endMin: 19 * 60, label: 'Late'),
        ShiftCode(code: 'B', startMin: 15 * 60, endMin: 23 * 60, label: 'Afternoon'),
        ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, label: 'Evening'),
        ShiftCode(code: 'C', startMin: 23 * 60, endMin: 7 * 60, label: 'Night'),
      ],
      doctors: [
        // Eight shifts, A or A* only: the case his decision was about.
        Doctor(id: 'd1', name: 'Dr Alpha', targetShifts: 8, allowedCodes: ['A', 'A*']),
        // Eight shifts, restricted too, but to the other side of the day.
        Doctor(id: 'd2', name: 'Dr Beta', targetShifts: 8, allowedCodes: ['B', 'B*', 'C']),
        Doctor(id: 'd3', name: 'Dr One', targetShifts: 19),
        Doctor(id: 'd4', name: 'Dr Two', targetShifts: 19),
        Doctor(id: 'd5', name: 'Dr Three', targetShifts: 19),
        Doctor(id: 'd6', name: 'Dr Four', targetShifts: 19),
        Doctor(id: 'd7', name: 'Dr Five', targetShifts: 18),
        Doctor(id: 'd8', name: 'Dr Six', targetShifts: 18),
      ],
    );

void main() {
  test('the department\'s own shape: what rule 36 does with it today', () {
    final config = _department();
    final month = RosterEngine(config, seed: 202612).generate(2026, 12);

    final counts = <String, Map<String, int>>{
      for (final d in config.doctors) d.id: <String, int>{},
    };
    for (final slots in month.days.values) {
      for (final slot in slots) {
        final id = slot.doctorId;
        if (id == null) continue;
        final per = counts[id];
        if (per == null) continue;
        per[slot.code] = (per[slot.code] ?? 0) + 1;
      }
    }

    final tolerance = config.rules.fairnessTolerance;
    // ignore: avoid_print
    print('REAL SHAPE tolerance=$tolerance');
    for (final entry in counts.entries) {
      final total = entry.value.values.fold<int>(0, (a, b) => a + b);
      // ignore: avoid_print
      print('REAL SHAPE ${entry.key}: ${entry.value} total=$total');
    }
    // Each code, measured over the doctors allowed it - the definition he gave
    // on 26 December at 15:54.
    for (final code in config.shiftCodes) {
      final allowed = [
        for (final d in config.doctors)
          if (d.allowedCodes.isEmpty || d.allowedCodes.contains(code.code)) d.id
      ];
      if (allowed.length < 2) continue;
      var high = -1, low = 1 << 30;
      for (final id in allowed) {
        final value = counts[id]?[code.code] ?? 0;
        if (value > high) high = value;
        if (value < low) low = value;
      }
      final spread = high - low;
      // ignore: avoid_print
      print('REAL SHAPE code ${code.code}: allowed=${allowed.length} '
          'spread=$spread ${spread > tolerance ? "OVER" : "ok"}');
    }

    // The two readings of the rule, both measured and neither chosen:
    //   absolute - each doctor's count of the code, compared as counts (above);
    //   share    - each doctor's count against the share his own number earns
    //              him, so the doctor on eight shifts is compared with the one
    //              on eighteen in proportion and not in posts.
    for (final code in config.shiftCodes) {
      final allowed = config.doctors
          .where((d) => d.allowedCodes.isEmpty || d.allowedCodes.contains(code.code))
          .toList();
      if (allowed.length < 2) continue;
      final posts =
          allowed.fold<int>(0, (a, d) => a + (counts[d.id]?[code.code] ?? 0));
      final allowedNumbers = allowed.fold<int>(0, (a, d) => a + d.targetShifts);
      var worst = 0.0;
      for (final d in allowed) {
        final share = allowedNumbers == 0 ? 0.0 : d.targetShifts / allowedNumbers;
        final expected = posts * share;
        final actual = (counts[d.id]?[code.code] ?? 0).toDouble();
        final off = (actual - expected).abs();
        if (off > worst) worst = off;
      }
      // ignore: avoid_print
      print('REAL SHAPE share ${code.code}: posts=$posts '
          'worstOff=${worst.toStringAsFixed(2)} '
          '${worst > tolerance ? "OVER" : "ok"}');
    }
  });
}
