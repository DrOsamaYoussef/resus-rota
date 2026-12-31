import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:resus_rota/src/engine/month_engine.dart';
import 'package:resus_rota/src/model/model.dart';

/// A host that is not ready yet.
///
/// From 22 Dec the engine answers 503 with {"status":"waking",
/// "retryAfterSeconds":5} and a Retry-After header while its container comes
/// up, instead of an error page. That is the engine asking to be asked again.
/// Treating it as a failure is what turns a cold start into a provisional month
/// on the offline scaffold - the head gets a month that is not the engine's and
/// a sentence that says the engine could not be reached, when it was answering
/// all along.

DepartmentConfig _department() => DepartmentConfig(
      id: 'dept-ed',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Alpha',
      headTitle: 'Consultant',
      weekendDays: const [5, 6],
      coverage: const {
        1: ['A', 'B*'],
        2: ['A', 'B*'],
        3: ['A', 'B*'],
        4: ['A', 'B*'],
        5: ['A', 'B*'],
        6: ['A', 'B*'],
        7: ['A', 'B*'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', label: 'Morning', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'B*', label: 'Late', startMin: 19 * 60, endMin: 3 * 60),
      ],
      rules: const DeptRules(minRestHours: 11),
      doctors: const [
        Doctor(id: 'd1', name: 'Dr One', targetShifts: 12),
        Doctor(id: 'd2', name: 'Dr Two', targetShifts: 12),
      ],
    );

/// Answers a scripted sequence: each entry is one response; the last entry is
/// repeated once the script runs out.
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

http.Response _waking() => http.Response(
      '{"status":"waking","retryAfterSeconds":0}',
      503,
      headers: const {'retry-after': '0', 'content-type': 'application/json'},
    );

void main() {
  test('a waking engine is asked again, and the month is the engine\'s own',
      () async {
    final client = _ScriptedClient([
      (_) => _waking(),
      (_) => _waking(),
      (_) => http.Response(
            '{"jobId":"job-1"}',
            202,
            headers: const {'content-type': 'application/json'},
          ),
      // The engine's answer carries its own proof: since the gate in
      // month_engine.dart, a result that does not say it was proven is not a
      // month at all, and this test is about the waking retry, not about a
      // month that came back unproven.
      (_) => http.Response(
            '{"status":"done","result":{"status":"OPTIMAL","proven":true,'
            '"assignments":['
            '{"date":"2026-12-01","code":"A","doctorId":"d1"},'
            '{"date":"2026-12-01","code":"B*","doctorId":"d2"}],'
            '"solverVersion":"cpsat-1","seed":202612}}',
            200,
            headers: const {'content-type': 'application/json'},
          ),
    ]);

    final engine = RemoteEngine(Uri.parse('https://engine.test'), client: client,
        pollInterval: const Duration(milliseconds: 1));
    final month = await engine.generate(_department(), 2026, 12);

    expect(month.provisional, isFalse);
    expect(month.solverVersion, isNot('local-greedy-1'));
    expect(month.days['2026-12-01']!.map((s) => s.code).toList(), ['A', 'B*']);
    // two refusals, the job, then the poll: the engine was asked three times,
    // not given up on after the first 503.
    expect(client.calls, greaterThanOrEqualTo(3));
  });

  test('a host that never wakes is still a failure, and it is said plainly',
      () async {
    final client = _ScriptedClient([(_) => _waking()]);
    final engine = RemoteEngine(Uri.parse('https://engine.test'),
        client: client,
        // The production budget is 90 s; a test spends it in a moment. What is
        // being measured is the shape - one budget ends the loop, not a count of
        // retries - not the number 90.
        wakeBudget: const Duration(milliseconds: 150));
    await expectLater(
      engine.generate(_department(), 2026, 12),
      throwsA(isA<EngineUnavailable>()
          .having((e) => e.message, 'message',
              contains('the engine did not wake in time'))
          .having((e) => e.retryable, 'retryable', isTrue)
          .having((e) => e.wakeBudgetSpent, 'wakeBudgetSpent', isTrue)),
    );
    // This used to assert six calls - the first ask and five retries. Main
    // replaced that contract on 31 December: the loop ends when the budget is
    // spent, not when a retry count runs out, so the count is now whatever fits
    // inside the budget and the assertion is the ending, not the number.
    expect(client.calls, greaterThanOrEqualTo(1));
    expect(client.calls, lessThanOrEqualTo(6));
  });
}
