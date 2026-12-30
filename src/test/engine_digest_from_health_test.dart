// The app has to be able to prove its engine is the server's before it builds a
// month offline. That proof starts here: /health reports the engine file's own
// digest, and the client reads it without ever throwing at the screen.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:resus_rota/src/engine/month_engine.dart';

void main() {
  test('the engine digest is read from /health', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/health');
      return http.Response(
          jsonEncode({'ok': true, 'engineDigest': 'abc123def456'}), 200);
    });
    final engine =
        RemoteEngine(Uri.parse('https://engine.example.com'), client: client);
    expect(await engine.fetchEngineDigest(), 'abc123def456');
  });

  test('a health body without engineDigest falls back to sourceDigest', () async {
    final client = MockClient((request) async => http.Response(
        jsonEncode({'ok': true, 'sourceDigest': '999999999999'}), 200));
    final engine =
        RemoteEngine(Uri.parse('https://engine.example.com'), client: client);
    expect(await engine.fetchEngineDigest(), '999999999999');
  });

  test('a server that cannot answer gives null, never an exception', () async {
    final waking = MockClient(
        (request) async => http.Response(jsonEncode({'status': 'waking'}), 503));
    final engine =
        RemoteEngine(Uri.parse('https://engine.example.com'), client: waking);
    expect(await engine.fetchEngineDigest(), isNull);

    final broken = MockClient((request) async => throw Exception('offline'));
    final engine2 =
        RemoteEngine(Uri.parse('https://engine.example.com'), client: broken);
    expect(await engine2.fetchEngineDigest(), isNull);
  });
}
