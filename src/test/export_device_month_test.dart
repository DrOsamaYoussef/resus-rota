// Dumps a month the app itself produced, as JSON, on stdout.
//
// Two map lines are blocked without it: the CP-SAT comparison needs a month the
// app produced (DEVICE_MONTH), and the rule-53 measurement needs a request whose
// shift codes carry real start times and a real night code, because a request
// whose night shift starts at 19:00 is classified evening and every night gap
// then measures nothing.
//
// This runs the app's own offline engine (LocalGreedyEngine) on a department
// with three real codes - a morning at 07:00, an evening at 15:00 and a night at
// 23:00 - and prints both the request and the month. No assertion beyond the
// month existing: the numbers are the deliverable, not a pass.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/month_engine.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'export-dept',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      coverage: {
        1: ['A', 'C'],
        2: ['A', 'B', 'C'],
        3: ['A', 'B', 'C'],
        4: ['A', 'B', 'C'],
        5: ['A', 'B', 'C'],
        6: ['A', 'B'],
        7: ['A', 'C'],
      },
      shiftCodes: [
        ShiftCode(code: 'A', label: 'Morning', startMin: 420, endMin: 900),
        ShiftCode(code: 'B', label: 'Evening', startMin: 900, endMin: 1380),
        ShiftCode(code: 'C', label: 'Night', startMin: 1380, endMin: 420),
      ],
      doctors: [
        Doctor(id: 'd1', name: 'Dr One', targetShifts: 16),
        Doctor(id: 'd2', name: 'Dr Two', targetShifts: 16),
        Doctor(id: 'd3', name: 'Dr Three', targetShifts: 16),
        Doctor(id: 'd4', name: 'Dr Four', targetShifts: 16),
      ],
      weekendDays: [5, 6],
    );

void main() {
  test('the device engine produces a month, and both sides are dumped', () async {
    final config = _department();
    const engine = LocalGreedyEngine();
    final month = await engine.generate(config, 2027, 1);

    // ignore: avoid_print
    print('REQUEST=${jsonEncode(config.toJson())}');
    // ignore: avoid_print
    print('DEVICE_MONTH=${jsonEncode(month.toJson())}');

    expect(month.days.isNotEmpty, isTrue,
        reason: 'the engine returned a month with no days in it');
  });
}
