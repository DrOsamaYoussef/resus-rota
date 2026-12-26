// The rules gate: one script, one place for the fixtures, one table.
//
// It reads every department fixture in assets/fixtures, builds a month for each,
// runs the validator on the month, and prints - per rule - how many fixtures
// passed, how many failed, and the names of the fixtures that failed. The count
// is whatever the directory holds: there is no magic number in here, and a gate
// that printed one would be reporting a number nobody can trace.
//
//   dart run tool/rules_gate.dart [--year 2027] [--month 1] [--seed 202701]
//                                 [--fixtures assets/fixtures] [--verbose]
//
// Exit 0 when every fixture builds and no hard rule carries a breach; 1 when a
// fixture fails to build or a hard rule fails; 2 on a usage error. A broken gate
// must never be mistaken for a passing one.
import 'dart:convert';
import 'dart:io';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/validation/validator.dart';

void main(List<String> argv) {
  var year = 2027;
  var month = 1;
  var seed = 202701;
  var dir = 'assets/fixtures';
  var verbose = false;
  for (var i = 0; i < argv.length; i++) {
    final arg = argv[i];
    String value() {
      if (i + 1 >= argv.length) {
        stderr.writeln('rules gate: $arg needs a value');
        exit(2);
      }
      return argv[++i];
    }

    switch (arg) {
      case '--year':
        year = int.parse(value());
      case '--month':
        month = int.parse(value());
      case '--seed':
        seed = int.parse(value());
      case '--fixtures':
        dir = value();
      case '--verbose':
        verbose = true;
      default:
        stderr.writeln('rules gate: unknown option $arg');
        exit(2);
    }
  }

  final folder = Directory(dir);
  if (!folder.existsSync()) {
    stderr.writeln('rules gate: no fixtures directory at $dir');
    exit(2);
  }
  final files = folder
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.json'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  if (files.isEmpty) {
    stderr.writeln('rules gate: $dir holds no .json fixture');
    exit(2);
  }

  final fixtures = <String>[];
  final verdicts = <String, Map<int, RuleResult>>{};
  final built = <String, String>{};
  var failedToBuild = 0;

  for (final file in files) {
    final name = file.uri.pathSegments.last.replaceAll('.json', '');
    fixtures.add(name);
    try {
      final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final config = DepartmentConfig.fromJson(json);
      final schedule = RosterEngine(config, seed: seed).generate(year, month);
      final report = Validator(config).run(schedule);
      verdicts[name] = {for (final r in report.rules) r.rule: r};
      final rep = schedule.report;
      built[name] = 'doctors=${config.doctors.length} '
          'required=${rep.required} filled=${rep.filled} '
          'capacity=${rep.capacity} shortfall=${rep.shortfall}';
    } catch (e) {
      failedToBuild++;
      stdout.writeln('$name: BUILD FAILED - $e');
    }
  }

  stdout.writeln('fixtures: ${fixtures.length} in $dir '
      '(${fixtures.join(", ")})');
  stdout.writeln('month: $year-$month  seed: $seed  engine: $solverVersion');
  for (final name in fixtures) {
    if (built[name] != null) stdout.writeln('  $name: ${built[name]}');
  }
  if (failedToBuild > 0) {
    stdout.writeln('  $failedToBuild of ${fixtures.length} fixtures did not build');
  }

  // Every rule any fixture reported on, in rule order.
  final rules = <int>{};
  for (final map in verdicts.values) {
    rules.addAll(map.keys);
  }
  final ordered = rules.toList()..sort();

  String kindName(RuleKind kind) => switch (kind) {
        RuleKind.hard => 'hard',
        RuleKind.soft => 'soft',
        RuleKind.notEvaluated => 'notEvaluated',
        RuleKind.notImplemented => 'notImplemented',
      };

  final perRule = <int, Map<String, int>>{};
  for (final rule in ordered) {
    final tally = {'pass': 0, 'fail': 0, 'notEvaluated': 0, 'notImplemented': 0};
    final failing = <String>[];
    final kinds = <String>{};
    for (final name in fixtures) {
      final result = verdicts[name]?[rule];
      if (result == null) continue;
      kinds.add(kindName(result.kind));
      if (result.kind == RuleKind.notImplemented) {
        tally['notImplemented'] = tally['notImplemented']! + 1;
      } else if (result.kind == RuleKind.notEvaluated) {
        tally['notEvaluated'] = tally['notEvaluated']! + 1;
      } else if (result.breaches.isEmpty) {
        tally['pass'] = tally['pass']! + 1;
      } else {
        tally['fail'] = tally['fail']! + 1;
        failing.add(name);
      }
    }
    perRule[rule] = tally;
    final title = Validator.titleFor(rule);
    stdout.writeln('rule $rule  ${kinds.join("/")}  '
        'passed ${tally['pass']}/${fixtures.length}  '
        'failed ${tally['fail']}  '
        'notImplemented ${tally['notImplemented']}  '
        'notEvaluated ${tally['notEvaluated']}  - $title');
    if (failing.isNotEmpty) {
      stdout.writeln('    failing: ${failing.join(", ")}');
      if (verbose) {
        for (final name in failing) {
          final result = verdicts[name]![rule]!;
          for (final breach in result.breaches.take(3)) {
            stdout.writeln('      $name: ${breach.detail}');
          }
        }
      }
    }
  }

  final hardFailing = perRule.entries
      .where((e) => e.value['fail']! > 0 && verdicts.values.any((m) =>
          m[e.key]?.kind == RuleKind.hard))
      .map((e) => e.key)
      .toList();
  final implemented = perRule.values
      .where((t) => t['notImplemented']! < fixtures.length)
      .length;
  stdout.writeln('summary: ${ordered.length} rules · '
      '$implemented implemented · '
      '${ordered.length - implemented} not implemented · '
      'hard rules failing: ${hardFailing.isEmpty ? "none" : hardFailing.join(", ")}');
  exit(failedToBuild == 0 && hardFailing.isEmpty ? 0 : 1);
}
