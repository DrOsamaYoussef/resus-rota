import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:resus_rota/src/engine/month_engine.dart';
import 'package:resus_rota/src/model/model.dart';

/// What the app does when the engine answers and says no.
///
/// Found on the live build, 22 Dec 02:20, by the test sweep: a 400 from the
/// engine - the engine's own refusal, with its reason in the body - was turned
/// into "the engine could not be reached", the route fell through to the
/// offline scaffold, and a provisional month was saved instead. The engine's
/// reason never reached the head. Worse, the sentence it tried to build named a
/// fixed shift whether or not the request had one, so on a request with no
/// fixed assignment the message itself threw `Bad state: No element` and even
/// the fallback sentence was a Dart internal string.
///
/// Rule 46 and M1: a build that would break a rule is refused and the rule is
/// named; a breach is a warning the head may pass with a written reason, but a
/// request that contradicts itself is answered, not replaced with another month.

DepartmentConfig _department({List<Pin> pins = const []}) {
  return DepartmentConfig(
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
    doctors: [
      Doctor(id: 'd1', name: 'Dr One', targetShifts: 12, pins: pins),
      const Doctor(id: 'd2', name: 'Dr Two', targetShifts: 12),
    ],
  );
}

/// A server that answers once with a fixed status and body.
class _AnsweringClient extends http.BaseClient {
  final int status;
  final String body;
  _AnsweringClient(this.status, this.body);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode(body)),
      status,
      headers: const {'content-type': 'application/json'},
      request: request,
    );
  }
}

RemoteEngine _engine(int status, String body) => RemoteEngine(
      Uri.parse('https://engine.test'),
      client: _AnsweringClient(status, body),
    );

const _coverRefusal =
    '{"error":"bad request: cover has 3 posts on 2026-12-01 but only 2 doctors are available"}';

void main() {
  test('a 400 is the engine refusing: its reason travels as a refusal', () async {
    await expectLater(
      _engine(400, _coverRefusal).generate(_department(), 2026, 12),
      throwsA(isA<EngineRefused>().having(
          (e) => e.message, 'message', contains('only 2 doctors are available'))),
    );
  });

  test('a 400 on a request with no fixed shift never claims one, and never '
      'throws a Dart internal error', () async {
    String? said;
    try {
      await _engine(400, _coverRefusal).generate(_department(), 2026, 12);
    } on EngineRefused catch (e) {
      said = e.message;
    } on Object catch (e) {
      fail('a refusal must arrive as EngineRefused, not ${e.runtimeType}: $e');
    }
    expect(said, isNotNull);
    expect(said, contains('only 2 doctors are available'));
    expect(said, isNot(contains('fixed shift')));
    expect(said, isNot(contains('Bad state')));
  });

  test('a 400 on a request that does carry a fixed shift still names it',
      () async {
    final config = _department(
      pins: const [Pin(date: '2026-12-04', code: 'A')],
    );
    String? said;
    try {
      await _engine(400, _coverRefusal).generate(config, 2026, 12);
    } on EngineRefused catch (e) {
      said = e.message;
    }
    expect(said, isNotNull);
    expect(said, contains('fixed shift cannot hold'));
    expect(said, contains('2026-12-04'));
    expect(said, contains('Dr One'));
    expect(said, contains('only 2 doctors are available'));
  });

  test('a 500 is still an unreachable engine, not a refusal', () async {
    await expectLater(
      _engine(500, 'internal error').generate(_department(), 2026, 12),
      throwsA(isA<EngineUnavailable>()),
    );
  });
}
