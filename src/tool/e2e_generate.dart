// Proves the path the app uses: the same client class the generate action calls,
// against the running service, and the month it returns checked by the rules.
//   dart run tool/e2e_generate.dart http://127.0.0.1:8787/generate 2027 1
import 'dart:convert';
import 'dart:io';

import 'package:resus_rota/src/engine/month_engine.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/validation/validator.dart';

Future<void> main(List<String> args) async {
  final url = args[0];
  final year = int.parse(args[1]);
  final month = int.parse(args[2]);
  final path = args.length > 3 ? args[3] : 'assets/fixtures/example_department.json';
  final config = DepartmentConfig.fromJson(
      jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>);

  final engine = RemoteEngine(Uri.parse(url));
  final watch = Stopwatch()..start();
  final schedule = await engine.generate(config, year, month);
  watch.stop();

  final report = Validator(config).run(schedule);
  final nights = <String, int>{for (final d in config.doctors) d.id: 0};
  for (final slots in schedule.days.values) {
    for (final slot in slots) {
      if (slot.doctorId == null) continue;
      final shift = config.shiftCodes.firstWhere((s) => s.code == slot.code);
      // The app's own answer to "is this a night shift", so the tool cannot
      // drift from the rule the app applies.
      final night = config.isNightShift(shift.code);
      if (night) nights[slot.doctorId!] = (nights[slot.doctorId!] ?? 0) + 1;
    }
  }
  final values = nights.values.toList()..sort();
  stdout.writeln(jsonEncode({
    'provisional': schedule.provisional,
    'solverVersion': schedule.solverVersion,
    'seed': schedule.seed,
    'roundTripSeconds': watch.elapsedMilliseconds / 1000,
    'posts': schedule.required,
    'filled': schedule.filled,
    'hardRuleFailures': report.hardFailures.length,
    'nightsPerDoctor': nights,
    'nightsSpread': values.last - values.first,
  }));
}
