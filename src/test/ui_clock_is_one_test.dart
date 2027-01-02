// One screen must not read two clocks.
//
// 2 January 2027: three failures in one family. Today's card was handed a clock
// (`ResusRotaApp(now: ...)`), the month tab beside it read `DateTime.now()`
// directly, and a screen held on 31 December 2026 printed "Thu 31 December"
// above "January 2027". The same bug came back three times because each fix
// moved one call site, so the rule is enforced here instead of remembered.
//
// The one allowed read is `lib/src/ui/clock.dart`: `appNow()` is where the
// interface asks for the time, and `setUiClockForTest` is how a test pins it.
// Everything else under src/lib/src/ui/ must call `appNow()`.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the interface reads one clock', () {
    final dir = Directory('lib/src/ui');
    expect(dir.existsSync(), isTrue,
        reason: 'run from the package root: lib/src/ui is not here');
    const allowed = 'lib/src/ui/clock.dart';
    final hits = <String>[];
    for (final entity in dir.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(r'\', '/');
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        // The code half of the line: a comment that mentions the call is prose,
        // not a read.
        final code = lines[i].split('//').first;
        if (!code.contains('DateTime.now(')) continue;
        if (path == allowed) continue;
        hits.add('$path:${i + 1}: ${lines[i].trim()}');
      }
    }
    expect(hits, isEmpty,
        reason: 'the interface reads the wall clock in more than one place. '
            'Call appNow() from lib/src/ui/clock.dart instead:\n'
            '${hits.join('\n')}');
  });
}
