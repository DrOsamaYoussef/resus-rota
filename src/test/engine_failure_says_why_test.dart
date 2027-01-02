import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/engine/engine_route.dart';

/// A failed engine call must say what failed.
///
/// On 21 Dec the app turned every failure into one sentence, "the engine could
/// not be reached", whether the host was dead, the request timed out, or the
/// engine answered 400 with its own reason. The head then spent an evening
/// guessing which of the three it was. The route keeps each path's own words
/// now, and the screen shows them beside its own sentence.
void main() {
  test('each path that cannot answer keeps its own words', () async {
    // Both engines have to be askable for both sets of words to arrive: the
    // device path is only asked when its engine is proven to be the server's.
    final route = EngineRoute(
      hasServer: true,
      identity: const EngineIdentity(device: 'x', server: 'x'),
      run: (path) async => path == EnginePath.server
          ? const EngineAttempt.unavailable(
              'server said 400: bad request: fixed assignment 1 does not work weekends')
          : const EngineAttempt.unavailable('the device solver did not start'),
    );

    final result = await route.build();

    expect(result.month, isNull);
    expect(result.unavailableReason, contains('server said 400'));
    expect(result.unavailableReason, contains('does not work weekends'));
    expect(result.unavailableReason, contains('the device solver did not start'));
  });

  test('a refusal is still a refusal, with the engine body on it', () async {
    final route = EngineRoute(
      hasServer: true,
      run: (path) async =>
          const EngineAttempt.refused('bad request: config is required'),
    );

    final result = await route.build();

    expect(result.month, isNull);
    expect(result.refusal, contains('config is required'));
  });
}
