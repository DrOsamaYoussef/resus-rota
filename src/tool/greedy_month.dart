// Runs the offline greedy fallback for one month and prints what it produced,
// so it can be compared with the CP-SAT engine on the same department.
//   dart run tool/greedy_month.dart assets/fixtures/example_department.json 2027 1
import 'dart:convert';
import 'dart:io';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

void main(List<String> args) {
  final path = args[0];
  final year = int.parse(args[1]);
  final month = int.parse(args[2]);
  final config = DepartmentConfig.fromJson(
      jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>);
  final watch = Stopwatch()..start();
  final schedule =
      RosterEngine(config, seed: year * 100 + month).generate(year, month);
  watch.stop();

  final nights = <String, int>{for (final d in config.doctors) d.id: 0};
  for (final slots in schedule.days.values) {
    for (final slot in slots) {
      if (slot.doctorId == null) continue;
      if (config.isNightShift(slot.code)) {
        nights[slot.doctorId!] = (nights[slot.doctorId!] ?? 0) + 1;
      }
    }
  }
  final values = nights.values.toList()..sort();
  final spread = values.isEmpty ? 0 : values.last - values.first;
  final counts = schedule.countByDoctor();
  final gaps = <String, int>{};
  for (final d in config.doctors) {
    final n = counts[d.id] ?? 0;
    if (n != d.targetShifts) gaps[d.id] = n - d.targetShifts;
  }
  final unfilled =
      schedule.days.values.expand((s) => s).where((s) => s.doctorId == null).length;

  stdout.writeln(jsonEncode({
    'engine': 'greedy ${schedule.solverVersion}',
    'status': unfilled == 0 && gaps.isEmpty ? 'complete' : 'short',
    'wallTimeSeconds': watch.elapsedMilliseconds / 1000,
    'posts': schedule.days.values.expand((s) => s).length,
    'doctors': config.doctors.length,
    'unfilled': unfilled,
    'gaps': gaps,
    'nightsPerDoctor': nights,
    'nightsSpread': spread,
    'seed': schedule.seed,
  }));
}
