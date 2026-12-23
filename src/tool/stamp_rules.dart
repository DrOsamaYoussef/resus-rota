// Writes lib/src/build_stamp.dart from the rules text this build ships.
//
// The rules document of version 1.15 publishes its own hashed block: everything
// between its BEGIN and END markers, 279 lines, whitespace-collapsed per line,
// joined by a single newline, UTF-8, SHA-256. This build carries that block
// unaltered as assets/rules/rules-v1.15.txt, so there is nothing to regroup and
// nothing to re-derive - the tool recomputes the hash over the shipped bytes and
// refuses to stamp a build whose text does not reproduce it.
//
// Three numbers, and they mean different things:
//   rulesSha256              the hash recomputed here from the shipped block.
//   rulesReferenceSha256     the hash the document declares for itself.
//   shippedBytesSha256       the sha256 of the exact file, so a changed byte is
//                            caught even if a future recipe would not notice.
//
// The numbering check is deliberately strict, because the export names the trap:
// 73 lines in the document have the shape of a rule heading and 72 of them are
// rules. "2. Engine and verification mechanism v1.0" is a section heading that
// sits after rule 72 and looks exactly like a rule 2. A parser that counts it
// finds a duplicate and a rule count of 66, and that build must fail rather than
// write a hash. Arabic-Indic digits inside rule 33's own list are not headings
// and are never read as rules.
//
//   dart run tool/stamp_rules.dart
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

/// The version and hash this build is stamped against. Both come from the
/// document's own face, and both are checked against the shipped text below.
const String rulesVersion = '1.15';
const String declaredReference =
    '5449f548d0c13cf60c300f98b9fbed79c7b1827e40f5081e72e2b8bd554aa81d';

const String rulesAsset = 'assets/rules/rules-v1.15.txt';
const int expectedRules = 72;
const int expectedSettings = 38;
const int expectedLines = 279;
const int expectedBytes = 49253;

String collapse(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

void main() {
  final file = File(rulesAsset);
  if (!file.existsSync()) {
    stderr.writeln('rules text not found: ${file.path}');
    exit(1);
  }
  final bytes = file.readAsBytesSync();
  final text = utf8.decode(bytes);
  final shipped = sha256.convert(bytes).toString();

  final lines = text.split('\n');
  // A trailing newline at the end of the file is not a line of the block.
  while (lines.isNotEmpty && lines.last.trim().isEmpty) {
    lines.removeLast();
  }
  final collapsed = [for (final line in lines) collapse(line)];
  final body = collapsed.join('\n');
  final canonical = sha256.convert(utf8.encode(body)).toString();

  final problems = <String>[];
  if (collapsed.length != expectedLines) {
    problems.add('${collapsed.length} lines, expected $expectedLines');
  }
  final bodyBytes = utf8.encode(body).length;
  if (bodyBytes != expectedBytes) {
    problems.add('$bodyBytes bytes, expected $expectedBytes');
  }
  if (canonical != declaredReference) {
    problems.add('the shipped text hashes to $canonical, not $declaredReference');
  }

  // Rule headings: ASCII digits only, a full stop, a space. A number already
  // seen is a duplicate, and the mechanism section heading is the one heading
  // that is not a rule.
  final seen = <int>{};
  final duplicates = <String>[];
  final nonRules = <String>[];
  for (final line in collapsed) {
    final m = RegExp(r'^([0-9]+)\. ').firstMatch(line);
    if (m == null) continue;
    final n = int.parse(m.group(1)!);
    if (seen.contains(n)) {
      if (line.startsWith('2. Engine and verification mechanism')) {
        nonRules.add(line);
      } else {
        duplicates.add(line);
      }
      continue;
    }
    seen.add(n);
  }
  final numbers = seen.toList()..sort();
  if (numbers.length != expectedRules) {
    problems.add('${numbers.length} rules found, expected $expectedRules');
  }
  for (var i = 0; i < numbers.length; i++) {
    if (numbers[i] != i + 1) {
      problems.add('the rules are not 1..$expectedRules in order');
      break;
    }
  }
  if (duplicates.isNotEmpty) {
    problems.add('duplicate rule headings: ${duplicates.join(' | ')}');
  }
  if (nonRules.length != 1) {
    problems.add('expected exactly one section heading that is not a rule, '
        'found ${nonRules.length}');
  }

  final settings = collapsed.where((l) => RegExp(r'^S[0-9]+ ').hasMatch(l)).length;
  if (settings != expectedSettings) {
    problems.add('$settings settings rows, expected $expectedSettings');
  }

  if (problems.isNotEmpty) {
    stderr.writeln('the rules text cannot be stamped: ${problems.join('; ')}');
    exit(1);
  }

  final pubspec = File('pubspec.yaml').readAsStringSync();
  final appVersion =
      RegExp(r'^version:\s*(\S+)', multiLine: true).firstMatch(pubspec)?.group(1) ??
          '0.0.0';
  final now = DateTime.now();
  final builtAt = '${now.year.toString().padLeft(4, '0')}-'
      '${now.month.toString().padLeft(2, '0')}-'
      '${now.day.toString().padLeft(2, '0')}';

  final out = StringBuffer()
    ..writeln('// GENERATED by tool/stamp_rules.dart from $rulesAsset')
    ..writeln('// - do not edit by hand.')
    ..writeln()
    ..writeln('/// What this build is, and which rules it was built against.')
    ..writeln('class BuildStamp {')
    ..writeln("  static const String appVersion = '$appVersion';")
    ..writeln("  static const String rulesVersion = '$rulesVersion';")
    ..writeln("  static const String rulesAsset = '$rulesAsset';")
    ..writeln('  /// The hash recomputed from the shipped block, exactly as the')
    ..writeln('  /// document defines it, so a head can compare it with the')
    ..writeln('  /// document face.')
    ..writeln("  static const String rulesSha256 = '$canonical';")
    ..writeln('  /// The hash the rules document declares for its own text.')
    ..writeln("  static const String rulesReferenceSha256 = '$declaredReference';")
    ..writeln('  /// False when the shipped text and the document disagree. The')
    ..writeln('  /// build gate fails on false; nothing writes a hash it did not')
    ..writeln('  /// recompute.')
    ..writeln('  static const bool rulesHashMatchesDocument = '
        '${canonical == declaredReference};')
    ..writeln('  /// The sha256 of the exact file this build ships.')
    ..writeln("  static const String shippedBytesSha256 = '$shipped';")
    ..writeln('  static const int ruleCount = ${numbers.length};')
    ..writeln('  static const int settingRows = $settings;')
    ..writeln('  static const int rulesLines = ${collapsed.length};')
    ..writeln("  static const String builtAt = '$builtAt';")
    ..writeln('}');
  File('lib/src/build_stamp.dart').writeAsStringSync(out.toString());

  stdout.writeln('rules $rulesVersion · canonical $canonical · '
      'declared $declaredReference · ${numbers.length} rules · '
      '$settings settings rows · ${collapsed.length} lines · shipped $shipped');
}
