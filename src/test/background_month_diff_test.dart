import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/engine/background.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

/// Diagnostic, not a gate. It names the first keys whose values differ between
/// the month the direct build makes and the month that comes back through the
/// background path, which carries it as JSON. It asserts nothing on purpose: the
/// question is "what changed", and a failing expect would answer "false"
/// instead of a key name.
void main() {
  DepartmentConfig department() => const DepartmentConfig(
        id: 'dept-diff',
        name: 'Emergency Department',
        hospital: 'Example Hospital',
        headName: 'Dr Head',
        weekendDays: [6, 7],
        coverage: {
          1: ['A', 'N'],
          2: ['A', 'N'],
          3: ['A', 'N'],
          4: ['A', 'N'],
          5: ['A', 'N'],
          6: ['A', 'N'],
          7: ['A', 'N'],
        },
        shiftCodes: [
          ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
          ShiftCode(code: 'N', startMin: 20 * 60, endMin: 8 * 60, label: 'Night'),
        ],
        doctors: [
          Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
          Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
          Doctor(id: 'doc-three', name: 'Dr Three', targetShifts: 14),
          Doctor(id: 'doc-four', name: 'Dr Four', targetShifts: 14),
        ],
      );

  String cut(Object? v) {
    final s = v.toString();
    return s.length <= 160 ? s : s.substring(0, 160);
  }

  test('name the keys that differ, without failing', () async {
    final previous =
        RosterEngine(department(), seed: 202611).generate(2026, 11);
    final direct = RosterEngine(department(),
            seed: 202612, previousMonth: previous)
        .generate(2026, 12);
    final back = await BackgroundGeneration()
        .run(department(), 2026, 12, seed: 202612, previousMonth: previous);

    final a = direct.toJson();
    final b = back!.toJson();
    final keys = <String>{...a.keys, ...b.keys}.toList()..sort();
    var differing = 0;
    for (final key in keys) {
      if (cut(a[key]) != cut(b[key])) {
        differing++;
        if (differing <= 5) {
          // ignore: avoid_print
          print('DIFF key=$key direct=${cut(a[key])} background=${cut(b[key])}');
        }
      }
    }
    // ignore: avoid_print
    print('DIFF keys=${keys.length} differing=$differing');
  });
}
