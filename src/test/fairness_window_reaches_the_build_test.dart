import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

/// Rule 36's second clause: "the counts of each code are balanced across
/// doctors within the window the panel sets".
///
/// That window is setting `fairnessWindow`. It was stored, shown in the panel
/// and read by nothing: the per-code gates in the balance pass compared against
/// `fairnessTolerance` instead, so a head who moved the window changed no
/// build. A control that promises a change and makes none is the defect this
/// test holds shut: same department, same month, same seed, two windows, and
/// the per-doctor per-code counts have to come out different.
void main() {
  DepartmentConfig department(int window) => DepartmentConfig(
        id: 'dept-window',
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
          for (var i = 1; i <= 8; i++)
            Doctor(id: 'doc-$i', name: 'Dr $i', targetShifts: 14),
        ],
        rules: DeptRules(fairnessWindow: window),
      );

  Map<String, Map<String, int>> countsByDoctor(MonthSchedule month) {
    final out = <String, Map<String, int>>{};
    for (final entry in month.days.entries) {
      for (final slot in entry.value) {
        final id = slot.doctorId;
        if (id == null) continue;
        out.putIfAbsent(id, () => <String, int>{});
        out[id]![slot.code] = (out[id]![slot.code] ?? 0) + 1;
      }
    }
    return out;
  }

  test('changing the window changes the distribution', () {
    final zero = countsByDoctor(
        RosterEngine(department(0), seed: 2301).generate(2026, 12));
    final three = countsByDoctor(
        RosterEngine(department(3), seed: 2301).generate(2026, 12));

    expect(zero.keys.toSet(), three.keys.toSet(),
        reason: 'the same doctors work both months');
    expect(zero.toString(), isNot(three.toString()),
        reason: 'fairnessWindow 0 and 3 must not build the same month');
  });
}
