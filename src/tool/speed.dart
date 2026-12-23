import 'dart:convert';
import 'dart:io';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig example() => DepartmentConfig.fromJson(
    jsonDecode(File('assets/fixtures/example_department.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final base = example();
  for (final doctors in [base.doctors.length, 30]) {
    final list = doctors == base.doctors.length
        ? base.doctors
        : [
            ...base.doctors,
            for (var i = 0; i < doctors - base.doctors.length; i++)
              Doctor(
                  id: 'x$i',
                  name: 'Dr. Extra $i',
                  role: 'Registrar',
                  targetShifts: 4),
          ];
    final config = base.copyWith(doctors: list);
    final sw = Stopwatch()..start();
    final month =
        RosterEngine(config, seed: 202701, attempts: 600).generate(2027, 1);
    sw.stop();
    print('$doctors doctors: ${sw.elapsedMilliseconds} ms, '
        'filled ${month.report.filled}/${month.report.required}');
  }
}
