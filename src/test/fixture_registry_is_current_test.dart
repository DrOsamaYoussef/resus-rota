// The fixture registry must match the tree it is committed with.
//
// The gate reports its numbers over a set of departments, and until this
// registry existed nothing in the repo could say which departments those were:
// the set came from a hand-kept table. A registry that is written once and
// never checked is the same table with a different file name, so this test runs
// the check inside the suite: if a department is added, removed, moved to
// another file, or built with another month or seed, the suite says so.
//
// The check lives in tool/fixture_registry.py because it reads the test files
// as text, which is awkward from inside a Dart test process. Written 29
// December 2026.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the fixture registry matches the tree', () {
    final result =
        Process.runSync('python3', ['tool/fixture_registry.py', '--check']);
    expect(result.exitCode, 0,
        reason: 'the registry and the tree disagree:\n'
            '${result.stdout}${result.stderr}');
    expect('${result.stdout}', contains('registry matches the tree'));
  });
}
