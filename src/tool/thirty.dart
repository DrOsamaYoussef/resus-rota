import 'dart:convert';
import 'dart:io';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig example() => DepartmentConfig.fromJson(
    jsonDecode(File('assets/fixtures/example_department.json').readAsStringSync())
        as Map<String, dynamic>);

void main() {
  final base = example();
  final doctors = [
    ...base.doctors,
    for (var i = 0; i < 22; i++)
      Doctor(id: 'x$i', name: 'Dr. Extra $i', role: 'Registrar', targetShifts: 4),
  ];
  final config = base.copyWith(doctors: doctors);
  final sw = Stopwatch()..start();
  final month =
      RosterEngine(config, seed: 202701, attempts: 600).generate(2027, 1);
  sw.stop();
  final counts = month.countByDoctor();
  final zeros = doctors.where((d) => (counts[d.id] ?? 0) == 0).length;
  print('elapsed ms: ${sw.elapsedMilliseconds}');
  print('capacity ${month.report.capacity} requirement ${month.report.requirement} '
      'surplus ${month.report.surplus} shortfall ${month.report.shortfall}');
  print('filled ${month.report.filled} required ${month.report.required}');
  print('doctors ${doctors.length} at zero: $zeros');
  print('first eight: ${base.doctors.map((d) => counts[d.id]).toList()}');
  print('extras: ${[for (var i = 0; i < 5; i++) counts['x$i']]}');
}
