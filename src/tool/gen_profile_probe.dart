// Where does a generated month spend its time?
//
// The engine reports a GenerationStatus after every attempt: which stage it is
// in, how many attempts have run, and its own elapsed milliseconds. That is
// enough to attribute the wall time to the stages without touching the engine,
// so the numbers below are the engine's own accounting, not a guess.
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

void main() {
  final config = twelve();
  final stageMs = <String, int>{};
  final stageAttempts = <String, int>{};
  final stageOrder = <String>[];
  String? lastStage;
  var lastElapsed = 0;
  var attempts = 0;
  var ceiling = 0;
  var lastCovered = 0;
  var lastRequired = 0;

  final t0 = DateTime.now();
  final schedule = RosterEngine(config, seed: 202701).generate(2027, 1,
      onStatus: (s) {
    final delta = s.elapsedMs - lastElapsed;
    lastElapsed = s.elapsedMs;
    final key = '${s.stageIndex}.${s.stage}';
    if (!stageOrder.contains(key)) stageOrder.add(key);
    stageMs[key] = (stageMs[key] ?? 0) + delta;
    stageAttempts[key] = (stageAttempts[key] ?? 0) + 1;
    lastStage = key;
    attempts = s.attempts;
    ceiling = s.ceilingMs;
    lastCovered = s.covered;
    lastRequired = s.required;
  });
  final wall = DateTime.now().difference(t0).inMilliseconds;

  stderr.writeln('PROFILE wall=${wall}ms attempts=$attempts '
      'ceiling=${ceiling}ms stages=${stageOrder.length} '
      'covered=$lastCovered/$lastRequired lastStage=$lastStage '
      'days=${schedule.days.length}');
  for (final k in stageOrder) {
    final ms = stageMs[k]!;
    final n = stageAttempts[k]!;
    final pct = wall == 0 ? 0 : (100 * ms / wall).toStringAsFixed(1);
    stderr.writeln('PROFILE stage $k attempts=$n ms=$ms ($pct%) '
        'perAttempt=${n == 0 ? 0 : (ms / n).toStringAsFixed(1)}ms');
  }
}
