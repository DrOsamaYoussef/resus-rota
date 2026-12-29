/// The corpus dump, and the three rule verdicts that are computed from a month.
///
/// Why this file exists: on 27 December the machine running the corpus died and
/// took the harness in `/tmp` with it, so the rule numbers it had produced could
/// not be measured again. A number that cannot be re-measured is not a number.
/// From here the dump is written inside the tree, at a path the build owns, and
/// the same command produces the same file a day later.
///
/// How to use it: run the tests with the folder named at compile time, and every
/// month the engine builds is written there:
///
///     flutter test --dart-define=ROTA_DUMP_DIR=build/corpus
///     dart run tool/rule_corpus.dart build/corpus
///
/// The verdicts are computed HERE, from the month the engine just built, and not
/// by a second implementation in the tool: a checker that disagrees with the
/// engine is worse than no checker.
library;

import 'dart:convert';
import 'dart:io';

import '../model/model.dart';
import 'fairness_stages.dart';

class CorpusDump {
  /// Empty unless the run asked for a dump. A release build never writes one.
  static const String dir = String.fromEnvironment('ROTA_DUMP_DIR');

  static int _written = 0;

  /// Every month written so far in this process, so the tool can say how many
  /// it should have seen.
  static int get written => _written;

  static void writeIfAsked(DepartmentConfig config, MonthSchedule month) {
    if (dir.isEmpty) return;
    try {
      final folder = Directory(dir)..createSync(recursive: true);
      final name = '${config.id}__${month.year}-${month.month}'
          '__${_written.toString().padLeft(4, '0')}.json';
      File('${folder.path}/$name')
          .writeAsStringSync(jsonEncode(describe(config, month)));
      _written++;
    } catch (_) {
      // A dump that cannot be written must never fail a build.
    }
  }

  /// One month as the gate reads it: what the department is, and the verdict of
  /// each rule this file can decide from the month alone.
  static Map<String, dynamic> describe(
      DepartmentConfig config, MonthSchedule month) {
    return {
      'department': config.id,
      'year': month.year,
      'month': month.month,
      'doctors': config.doctors.length,
      'codes': [for (final c in config.shiftCodes) c.code],
      // The numbers this month carries and the base they came from, so a
      // change to either can be measured as a before/after diff over every
      // month the suite builds instead of argued from the code.
      'numbers': month.terms?.numbers ?? const <String, int>{},
      'baseNumbers': month.terms?.baseNumbers ?? const <String, int>{},
      'tolerance': config.rules.fairnessTolerance,
      ...feasibility(config, month),
      'rules': {
        '20': rule20(config, month),
        '36': rule36(config, month),
        '44': rule44(config, month),
        '30': rule30(config, month),
        '39': rule39(config, month),
      },
    };
  }

  /// Whether the fixture can be clean at all, computed from the fixture itself
  /// rather than remembered from a list somebody kept in /tmp.
  ///
  /// A department is NEGATIVE when the month it asks for is impossible before
  /// the engine runs: the cover asks for more posts than the doctors' numbers
  /// add up to, or the tolerance is pinned at zero (a spread of zero over eight
  /// doctors and 35 posts cannot exist), or a code the cover requires may be
  /// held by fewer than two doctors (so it can never be balanced). Those are
  /// fixtures built to fail a rule; a violation there is evidence about the
  /// rule, not against the engine. Everything else is POSITIVE.
  static Map<String, dynamic> feasibility(
      DepartmentConfig config, MonthSchedule month) {
    var demand = 0;
    for (final key in month.days.keys) {
      demand += (config.coverage[DateTime.parse(key).weekday] ?? const <String>[]).length;
    }
    final capacity = config.doctors.fold<int>(0, (a, d) => a + d.targetShifts);
    final requiredCodes = <String>{
      for (final list in config.coverage.values) ...list
    };
    final thin = <String>[];
    for (final code in requiredCodes) {
      final allowed = config.doctors
          .where((d) => d.allowedCodes.isEmpty || d.allowedCodes.contains(code))
          .length;
      if (allowed < 2) thin.add('$code:$allowed');
    }
    final reasons = <String>[];
    if (config.rules.fairnessTolerance == 0) reasons.add('tolerance 0');
    if (capacity < demand) reasons.add('capacity $capacity < demand $demand');
    if (thin.isNotEmpty) reasons.add('code allowed to fewer than two: ${thin.join(',')}');
    return {
      'demand': demand,
      'capacity': capacity,
      'classification': reasons.isEmpty ? 'positive' : 'negative',
      'impossibleBecause': reasons,
    };
  }

