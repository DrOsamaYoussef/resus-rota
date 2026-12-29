/// The rule gate: reads the corpus dump and prints the numbers.
///
///     flutter test --dart-define=ROTA_DUMP_DIR=build/corpus
///     dart run tool/rule_corpus.dart build/corpus
///
/// The dump is written by the engine itself (`lib/src/engine/corpus_dump.dart`),
/// so this file never re-implements a rule: it counts what the engine said.
///
/// The classification is a file the lane keeps, not a guess made here:
/// `tool/corpus_classification.json`, department id -> positive | negative |
/// unclear, with the reason. A department with no entry is reported as unclear
/// and is NOT counted in the positive figures, because a fixture built to fail a
/// rule is evidence about the rule, not against it.
library;

import 'dart:convert';
import 'dart:io';

void main(List<String> args) {
  // Both inputs are read before any work: the classification first, so a
  // missing one is named for what it is instead of the gate stopping on the
  // dump and never reaching it. The guard test measures the classification
  // failure on a machine that has no dump, and before this line it measured the
  // dump instead - which is how a test can be green here and red on a fresh
  // checkout.
  final kept = _classification();

  final dir = args.isNotEmpty ? args.first : 'build/corpus';
  final folder = Directory(dir);
  if (!folder.existsSync()) {
    stderr.writeln('no dump at $dir - run the tests with '
        '--dart-define=ROTA_DUMP_DIR=$dir first');
    exit(2);
  }

  // department -> latest dump for it (a test file may build the same department
  // more than once with different seeds; the gate counts the department once and
  // keeps the worst verdict, because one failing seed is a failing department).
  final worst = <String, Map<String, dynamic>>{};
  final seen = <String, int>{};
  for (final f in folder.listSync().whereType<File>()) {
    if (!f.path.endsWith('.json')) continue;
    final data = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
    final id = data['department'] as String? ?? 'unknown';
    seen[id] = (seen[id] ?? 0) + 1;
    final held = worst[id];
    if (held == null || _dirty(data) && !_dirty(held)) {
      worst[id] = data;
    } else if (held != null && _dirty(data) == _dirty(held)) {
      // keep the one with more failures, so the gate never flatters a department
      if (_failCount(data) > _failCount(held)) worst[id] = data;
    }
  }

  // The dump classifies each fixture from the fixture itself; the hand-kept file
  // (read at the top) only overrides it, and only when the lane has a reason to
  // disagree.
  final classification = <String, String>{
    for (final e in worst.entries)
      e.key: kept[e.key] ?? (e.value['classification'] as String? ?? 'unclear'),
  };
  final rules = ['20', '30', '36', '39', '44'];
  print('corpus: ${worst.length} departments from ${seen.values.fold<int>(0, (a, b) => a + b)} dumps');
  print('');
  print('rule | measured | clean | dirty | clean (positive only)');
  for (final rule in rules) {
    var measured = 0, clean = 0, dirty = 0, posMeasured = 0, posClean = 0;
    for (final entry in worst.entries) {
      final verdict = (entry.value['rules'] as Map)[rule] as Map?;
      if (verdict == null || verdict['computed'] != true) continue;
      measured++;
      final isClean = verdict['clean'] == true;
      if (isClean) {
        clean++;
      } else {
        dirty++;
      }
      if (classification[entry.key] == 'positive') {
        posMeasured++;
        if (isClean) posClean++;
      }
    }
    print('$rule | $measured | $clean | $dirty | $posClean/$posMeasured');
  }

  final dirty = <String>[];
  for (final entry in worst.entries) {
    final failed = <String>[];
    for (final rule in rules) {
      final verdict = (entry.value['rules'] as Map)[rule] as Map?;
      if (verdict != null && verdict['computed'] == true && verdict['clean'] != true) {
        failed.add(rule);
      }
    }
    if (failed.isNotEmpty) {
      dirty.add('${entry.key} [${classification[entry.key] ?? 'unclear'}] '
          'rules ${failed.join(',')}');
    }
  }
  dirty.sort();
  print('');
  print('departments with a failing rule (${dirty.length}):');
  for (final line in dirty) {
    print('  $line');
  }
}

bool _dirty(Map<String, dynamic> data) => _failCount(data) > 0;

int _failCount(Map<String, dynamic> data) {
  var n = 0;
  for (final v in (data['rules'] as Map).values) {
    if (v is Map && v['computed'] == true && v['clean'] != true) n++;
  }
  return n;
}

Map<String, String> _classification() {
  // The path can be pointed elsewhere so the failure below can be tested.
  final path =
      Platform.environment['ROTA_CLASSIFICATION'] ?? 'tool/corpus_classification.json';
  final f = File(path);
  // A missing file used to return {} in silence, and every department then
  // read as `unclear` - so the gate printed zero positives and exited 0. A
  // gate that cannot read its own input has to say so: printing "no department
  // has a problem" when the truth is "the gate cannot classify anything" is
  // the one answer worse than an error.
  if (!f.existsSync()) {
    throw StateError(
        'classification file not found: $path. The gate cannot classify a '
        'department without it, and an empty classification would report every '
        'department as unclear and print zero.');
  }
  final raw = jsonDecode(f.readAsStringSync());
  if (raw is! Map) {
    throw FormatException('classification file $path is not an object');
  }
  return {
    for (final e in raw.entries)
      if (e.value is String) e.key as String: e.value as String
  };
}
