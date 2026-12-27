import 'dart:convert';
import 'dart:io';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/validation/validator.dart';

/// Says, from the validator itself, what the one-breach fixture reports: how
/// many rules fail and how many breaches each has. The fixture is only useful
/// if this prints exactly one rule with exactly one breach.
void main() {
  final doc = jsonDecode(File('assets/fixtures/one_breach.json').readAsStringSync())
      as Map<String, dynamic>;
  final config = DepartmentConfig.fromJson(
      (doc['departments'] as List).single as Map<String, dynamic>);
  final monthJson = (doc['months'] as Map<String, dynamic>).values.single;
  final schedule = MonthSchedule.fromJson(monthJson as Map<String, dynamic>);
  final report = Validator(config).run(schedule);
  final failing = report.rules.where((r) => r.breaches.isNotEmpty).toList();
  print('failing rules: ${failing.length}');
  for (final r in failing) {
    print('  rule ${r.rule} (${r.kind.name}): ${r.breaches.length} breach(es) - ${r.title}');
    for (final b in r.breaches) {
      print('     ${b.doctor ?? "-"} ${b.date ?? "-"} ${b.detail}');
    }
  }
  print('total breaches: ${failing.fold<int>(0, (s, r) => s + r.breaches.length)}');
}
