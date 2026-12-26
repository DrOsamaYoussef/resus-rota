// What a month costs and what it gathers, so two trees can be compared on the
// same department and the same seed:
//   dart run tool/family_check.dart assets/fixtures/example_department.json 2027 1
//
// Run it once on the tree before a change and once after. Rule 45 says the
// cover and the doctors' numbers come before gathering, so a change that buys
// family switches with a worse number is a change to reject, and the numbers
// below are what say so.
import 'dart:convert';
import 'dart:io';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

void main(List<String> args) {
  final path = args[0];
  final year = int.parse(args[1]);
  final month = int.parse(args[2]);
  final config = DepartmentConfig.fromJson(
      jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>);
  final schedule =
      RosterEngine(config, seed: year * 100 + month).generate(year, month);
  final f = schedule.report.fairness;
  if (f == null) {
    print('family switches    not reported for this month');
    return;
  }
  final devs = [
    for (final e in schedule.report.perDoctor.entries)
      (e.value - (schedule.report.targets[e.key] ?? 0)).abs(),
  ];
  final largest = devs.isEmpty ? 0 : devs.reduce((a, b) => a > b ? a : b);
  final sum = devs.fold<int>(0, (a, b) => a + b);
  final nights = <String, int>{for (final d in config.doctors) d.id: 0};
  for (final key in schedule.orderedDates) {
    for (final slot in schedule.days[key]!) {
      final id = slot.doctorId;
      if (id != null && config.isNightShift(slot.code)) {
        nights[id] = (nights[id] ?? 0) + 1;
      }
    }
  }
  print('family switches    ${f.familySwitches}');
  print('decided by         ${f.decidedBy}${f.undecided ? ' (undecided)' : ''}');
  print('cover unfilled     ${f.coverUnfilled}');
  print('number gap         ${f.numberGap}');
  print('other breaches     ${f.otherBreaches}');
  print('largest deviation  $largest');
  print('sum of deviations  $sum');
  print('preference misses  ${f.preferenceMisses}');
  print('filled / required  ${schedule.report.filled} / ${schedule.report.required}');
  print('surplus / unplaced ${schedule.report.surplus} / ${schedule.report.surplusUnplaced}');
  print('nights by doctor   $nights');
  // Rule 44: which pass made the switches. The four passes run in this order,
  // so a rise between two of them is the pass that caused it.
  final trace = schedule.report.familySwitchTrace;
  if (trace.isEmpty) {
    print('switch trace       (none recorded)');
  } else {
    print('switch trace       ${trace.entries.map((e) => '${e.key}=${e.value}').join(' ')}');
  }
  // Rule 44 diagnosis: why the gathering pass refused what it looked at. The
  // keys are seeded, so this line prints in full even when every count is zero
  // - "no candidates" and "no rejections" are different findings and the line
  // has to be able to tell them apart.
  // Whether the pass RAN is a different fact from what it refused, and it is
  // read from the switch trace rather than from the tally: an empty tally on a
  // month the pass ran means it refused nothing, and that prints as twelve
  // zeros. A missing pass prints as nothing.
  final gather = schedule.report.gatherTrace;
  if (!trace.containsKey('afterGather')) {
    print('gather trace       (none recorded - the pass did not run)');
  } else {
    print('gather trace       '
        '${GenerationReport.gatherTraceKeys.map((k) => '$k=${gather[k] ?? 0}').join(' ')}');
  }
}
