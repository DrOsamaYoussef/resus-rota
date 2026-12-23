/// Rules 51 and 58, checked against a month rather than read in the source.
///
///   dart run tool/repair_check.dart
///
/// Rule 58: a month that is right in total and wrong per doctor is repaired by
/// moving shifts, and it keeps every cell it had. Rule 51: a post left open says
/// why, and the build tried more than one arrangement before it said so.
///
/// The department here is a made-up one: three codes, five days of cover, six
/// doctors. Nothing about it is a real department's.
library;

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/engine/repair.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig department({int doctors = 6}) {
  const shifts = [
    ShiftCode(code: 'M', label: 'Morning', startMin: 7 * 60, endMin: 15 * 60),
    ShiftCode(code: 'E', label: 'Evening', startMin: 15 * 60, endMin: 23 * 60),
    ShiftCode(code: 'N', label: 'Night', startMin: 23 * 60, endMin: 7 * 60),
  ];
  return DepartmentConfig(
    id: 'check',
    name: 'Check',
    hospital: 'Check',
    coverage: {
      for (var w = 1; w <= 7; w++) w: ['M', 'E', 'N'],
    },
    shiftCodes: shifts,
    rules: const DeptRules(maxConsecutiveShifts: 6, maxConsecutiveNights: 3),
    doctors: [
      for (var i = 1; i <= doctors; i++)
        Doctor(id: 'd$i', name: 'Doctor $i', targetShifts: 15),
    ],
    weekendDays: const [5, 6],
  );
}

int cellsOf(MonthSchedule month) =>
    month.days.values.fold<int>(0, (n, slots) => n + slots.length);

int countOf(MonthSchedule month, String doctorId) =>
    month.days.values
        .expand((slots) => slots)
        .where((slot) => slot.doctorId == doctorId)
        .length;

void main() {
  final config = department();
  final engine = RosterEngine(config, seed: 202701);
  final month = engine.generate(2027, 1);
  print('built: ${cellsOf(month)} cells, '
      '${month.report.notes.length} notes');

  // Rule 51: every open post says why it is open, and more than one arrangement
  // was tried before the month was called short.
  final open = month.report.notes.where((n) => n.code == 'unfilledPost');
  final tried = month.report.notes
      .where((n) => n.code == 'arrangementsTried')
      .map((n) => n.params['value'])
      .toList();
  print('rule 51: ${open.length} open posts, arrangements tried $tried');
  for (final note in open) {
    print('  day ${note.params['day']} ${note.params['code']}: '
        '${note.params['reason']}');
  }
  if (open.isNotEmpty) {
    if (open.any((n) => '${n.params['reason'] ?? ''}'.isEmpty)) {
      print('RULE 51 FAILED: an open post carries no reason');
    }
    if (tried.isEmpty || (tried.first as int) < 2) {
      print('RULE 51 FAILED: one arrangement was tried');
    }
  }

  // Rule 58: take one shift off one doctor - the month is now right in total
  // and wrong per doctor - and repair it.
  final short = config.doctors.first;
  final over = config.doctors[1];
  final keys = month.days.keys.toList()..sort();
  String? taken;
  // One of his shifts goes to a colleague: the month keeps every cell, he is one
  // short of his number, and the colleague is one over.
  for (final key in keys.reversed) {
    final slots = month.days[key]!;
    final at = slots.indexWhere((s) => s.doctorId == short.id);
    if (at < 0) continue;
    if (slots.any((s) => s.doctorId == over.id)) continue;
    slots[at].doctorId = over.id;
    taken = key;
    break;
  }
  final broken = month.copyWith(days: month.days);
  final before = cellsOf(broken);
  final outcome = repairToNumbers(config, broken, frozenUntil: null);
  final after = cellsOf(outcome.month);
  print('rule 58: removed ${short.name} on $taken · '
      '$before cells before, $after after, ${outcome.moves.length} moves');
  print('  ${short.name}: ${countOf(outcome.month, short.id)} of '
      '${short.targetShifts}');
  for (final note in outcome.notes) {
    print('  still off: ${note.params['doctor']} '
        '${note.params['got']}/${note.params['target']} '
        '(${note.params['reason']})');
  }
  if (after != before) {
    print('RULE 58 FAILED: the repair changed the cell count');
  }
  final named = outcome.notes.any((n) => n.params['doctorId'] == short.id);
  if (countOf(outcome.month, short.id) != short.targetShifts && !named) {
    print('RULE 58 FAILED: he is off his number and nothing says why');
  }
  if (!outcome.keptEveryCell) {
    print('RULE 58 FAILED: cells were lost or added');
  }
  print(outcome.complete ? 'rule 58: every doctor on his number' : 'rule 58: named what could not be repaired');
}
