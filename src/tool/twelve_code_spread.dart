// The numbers behind the twelve-doctor sentence: what each code's spread is,
// and whether every doctor is on his number. Rule 36's second clause.
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

void main() {
  final config = DepartmentConfig(
    id: 'dept-twelve',
    name: 'Emergency Department',
    hospital: 'Example Hospital',
    headName: 'Dr Head',
    weekendDays: const [5],
    coverage: {for (var d = 1; d <= 7; d++) d: const ['A', 'B']},
    shiftCodes: const [
      ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, label: 'Day'),
      ShiftCode(code: 'B', startMin: 15 * 60, endMin: 23 * 60, label: 'Late'),
    ],
    doctors: [
      for (var i = 1; i <= 12; i++)
        Doctor(id: 'doc-$i', name: 'Dr $i', targetShifts: 5),
    ],
    confirmedSteps: const {'hospital', 'codes', 'cover', 'limits', 'doctors'},
  );
  final schedule = RosterEngine(config, seed: 202704).generate(2027, 4);
  final perCode = <String, Map<String, int>>{
    'A': {for (final d in config.doctors) d.id: 0},
    'B': {for (final d in config.doctors) d.id: 0},
  };
  final counts = <String, int>{for (final d in config.doctors) d.id: 0};
  for (final slots in schedule.days.values) {
    for (final slot in slots) {
      final id = slot.doctorId;
      if (id == null) continue;
      counts[id] = counts[id]! + 1;
      perCode[slot.code]?[id] = (perCode[slot.code]![id] ?? 0) + 1;
    }
  }
  print('tolerance S41 = ${config.rules.fairnessTolerance}');
  for (final e in perCode.entries) {
    final values = e.value.values.toList();
    final hi = values.reduce((a, b) => a > b ? a : b);
    final lo = values.reduce((a, b) => a < b ? a : b);
    print('code:${e.key} low=$lo high=$hi spread=${hi - lo}');
  }
  final off = {
    for (final d in config.doctors)
      if (counts[d.id] != 5) d.id: counts[d.id]
  };
  print('doctors off their number: ${off.isEmpty ? 'none' : off}');
  print('report axisDeviation notes: '
      '${schedule.report.notes.where((n) => n.code == 'axisDeviation').length}');
}