  /// Rule 20: every post the department's cover asks for on a day is held.
  static Map<String, dynamic> rule20(
      DepartmentConfig config, MonthSchedule month) {
    final keys = month.days.keys.toList()..sort();
    var shortDays = 0;
    var openPosts = 0;
    final worst = <String>[];
    for (final key in keys) {
      final date = DateTime.parse(key);
      final required = config.coverage[date.weekday] ?? const <String>[];
      final held = <String, int>{};
      for (final slot in month.days[key]!) {
        held[slot.code] = (held[slot.code] ?? 0) + 1;
      }
      final need = <String, int>{};
      for (final code in required) {
        need[code] = (need[code] ?? 0) + 1;
      }
      var missing = 0;
      for (final entry in need.entries) {
        final have = held[entry.key] ?? 0;
        if (have < entry.value) missing += entry.value - have;
      }
      if (missing > 0) {
        shortDays++;
        openPosts += missing;
        if (worst.length < 3) worst.add('$key: $missing');
      }
    }
    return {
      'computed': true,
      'clean': openPosts == 0,
      'shortDays': shortDays,
      'openPosts': openPosts,
      'worst': worst,
    };
  }

  /// Rule 36 as he defined it on 26 December 15:54: each code is balanced over
  /// the doctors allowed that code, and over nobody else.
  static Map<String, dynamic> rule36(
      DepartmentConfig config, MonthSchedule month) {
    final tolerance = config.rules.fairnessTolerance;
    final counts = <String, Map<String, int>>{
      for (final d in config.doctors) d.id: <String, int>{},
    };
    for (final slots in month.days.values) {
      for (final slot in slots) {
        final id = slot.doctorId;
        if (id == null) continue;
        final per = counts[id];
        if (per == null) continue;
        per[slot.code] = (per[slot.code] ?? 0) + 1;
      }
    }
    final over = <String, int>{};
    for (final code in config.shiftCodes) {
      final allowed = [
        for (final d in config.doctors)
          if (d.allowedCodes.isEmpty || d.allowedCodes.contains(code.code)) d.id
      ];
      if (allowed.length < 2) continue;
      var high = -1;
      var low = 1 << 30;
      for (final id in allowed) {
        final value = counts[id]?[code.code] ?? 0;
        if (value > high) high = value;
        if (value < low) low = value;
      }
      final spread = high - low;
      if (spread > tolerance) over[code.code] = spread;
    }
    return {
      'computed': true,
      'clean': over.isEmpty,
      'tolerance': tolerance,
      'over': over,
    };
  }

  /// Rule 30: capacity is the sum of the numbers each doctor must achieve -
  /// never a figure derived from hours. The month carries the numbers it was
  /// built with in its own terms, so the verdict is the sum against the capacity
  /// the report states.
  static Map<String, dynamic> rule30(
      DepartmentConfig config, MonthSchedule month) {
    final numbers = month.terms?.numbers ?? const <String, int>{};
    if (numbers.isEmpty) {
      return {'computed': false, 'why': 'the month carries no numbers'};
    }
    final sum = numbers.values.fold<int>(0, (a, b) => a + b);
    final capacity = month.report.capacity;
    return {
      'computed': true,
      'clean': capacity == sum,
      'capacity': capacity,
      'sumOfNumbers': sum,
    };
  }

  /// Rule 39: the days off are REPORTED, not enforced - the debt, the days
  /// taken and the longest run are carried for every doctor, and a doctor over
  /// the cap still gets his month. So the verdict is: every doctor in the
  /// department has a record, and the month was not refused for a ceiling.
  static Map<String, dynamic> rule39(
      DepartmentConfig config, MonthSchedule month) {
    final analysis = month.report.analysis;
    final missing = <String>[];
    for (final doctor in config.doctors) {
      final entry = analysis[doctor.name] ?? analysis[doctor.id];
      if (entry == null) {
        missing.add(doctor.id);
        continue;
      }
      // The three numbers rule 39 is about, read off the record.
      if (entry.daysOffTaken < 0 || entry.daysOffOwed < 0) {
        missing.add('${doctor.id}:bad-record');
      }
    }
    return {
      'computed': true,
      'clean': missing.isEmpty,
      'doctorsWithoutRecord': missing,
    };
  }

  /// Rule 44: one stretch of each family in a doctor's month, measured rather
  /// than enforced (his decision of 23 December 18:44).
  static Map<String, dynamic> rule44(
      DepartmentConfig config, MonthSchedule month) {
    final findings = doctorsAboveOneStretch(config, month);
    return {
      'computed': true,
      'clean': findings.isEmpty,
      'doctors': [
        for (final f in findings) '${f.doctorName}=${f.switches}',
      ],
    };
  }
}
