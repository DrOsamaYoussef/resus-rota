// The button comes back when the job is gone.
//
// On 31 December at 06:58 the head pressed generate and the engine's container
// was replaced under the job. His screen kept the spinner and the generate
// button stayed greyed until he reloaded the page. Two things made that happen:
// a lost job looked exactly like a host worth asking again (so the store asked
// three times, each with the client's whole ten-minute budget behind it), and
// the button's own flag was cleared on the line after the await rather than in
// a finally.
//
// These tests pin the first half: a job the server has lost ends the wait with a
// sentence and is not retried.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:resus_rota/src/engine/month_engine.dart';
import 'package:resus_rota/src/model/model.dart';

DepartmentConfig _department() => DepartmentConfig(
      id: 'dept-ed',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Alpha',
      headTitle: 'Consultant',
      weekendDays: const [5, 6],
      coverage: const {
        1: ['A'],
        2: ['A'],
        3: ['A'],
        4: ['A'],
        5: ['A'],
        6: ['A'],
        7: ['A'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', label: 'Morning', startMin: 7 * 60, endMin: 15 * 60),
      ],
      rules: const DeptRules(),
      doctors: const [
        Doctor(id: 'd1', name: 'Dr One', targetShifts: 12),
        Doctor(id: 'd2', name: 'Dr Two', targetShifts: 12),
      ],
    );

class _ScriptedClient extends http.BaseClient {
  final List<http.Response Function(http.BaseRequest)> script;
  int calls = 0;
  _ScriptedClient(this.script);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final index = calls < script.length ? calls : script.length - 1;
    calls++;
    final response = script[index](request);
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode(response.body)),
      response.statusCode,
      headers: response.headers,
      request: request,
    );
  }
}

http.Response _accepted() => http.Response('{"jobId":"job-1"}', 202,
    headers: const {'content-type': 'application/json'});
http.Response _gone() => http.Response('{"status":"unknown"}', 404,
    headers: const {'content-type': 'application/json'});

void main() {
  _wakingBudgetTests();

  test('a job the server has lost stops the wait, says so, and is not retried',
      () async {
    // Accepted, then gone twice: the client resubmits once, as it has since the
    // in-memory job store was found, and the second loss ends it.
    final client = _ScriptedClient([(_) => _accepted(), (_) => _gone()]);
    final engine = RemoteEngine(Uri.parse('https://engine.test'),
        client: client, pollInterval: const Duration(milliseconds: 1));

    final started = DateTime.now();
    await expectLater(
      engine.generate(_department(), 2026, 12),
      throwsA(isA<EngineUnavailable>()
          .having((e) => e.retryable, 'retryable', isFalse)
          .having((e) => e.message, 'message', contains('no longer has this job'))),
    );
    // Two posts and two polls, not a ten-minute wait: the answer is known.
    expect(DateTime.now().difference(started), lessThan(const Duration(seconds: 5)));
  });

  test('a job the server reports as failed is a stop with a sentence, not a code',
      () async {
    final client = _ScriptedClient([
      (_) => _accepted(),
      (_) => http.Response('{"status":"failed"}', 200,
          headers: const {'content-type': 'application/json'}),
    ]);
    final engine = RemoteEngine(Uri.parse('https://engine.test'),
        client: client, pollInterval: const Duration(milliseconds: 1));
    await expectLater(
      engine.generate(_department(), 2026, 12),
      throwsA(isA<EngineUnavailable>()
          .having((e) => e.retryable, 'retryable', isFalse)
          .having((e) => e.message, 'message', contains('nothing was built'))),
    );
  });

  test('a server that stops answering stops the wait well inside the budget',
      () async {
    // Accepted, then every poll throws: the silence bound ends it long before
    // the ten-minute budget would, and it is not worth asking again either.
    final client = _ScriptedClient([
      (_) => _accepted(),
      (_) => throw const SocketishFailure(),
    ]);
    final engine = RemoteEngine(Uri.parse('https://engine.test'),
        client: client,
        pollInterval: const Duration(milliseconds: 1),
        silenceLimit: const Duration(milliseconds: 60));
    final started = DateTime.now();
    await expectLater(
      engine.generate(_department(), 2026, 12),
      throwsA(isA<EngineUnavailable>()
          .having((e) => e.retryable, 'retryable', isFalse)
          .having((e) => e.message, 'message', contains('stopped answering'))),
    );
    expect(DateTime.now().difference(started),
        lessThan(const Duration(seconds: 5)));
  });
}

class SocketishFailure implements Exception {
  const SocketishFailure();
}

// The waking budget: one total, clamped per ask.
void _wakingBudgetTests() {
  http.Response waking(String ask) => http.Response(
        '{"status":"waking","retryAfterSeconds":$ask}',
        503,
        headers: const {'content-type': 'application/json'},
      );

  test('a host that keeps asking for minutes gets only the budget', () async {
    // The server asks for five minutes each time; the budget is 200 ms here,
    // the shape of the 90 s one in production. Before this, the ask was taken
    // as given and five of them were honoured.
    final client = _ScriptedClient([(_) => waking('300')]);
    final engine = RemoteEngine(Uri.parse('https://engine.test'),
        client: client,
        pollInterval: const Duration(milliseconds: 1),
        wakeBudget: const Duration(milliseconds: 200));
    final started = DateTime.now();
    await expectLater(
      engine.generate(_department(), 2026, 12),
      throwsA(isA<EngineUnavailable>()
          .having((e) => e.retryable, 'retryable', isTrue)
          .having((e) => e.wakeBudgetSpent, 'wakeBudgetSpent', isTrue)
          .having((e) => e.message, 'message', contains('did not wake in time'))),
    );
    expect(DateTime.now().difference(started),
        lessThan(const Duration(seconds: 3)),
        reason: 'the budget ends it, not the server\'s five-minute ask');
  });

  test('a host that wakes inside the budget is still asked again', () async {
    final client = _ScriptedClient([
      (_) => waking('0'),
      (_) => _accepted(),
      (_) => http.Response(
            '{"status":"done","result":{"status":"OPTIMAL","proven":true,'
            '"assignments":['
            '{"date":"2026-12-01","code":"A","doctorId":"d1"},'
            '{"date":"2026-12-01","code":"A","doctorId":"d2"}],'
            '"solverVersion":"cpsat-1","seed":202612}}',
            200,
            headers: const {'content-type': 'application/json'},
          ),
    ]);
    final engine = RemoteEngine(Uri.parse('https://engine.test'),
        client: client,
        pollInterval: const Duration(milliseconds: 1),
        wakeBudget: const Duration(seconds: 5));
    final month = await engine.generate(_department(), 2026, 12);
    expect(month.days['2026-12-01']!.length, 2);
  });
}
