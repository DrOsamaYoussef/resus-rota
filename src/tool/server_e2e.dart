import 'dart:convert';
import 'dart:io';
import 'package:resus_rota/src/engine/month_engine.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/validation/validator.dart';

Future<void> main() async {
  final config = DepartmentConfig.fromJson(
      jsonDecode(File('/tmp/nine.json').readAsStringSync())
          as Map<String, dynamic>);
  final engine = RemoteEngine(Uri.parse('http://127.0.0.1:8788/solve'),
      pollInterval: const Duration(milliseconds: 300));
  final sw = Stopwatch()..start();
  final month = await engine.generate(config, 2027, 1, seed: 202701);
  sw.stop();
  final counts = month.countByDoctor();
  final off =
      config.doctors.where((d) => (counts[d.id] ?? 0) != d.targetShifts).length;
  final verdict = Validator(config).run(month);
  final unfilled =
      month.days.values.expand((x) => x).where((x) => x.doctorId == null).length;
  print('server month in ${sw.elapsedMilliseconds} ms: '
      'filled ${month.report.filled}/${month.report.required}, '
      'unfilled $unfilled, off-number $off, '
      'hard breaches ${verdict.hardFailures.length}, '
      'provisional ${month.provisional}, solver ${month.solverVersion}');
}
