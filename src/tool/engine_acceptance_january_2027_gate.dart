// The acceptance gate for the January 2027 fixture: five numbers, printed
// together, and the month is refused unless all five are clean.
//
//   1  cover filled            129 / 129
//   2  every doctor on his number exactly   gap 0
//   3  validate() breaches     0
//   4  ceilings: single-day blocks over 1, family switches over 1, nights over
//      3 in a row - all 0
//   5  the report does not say "fine" while anything above is off
//
// Run: flutter test pending-tests/engine_acceptance_january_2027_test.dart
// Kept out of test/ on purpose: a new file there changes the suite's own
// arithmetic, and the owner's rule is that a change rides the next publish
// rather than moving the gate underneath it.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';

import 'january_2027_department.dart';

/// Cover posts nobody holds, counted against the coverage itself rather than
/// against however many slots the month happens to carry.
int coverUnfilled(DepartmentConfig config, MonthSchedule month) {
  var open = 0;
  for (final key in month.days.keys) {
    final slots = month.days[key]!;
    final demanded = <String, int>{};
    for (final code in config.postsFor(parseDateKey(key))) {
      demanded[code] = (demanded[code] ?? 0) + 1;
    }
    final held = <String, int>{};
    for (final slot in slots) {
      if (slot.doctorId == null) continue;
      held[slot.code] = (held[slot.code] ?? 0) + 1;
    }
    demanded.forEach((code, want) {
      final got = held[code] ?? 0;
      if (got < want) open += want - got;
    });
  }
  return open;
}

Map<String, int> workedBy(MonthSchedule month) {
  final out = <String, int>{};
  for (final slots in month.days.values) {
    for (final slot in slots) {
      final id = slot.doctorId;
      if (id == null) continue;
      out[id] = (out[id] ?? 0) + 1;
    }
  }
  return out;
}

/// The longest run of nights on end, counted on the calendar.
int longestNightRun(DepartmentConfig config, MonthSchedule month) {
  final keys = month.days.keys.toList()..sort();
  final run = <String, int>{};
  final best = <String, int>{};
  for (final key in keys) {
    final onTonight = <String>{};
    for (final slot in month.days[key]!) {
      final id = slot.doctorId;
      if (id == null) continue;
      if (config.isNightShift(slot.code)) onTonight.add(id);
    }
    for (final id in run.keys.toList()) {
      if (!onTonight.contains(id)) run[id] = 0;
    }
    for (final id in onTonight) {
      final n = (run[id] ?? 0) + 1;
      run[id] = n;
      if (n > (best[id] ?? 0)) best[id] = n;
    }
  }
  return best.values.isEmpty ? 0 : best.values.reduce((a, b) => a > b ? a : b);
}

void runGate(String label, DepartmentConfig config) {
    final coverPosts = january2027CoverPosts();
    final numbers = numberTotal(config);
    final month = RosterEngine(config, seed: 11, existing: MonthSchedule(
      year: 2027,
      month: 1,
      days: const {},
      report: const GenerationReport(required: 31, filled: 0),
      terms: const MonthTerms(),
    )).generate(2027, 1);

    final open = coverUnfilled(config, month);
    final filled = coverPosts - open;
    final worked = workedBy(month);
    var gap = 0;
    for (final doctor in config.doctors) {
      gap += ((worked[doctor.id] ?? 0) - doctor.targetShifts).abs();
    }
    final breaches = month.report.breaches;
    final analysis = month.report.analysis.values;
    final singleDayOver =
        analysis.where((a) => a.singleDayBlocks > (config.rules.maxSingleDayBlocks ?? 1 << 30)).length;
    final switchesOver =
        analysis.where((a) => a.familySwitches > (config.rules.maxFamilySwitches ?? 1 << 30)).length;
    final nightRun = longestNightRun(config, month);
    final nightOver = nightRun > config.rules.maxConsecutiveNights ? 1 : 0;

    final says = StringBuffer()
      ..writeln('--- GATE, $label ---')
      ..writeln('1  cover filled            $filled / $coverPosts   (open $open)')
      ..writeln('2  numbers: total $numbers vs cover $coverPosts; gap |worked-number| = $gap')
      ..writeln('3  validate() breaches     ${breaches.length}${breaches.isEmpty ? '' : ' -> ${breaches.take(6).join(' | ')}'}')
      ..writeln('4  ceilings: single-day blocks over ${config.rules.maxSingleDayBlocks}: $singleDayOver doctors'
          ' | family switches over ${config.rules.maxFamilySwitches}: $switchesOver doctors'
          ' | longest night run $nightRun (cap ${config.rules.maxConsecutiveNights})')
      ..writeln('   per doctor: ${analysis.map((a) => a.line).join(' ; ')}')
      ..writeln('5  report honesty: breaches ${breaches.length}, notes ${month.report.notes.length}'
          ' (${month.report.notes.map((n) => n.code).toSet().join(', ')})');
    // ignore: avoid_print
    print(says.toString());

    final clean = open == 0 &&
        gap == 0 &&
        breaches.isEmpty &&
        singleDayOver == 0 &&
        switchesOver == 0 &&
        nightOver == 0;
    final honest = !clean
        ? (breaches.isNotEmpty ||
            month.report.notes.any((n) => n.code == 'overCeiling'))
        : true;

    expect(clean, isTrue,
        reason: 'the month has to meet the cover, every number, every hard rule '
            'and every ceiling before it may be handed over');
    expect(honest, isTrue,
        reason: 'a month that is not clean has to say so in its own report');
}

void main() {
  test('the January 2027 fixture passes all five', () {
    runGate('january-2027 feasible (numbers 129 = cover 129)', january2027Feasible());
  });

  test('his own numbers (140) are named, not built blind', () {
    runGate('january-2027 infeasible (numbers 140 vs cover 129)', january2027Infeasible());
  });
}
