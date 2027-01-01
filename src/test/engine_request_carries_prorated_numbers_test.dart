// The request the app actually sends, captured at the socket boundary.
//
// The owner's package of 1 January 2027 changed the app so the numbers are
// prorated ONCE, in the app, and the engine is told so. This test does not read
// the source: it puts a client in front of RemoteEngine, lets the real generate()
// path build the request, and keeps the body that would have gone to the engine.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:resus_rota/src/engine/month_engine.dart';
import 'package:resus_rota/src/model/model.dart';

void main() {
  test('the request says the numbers are already prorated, and carries them',
      () async {
    final cfg = DepartmentConfig.fromJson(
        jsonDecode(File('test/data/server_answer_config.json').readAsStringSync())
            as Map<String, dynamic>);

    Map<String, dynamic>? sent;
    final client = MockClient((request) async {
      sent = jsonDecode(request.body) as Map<String, dynamic>;
      // Stop the route here: the point is the request, not the answer.
      return http.Response('{"error":"the test stops at the request"}', 400);
    });

    final engine =
        RemoteEngine(Uri.parse('https://engine.example'), client: client);
    try {
      await engine.generate(cfg, 2027, 1);
    } on Object {
      // The 400 above ends the route on purpose.
    }

    expect(sent, isNotNull, reason: 'the engine was asked for a month');
    final body = sent!;
    final rules = (body['config'] as Map)['rules'] as Map;
    final targets = [
      for (final d in (body['config'] as Map)['doctors'] as List)
        {'id': d['id'], 'targetShifts': d['targetShifts']}
    ];
    // ignore: avoid_print
    print('REQUEST year=${body['year']} month=${body['month']} '
        'targetsAlreadyProrated=${rules['targetsAlreadyProrated']} '
        'targets=$targets');

    expect(rules['targetsAlreadyProrated'], isTrue,
        reason: 'the app reduced the numbers, so the engine must not reduce '
            'them again');
    expect(targets, isNotEmpty);
  });
}
