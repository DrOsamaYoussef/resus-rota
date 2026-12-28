// Writes lib/src/build_stamp.dart from the rules text this build ships.
//
// The asset is discovered, not named: assets/rules must hold exactly one
// rules-v<version>.txt, and the version in its file name must be the version
// the document it carries states. A build that shipped two texts, or a text
// under a name that disagrees with it, is refused here rather than on the
// About screen three deploys later.
//
// The document declares the hash of its own text. That declaration lives beside
// the asset in <asset>.declared, because a hash the generator could invent is a
// hash that can agree with anything:
//   version: 1.17
//   sha256:  <the hash the document declares for its own text>
//
// Three numbers, and they mean different things:
//   rulesSha256           the hash recomputed here from the shipped block.
//   rulesReferenceSha256  the hash the document declares for itself.
//   shippedBytesSha256    the sha256 of the exact file, so a changed byte is
//                         caught even if the block would hash the same.
// builtAt is the day the stamp was generated, which in CI is the day it was
// built. It is not the day the rules changed.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

String collapse(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

Never _refuse(String why) {
  stderr.writeln('the rules text cannot be stamped: $why');
  exit(1);
}

void main() {
  final dir = Directory('assets/rules');
  if (!dir.existsSync()) _refuse('no assets/rules directory');

  final candidates = dir
      .listSync()
      .whereType<File>()
      .where((f) => RegExp(r'rules-v[0-9][0-9.]*\.txt$').hasMatch(f.path))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  if (candidates.isEmpty) _refuse('no rules-v<version>.txt in assets/rules');

  // The newest text is the one the build is written against. An older file may
  // stay beside it - the document that superseded it is still the document some
  // month was judged by - but two files claiming the same version is a
  // contradiction nobody can resolve by looking at the names.
  int compareVersions(String a, String b) {
    final pa = a.split('.').map(int.parse).toList();
    final pb = b.split('.').map(int.parse).toList();
    for (var i = 0; i < (pa.length < pb.length ? pa.length : pb.length); i++) {
      if (pa[i] != pb[i]) return pa[i].compareTo(pb[i]);
    }
    return pa.length.compareTo(pb.length);
  }

  final byVersion = <String, File>{};
  for (final f in candidates) {
    final v = RegExp(r'rules-v([0-9][0-9.]*)\.txt$').firstMatch(f.path)!.group(1)!;
    if (byVersion.containsKey(v)) {
      _refuse('two rules texts both claim v$v: '
          '${byVersion[v]!.path} and ${f.path}');
    }
    byVersion[v] = f;
  }
  final newest = byVersion.keys.reduce((a, b) => compareVersions(a, b) >= 0 ? a : b);
  final file = byVersion[newest]!;
  final versionFromName = newest;

  final sidecar = File('${file.path}.declared');
  if (!sidecar.existsSync()) {
    _refuse('${sidecar.path} is missing: it must state the version the '
        'document carries and the hash it declares for its own text');
  }
  final declared = <String, String>{};
  for (final line in sidecar.readAsLinesSync()) {
    final trimmed = line.trim();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    final i = trimmed.indexOf(':');
    if (i > 0) {
      declared[trimmed.substring(0, i).trim()] = trimmed.substring(i + 1).trim();
    }
  }
  final versionInDocument = declared['version'];
  final declaredReference = declared['sha256'];
  if (versionInDocument == null || declaredReference == null) {
    _refuse('${sidecar.path} must carry both "version:" and "sha256:"');
  }
  if (versionInDocument != versionFromName) {
    _refuse('the file is named v$versionFromName but the document it carries '
        'says v$versionInDocument');
  }

  final bytes = file.readAsBytesSync();
  final text = utf8.decode(bytes);
  final shipped = sha256.convert(bytes).toString();

  // A version the text states about itself is checked; a text that states none
  // is not a contradiction. The canonical block of v1.18 carries no version
  // marker at all - the version lives on the document's face, outside the
  // hashed block - so demanding one would fail a text that is exactly right.
  final stated = RegExp(r'\b[Vv]ersion[:\s]+v?([0-9]+\.[0-9]+)').firstMatch(text);
  if (stated != null && stated.group(1) != versionInDocument) {
    _refuse('the text states version ${stated.group(1)} but the name and the '
        'sidecar say v$versionInDocument');
  }

  final lines = text.split('\n');
  // A trailing newline at the end of the file is not a line of the block.
  while (lines.isNotEmpty && lines.last.trim().isEmpty) {
    lines.removeLast();
  }
  final collapsed = [for (final line in lines) collapse(line)];
  final body = collapsed.join('\n');
  final canonical = sha256.convert(utf8.encode(body)).toString();

  final problems = <String>[];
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
  for (var i = 0; i < numbers.length; i++) {
    if (numbers[i] != i + 1) {
      problems.add('the rules are not 1..${numbers.length} in order');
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

  final settings =
      collapsed.where((l) => RegExp(r'^S[0-9]+ ').hasMatch(l)).length;

  if (problems.isNotEmpty) _refuse(problems.join('; '));

  final pubspec = File('pubspec.yaml').readAsStringSync();
  final appVersion = RegExp(r'^version:\s*(\S+)', multiLine: true)
          .firstMatch(pubspec)
          ?.group(1) ??
      '0.0.0';
  final now = DateTime.now();
  final builtAt = '${now.year.toString().padLeft(4, '0')}-'
      '${now.month.toString().padLeft(2, '0')}-'
      '${now.day.toString().padLeft(2, '0')}';

  final out = StringBuffer()
    ..writeln('// GENERATED by tool/stamp_rules.dart from ${file.path}')
    ..writeln('// - do not edit by hand.')
    ..writeln()
    ..writeln('/// What this build is, and which rules it was built against.')
    ..writeln('class BuildStamp {')
    ..writeln("  static const String appVersion = '$appVersion';")
    ..writeln("  static const String rulesVersion = '$versionInDocument';")
    ..writeln("  static const String rulesAsset = '${file.path}';")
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
  // A generated file is not a home for hand-written code. On 27 December 2026 a
  // `BootTiming` class was written into this file by hand; the first time the
  // stamp was regenerated for a new rule text it was wiped, and main.dart,
  // settings.dart and a test stopped compiling. So the tool refuses to overwrite
  // a file that carries anything but the class it generates.
  final target = File('lib/src/build_stamp.dart');
  if (target.existsSync()) {
    final existing = target.readAsStringSync();
    final extra = RegExp(r'^class ([A-Za-z0-9_]+)', multiLine: true)
        .allMatches(existing)
        .map((m) => m.group(1)!)
        .where((name) => name != 'BuildStamp')
        .toList();
    if (extra.isNotEmpty) {
      _refuse('${target.path} carries ${extra.join(", ")} besides BuildStamp; '
          'hand-written code belongs in its own file, not in a generated one');
    }
  }
  target.writeAsStringSync(out.toString());

  stdout.writeln('rules $versionInDocument · canonical $canonical · '
      'declared $declaredReference · ${numbers.length} rules · '
      '$settings settings rows · ${collapsed.length} lines · shipped $shipped');
}
