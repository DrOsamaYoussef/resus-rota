/// Every month's numbers, before and after a change, as one table and a diff.
///
///     flutter test --dart-define=ROTA_DUMP_DIR=build/dumps-before <files>
///     flutter test --dart-define=ROTA_DUMP_DIR=build/dumps-after  <files>
///     dart run tool/month_numbers_dump.dart build/dumps-before build/dumps-after
///
/// Rule 73 item 4 changed what a leave does to a month's number. The change is
/// allowed to move a number on a month a leave was approved on, and on nothing
/// else: a month no leave touched must read exactly as it did. That is not
/// something the code can be argued into - it is a diff over every month the
/// suite builds, which is what this prints.
///
/// The dump is written by the engine (`lib/src/engine/corpus_dump.dart`), so
/// this file counts what the engine recorded and never re-derives a number.
/// Each side is keyed by the dump's own file name, because the same department
/// and month is built more than once with different seeds and a key of
/// department+month would silently keep only the last one.
library;

import 'dart:convert';
import 'dart:io';

Map<String, Map<String, dynamic>> _load(String dir) {
  final folder = Directory(dir);
  if (!folder.existsSync()) {
    stderr.writeln('no dump at $dir - run the tests with '
        '--dart-define=ROTA_DUMP_DIR=$dir first');
    exit(2);
  }
  final out = <String, Map<String, dynamic>>{};
  for (final f in folder.listSync().whereType<File>()) {
    if (!f.path.endsWith('.json')) continue;
    final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
    out[f.uri.pathSegments.last] = j;
  }
  return out;
}

void main(List<String> args) {
  if (args.length < 2) {
    stderr.writeln('usage: dart run tool/month_numbers_dump.dart '
        '<before-dir> <after-dir>');
    exit(2);
  }
  final before = _load(args[0]);
  final after = _load(args[1]);
  final names = {...before.keys, ...after.keys}.toList()..sort();

  var identical = 0;
  final changed = <String>[];
  final missing = <String>[];
  for (final name in names) {
    final b = before[name];
    final a = after[name];
    if (b == null || a == null) {
      missing.add('$name (${b == null ? 'only after' : 'only before'})');
      continue;
    }
    final bn = (b['numbers'] as Map?) ?? const {};
    final an = (a['numbers'] as Map?) ?? const {};
    final doctors = {...bn.keys.map((k) => '$k'), ...an.keys.map((k) => '$k')}
        .toList()
      ..sort();
    final rows = <String>[];
    for (final d in doctors) {
      if (bn[d] == an[d]) continue;
      rows.add('$d ${bn[d]} -> ${an[d]}');
    }
    if (rows.isEmpty) {
      identical++;
      continue;
    }
    changed.add('${b['department']} ${b['year']}-${b['month']}: '
        '${rows.join(', ')}');
  }

  stdout.writeln('months compared: ${names.length}');
  stdout.writeln('identical: $identical');
  stdout.writeln('changed: ${changed.length}');
  stdout.writeln('missing on one side: ${missing.length}');
  for (final c in changed) {
    stdout.writeln('  CHANGED $c');
  }
  for (final m in missing) {
    stdout.writeln('  MISSING $m');
  }
  // A diff that finds a change is not a failure of the tool: the change is the
  // answer. The exit code says only whether the two sides were comparable.
  if (missing.isNotEmpty) exit(1);
}
