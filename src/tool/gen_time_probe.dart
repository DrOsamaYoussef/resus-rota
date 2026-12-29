// How long does one generated month take? The suite's caps cut files, and a
// cut file is not a verdict; this measures the engine call itself so the cost
// is a number instead of a suspicion.
//
// It builds the two fixtures test/rule33_stage0_map_test.dart builds, in the
// same order, and prints the elapsed milliseconds of each generation as it
// finishes, so a run that is killed still reports the ones it reached.
import 'dart:io';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig twelve() => DepartmentConfig(
      id: 'dept-12',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
      weekendDays: const [6, 7],
      coverage: {
        for (var d = 1; d <= 7; d++) d: const ['A', 'B', 'C'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'B', startMin: 15 * 60, endMin: 23 * 60),
        ShiftCode(code: 'C', startMin: 23 * 60, endMin: 7 * 60, night: true),
      ],
      doctors: [
        for (var i = 1; i <= 12; i++)
          Doctor(id: 'd$i', name: 'Doctor $i', targetShifts: 18),
      ],
    );

DepartmentConfig department() => DepartmentConfig(
      id: 'dept-ed',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Alpha',
      headTitle: 'Consultant',
      weekendDays: const [6, 7],
      coverage: const {
        1: ['A', 'A', 'B*'],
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
        Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 20),
        Doctor(id: 'doc-beta', name: 'Dr Beta', targetShifts: 20),
      ],
    );

void main() {
  final started = DateTime.now();
  for (final entry in [
    ['twelve', twelve(), 2027, 1, 202701],
    ['department', department(), 2027, 2, 202702],
  ]) {
    final label = entry[0] as String;
    final config = entry[1] as DepartmentConfig;
    final t0 = DateTime.now();
    final schedule = RosterEngine(config, seed: entry[4] as int)
        .generate(entry[2] as int, entry[3] as int);
    final ms = DateTime.now().difference(t0).inMilliseconds;
    stderr.writeln('PROBE $label ${ms}ms days=${schedule.days.length} '
        'total=${DateTime.now().difference(started).inMilliseconds}ms');
  }
  stderr.writeln('PROBE done');
}
