// Rule 3: the code carries no department. A saved department stays data; what
// comes out of the code is any dependence on it.
//
// This one cannot be a month-level assertion, and it does not need his real
// names to work. The defect it catches is any department value written into
// the program at all - a hospital, a head of department, a department name -
// so the test reads lib/src and requires every such literal to be empty or
// built at run time. It fails for the right reason without knowing whose
// department it is: the first non-empty hospital string in the source is the
// finding, whoever's hospital it is.
//
// What it does not cover, stated rather than implied: the rule's second clause,
// that a comment naming one department's months is replaced by the measure it
// stands for, is prose and cannot be asserted by a pattern without inventing
// what the comment should have said. Coverage maps are excluded on purpose -
// lib/src/ui/setup.dart builds them from what he types into the panel, which is
// the data the rule wants to stay data.
//
// Written 22 December 2026 by the rules warden on branch warden/import-screens.
// NOT RUN: no Dart or Flutter toolchain in that lane; the probe runs it.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A value that is empty, or built at run time, is not a department sitting in
/// the code.
bool _isAllowed(String value) =>
    value.trim().isEmpty || value.contains(r'$');

void main() {
  test('no department value is written into the program', () {
    final lib = Directory('lib/src');
    expect(lib.existsSync(), isTrue,
        reason: 'the test reads the source it is protecting');

    final patterns = <String, RegExp>{
      'hospital': RegExp(r"hospital:\s*'([^']*)'"),
      'headName': RegExp(r"headName:\s*'([^']*)'"),
      'department name': RegExp(r"name:\s*'([^']*)'"),
    };

    final offenders = <String>[];
    final files = lib
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final file in files) {
      final source = file.readAsStringSync();
      for (final entry in patterns.entries) {
        for (final match in entry.value.allMatches(source)) {
          final value = match.group(1)!;
          if (_isAllowed(value)) continue;
          offenders.add('${file.path}: ${entry.key} = "$value"');
        }
      }
    }

    expect(offenders, isEmpty,
        reason: 'a department value in the program is the dependence rule 3 '
            'takes out: it belongs in the saved department, not in the code');
  });

  test('the department the app starts from is empty, not an example', () {
    // Rule 2 leans on the same property from the other side: a new department
    // starts blank, so nothing of anyone else's can be inherited by filling in
    // a field he did not notice.
    final setup = File('lib/src/ui/setup.dart').readAsStringSync();
    expect(RegExp(r"name:\s*''").hasMatch(setup), isTrue,
        reason: 'the new department starts with no name');
    expect(RegExp(r"hospital:\s*''").hasMatch(setup), isTrue,
        reason: 'the new department starts with no hospital');
  });
}
