// The gate must fail when it cannot read its own classification file.
//
// Until 29 December 2026 `_classification()` returned an empty map when
// tool/corpus_classification.json was missing, and the file was not in the
// repository at all - so the gate reported every department as unclear, printed
// zero positives, and exited 0. A silent zero is the one answer worse than an
// error: it reads as "no department has a problem" when the truth is "the gate
// could not classify anything".
//
// The file is absent on purpose here, through ROTA_CLASSIFICATION, so the test
// measures the failure and not the file.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a missing classification file is an error, not an empty result', () {
    final result = Process.runSync(
      'dart',
      ['run', 'tool/rule_corpus.dart', 'build/corpus'],
      environment: {'ROTA_CLASSIFICATION': '/tmp/no-such-classification.json'},
    );
    expect(result.exitCode, isNot(0),
        reason: 'the gate must not exit 0 when it cannot read its input');
    expect('${result.stderr}',
        contains('classification file not found: /tmp/no-such-classification.json'));
  });
}
