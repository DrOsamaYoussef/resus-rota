import 'dart:convert';
import 'dart:io';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

void main() {
  final base = DepartmentConfig.fromJson(
      jsonDecode(File('assets/fixtures/example_department.json').readAsStringSync())
          as Map<String, dynamic>);
  print('shift codes defined: ${base.shiftCodes.map((s) => s.code).join(', ')}');
  for (var w = 1; w <= 7; w++) {
    print('weekday $w posts: ${(base.coverage[w] ?? const <String>[]).join(', ')}');
  }
  final s = RosterEngine(base, seed: 202701).generate(2026, 12);
  final perCode = <String, int>{};
  for (final slots in s.days.values) {
    for (final slot in slots) {
      perCode[slot.code] = (perCode[slot.code] ?? 0) + 1;
    }
  }
  print('posts by code in December: $perCode');
  print('filled: ${s.filled} of ${s.required}');
}
