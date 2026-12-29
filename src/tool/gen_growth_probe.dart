// How does a month's cost grow with the number of doctors?
//
// Two doctors take 840 ms and twelve take 55 s. If the cost per attempt were
// flat and only the attempt count rose, the growth would be linear in attempts;
// if both rise, the product is what makes twelve doctors expensive. This walks
// 2, 4, 6, 8 and 12 doctors on the same coverage and reports attempts, wall
// time and the cost of an attempt at each size.
import 'dart:io';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig at(int doctors) => DepartmentConfig(
      id: 'dept-$doctors',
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
        for (var i = 1; i <= doctors; i++)
          Doctor(id: 'd$i', name: 'Doctor $i', targetShifts: 18),
      ],
    );

void main(List<String> args) {
  final sizes = args.isEmpty ? [2, 4, 6, 8, 12] : args.map(int.parse).toList();
  for (final n in sizes) {
    var attempts = 0;
    var covered = 0;
    var required = 0;
    final t0 = DateTime.now();
    final schedule = RosterEngine(at(n), seed: 202701).generate(2027, 1,
        onStatus: (s) {
      attempts = s.attempts;
      covered = s.covered;
      required = s.required;
    });
    final wall = DateTime.now().difference(t0).inMilliseconds;
    stderr.writeln('GROWTH doctors=$n wall=${wall}ms attempts=$attempts '
        'perAttempt=${attempts == 0 ? 0 : (wall / attempts).round()}ms '
        'covered=$covered/$required days=${schedule.days.length}');
  }
  stderr.writeln('GROWTH done');
}
