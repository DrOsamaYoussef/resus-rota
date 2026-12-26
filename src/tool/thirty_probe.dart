import 'dart:convert';
import 'dart:io';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

void main() {
  final base = DepartmentConfig.fromJson(
      jsonDecode(File('assets/fixtures/example_department.json').readAsStringSync())
          as Map<String, dynamic>);
  // QA's December: nine doctors at their real numbers, twenty-two more at 4.
  final doctors = <Doctor>[
    for (var i = 0; i < base.doctors.length; i++)
      base.doctors[i].copyWith(targetShifts: i == 0 ? 17 : 16),
    for (var i = 0; i < 22; i++)
      base.doctors.first.copyWith(
        id: 'extra-$i',
        name: 'Dr. Extra $i',
        targetShifts: 4,
        pins: const [],
      ),
  ];
  final config = base.copyWith(doctors: doctors);
  final s = RosterEngine(config, seed: 202701).generate(2026, 12);
  final counts = s.countByDoctor();
  final zeros = doctors.where((d) => (counts[d.id] ?? 0) == 0).length;
  final short = doctors.where((d) => (counts[d.id] ?? 0) < d.targetShifts).length;
  print('capacity=${s.report.capacity} required=${s.report.required} filled=${s.filled}');
  print('doctors with nothing: $zeros of ${doctors.length}; short of number: $short');
  print(s.report.oneLine('December 2026'));
  final example = RosterEngine(base, seed: 202701).generate(2026, 12);
  print('nine-doctor month: ${example.report.required} posts, '
      '${example.filled} filled');
}
