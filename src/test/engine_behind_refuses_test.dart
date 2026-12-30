// The phone's engine must be proven current before it builds a month.
//
// On 30 December 2026 the device model was a hand port pinned to an engine from
// before the leave change the head approved. An offline solve would have
// produced a month that disagreed with the server's on the number a doctor on
// leave carries - quietly. These tests are the rule that stops it: unknown is
// not current, a stale engine is a refusal with the reason on screen, and a
// proven engine is still asked.

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/engine_route.dart';
import 'package:resus_rota/src/model/model.dart';

GenerationReport report() => const GenerationReport(required: 0, filled: 0);

MonthSchedule month() => MonthSchedule(
      year: 2027,
      month: 1,
      days: <String, List<Slot>>{},
      report: report(),
      solverVersion: 'device:test',
    );

void main() {
  test('a device engine that differs from the server is not asked', () async {
    final asked = <EnginePath>[];
    final route = EngineRoute(
      hasServer: true,
      identity: const EngineIdentity(device: '821c8d8', server: '2012d681'),
      run: (path) async {
        asked.add(path);
        return EngineAttempt.unavailable('no server');
      },
    );
    final result = await route.build();
    expect(asked.contains(EnginePath.device), isFalse,
        reason: 'the phone must not build a month on an older engine');
    expect(result.month, isNull);
    expect(result.refusal, contains('821c8d8'));
    expect(result.refusal, contains('2012d681'));
  });

  test('an engine nobody can prove current is not current', () async {
    final route = EngineRoute(
      hasServer: false,
      identity: const EngineIdentity(device: '821c8d8', server: null),
      run: (path) async => EngineAttempt.unavailable('no phone'),
    );
    final result = await route.build();
    expect(result.month, isNull);
    expect(result.refusal, isNotNull);
  });

  test('a device engine proven equal to the server is still asked', () async {
    final asked = <EnginePath>[];
    final route = EngineRoute(
      hasServer: false,
      identity: const EngineIdentity(device: 'abc', server: 'abc'),
      run: (path) async {
        asked.add(path);
        if (path == EnginePath.device) return EngineAttempt.month(month());
        return EngineAttempt.unavailable('not this one');
      },
    );
    final result = await route.build();
    expect(asked.first, EnginePath.device);
    expect(result.path, EnginePath.device);
    expect(result.month, isNotNull);
  });
}
