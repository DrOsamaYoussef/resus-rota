import 'dart:convert';
import 'dart:io';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

void main() {
  final base = DepartmentConfig.fromJson(
      jsonDecode(File('assets/fixtures/example_department.json').readAsStringSync())
          as Map<String, dynamic>);
  final schedule = RosterEngine(base, seed: 202701).generate(2027, 1);
  // The app's own key, from the app's own function: a key written here by hand
  // drifts from the one the store reads, and a drifted key is a month the app
  // never finds (found 26 Dec 2026: this tool wrote 'id:2027-1', the store read
  // 'id|2027-01', so every seed looked like an empty department).
  final key = rotaMonthKey(base.id, 2027, 1);
  final out = {
    'departments': [base.toJson()],
    'months': {key: schedule.toJson()},
    'active': base.id,
    'locale': 'en',
    'theme': 'clinical_navy',
  };
  File('/tmp/seed.json').writeAsStringSync(jsonEncode(out));
  stdout.writeln('seed written, key $key');
}
