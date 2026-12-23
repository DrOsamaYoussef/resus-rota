import 'dart:convert';
import 'dart:io';
import 'package:resus_rota/src/engine/month_engine.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/validation/validator.dart';

DepartmentConfig config() => DepartmentConfig.fromJson(
    jsonDecode(File('/tmp/nine.json').readAsStringSync())
        as Map<String, dynamic>);

MonthSchedule fromDevice(DepartmentConfig c) {
  final j = jsonDecode(File('/tmp/device.json').readAsStringSync())
      as Map<String, dynamic>;
  final days = <String, List<Slot>>{};
  (j['days'] as Map).forEach((k, v) {
    days['$k'] = [
      for (final s in (v as List))
        Slot(
            code: (s as Map)['code'] as String,
            doctorId: s['doctorId'] as String?)
    ];
  });
  final filled =
      days.values.expand((x) => x).where((x) => x.doctorId != null).length;
  final required = days.values.expand((x) => x).length;
  return MonthSchedule(
      year: 2027,
      month: 1,
      days: days,
      report: GenerationReport(required: required, filled: filled));
}

MonthSchedule fromServer(DepartmentConfig c) {
  final j = jsonDecode(File('/tmp/cpsat_2027_1.json').readAsStringSync())
      as Map<String, dynamic>;
  return scheduleFromServer(c, 2027, 1, j);
}

int longestRunOff(MonthSchedule s, DepartmentConfig c, String doctorId) {
  var best = 0, run = 0;
  for (final key in s.orderedDates) {
    final works = s.days[key]!.any((x) => x.doctorId == doctorId);
    if (works) {
      run = 0;
    } else {
      run++;
      if (run > best) best = run;
    }
  }
  return best;
}

void report(String name, MonthSchedule s, DepartmentConfig c, int ms) {
  final counts = s.countByDoctor();
  final off = <String>[];
  for (final d in c.doctors) {
    final n = counts[d.id] ?? 0;
    if (n != d.targetShifts) off.add('${d.name} $n/${d.targetShifts}');
  }
  final verdict = Validator(c).run(s);
  final byRule = <int, int>{};
  for (final r in verdict.hardFailures) {
    byRule[r.rule] = (byRule[r.rule] ?? 0) + r.breaches.length;
  }
  final cap = c.rules.maxDaysOffInRow;
  final runs = {for (final d in c.doctors) d.id: longestRunOff(s, c, d.id)};
  final worst = runs.values.fold(0, (a, b) => a > b ? a : b);
  final overCap = runs.entries.where((e) => e.value > cap).length;
  // Rule 19: the department's setting decides what a night is. A comparison
  // run on any other definition reports differences that are not there.
  final nightCodes = c.shiftCodes
      .where((x) => c.isNightShift(x.code))
      .map((x) => x.code)
      .toSet();
  final nights = <String, int>{};
  for (final d in c.doctors) {
    var n = 0;
    for (final key in s.orderedDates) {
      for (final slot in s.days[key]!) {
        if (slot.doctorId == d.id && nightCodes.contains(slot.code)) n++;
      }
    }
    nights[d.id] = n;
  }
  final vals = nights.values.toList();
  final spread = vals.isEmpty
      ? 0
      : vals.reduce((a, b) => a > b ? a : b) -
          vals.reduce((a, b) => a < b ? a : b);
  final onNights = vals.where((v) => v > 0).length;
  final unfilled = s.days.values
      .expand((x) => x)
      .where((x) => x.doctorId == null)
      .length;

  print('== $name (${ms} ms)');
  print('  unfilled posts: $unfilled');
  print('  doctors off their number: ${off.length}'
      '${off.isEmpty ? '' : ' -> ${off.join(', ')}'}');
  print('  hard breaches by rule: ${byRule.isEmpty ? 'none' : byRule}');
  print('  days-off run: worst $worst against a cap of $cap, '
      'over the cap: $overCap doctor(s)');
  print('  night/late codes: $onNights doctor(s) on them, '
      'spread $spread (${vals.isEmpty ? '-' : '${vals.reduce((a, b) => a < b ? a : b)}..${vals.reduce((a, b) => a > b ? a : b)}'})');
}

void main() {
  final c = config();
  final deviceMs = (jsonDecode(File('/tmp/device.json').readAsStringSync())
      as Map)['ms'] as int;
  report('device engine', fromDevice(c), c, deviceMs);
  report('CP-SAT engine', fromServer(c), c, 1385);
}
