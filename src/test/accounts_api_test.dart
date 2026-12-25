import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:resus_rota/src/accounts/auth_api.dart';

/// The accounts client on its own: what goes on the wire, and what comes back
/// when the service says no.
///
/// The screen is checked separately; these are the facts a screen cannot show -
/// the path, the method, the bearer header, and the difference between a refusal
/// with a sentence and a proxy's 502 with an HTML page.
void main() {
  test('a sign-in posts the email and the password to /auth/login and reads the session', () async {
    late http.Request seen;
    final api = AuthApi(
      baseUrl: 'https://accounts.example/',
      client: MockClient((request) async {
        seen = request;
        return http.Response(
          jsonEncode({'token': 'tok-1', 'expiresAt': '2026-12-26T13:00:00.000Z'}),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );

    final session = await api.login(email: 'head@demo.example', password: 'correct horse battery');

    expect(seen.method, 'POST');
    // The trailing slash on the address does not become a double slash.
    expect(seen.url.toString(), 'https://accounts.example/auth/login');
    final body = jsonDecode(seen.body) as Map<String, dynamic>;
    expect(body['email'], 'head@demo.example');
    expect(body['password'], 'correct horse battery');
    expect(seen.headers['content-type'], contains('application/json'));

    expect(session.token, 'tok-1');
    expect(session.expiresAt.toUtc(), DateTime.utc(2026, 12, 26, 13));
    expect(session.isExpired(DateTime.utc(2026, 12, 26, 12, 59)), isFalse);
    expect(session.isExpired(DateTime.utc(2026, 12, 26, 13)), isTrue,
        reason: 'the moment the service named is the moment the token stops working');
  });

  test('a wrong password is the service sentence, not a status code', () async {
    final api = AuthApi(
      baseUrl: 'https://accounts.example',
      client: MockClient((request) async => http.Response(
            jsonEncode({'error': 'email or password is wrong'}),
            401,
            headers: {'content-type': 'application/json'},
          )),
    );

    await expectLater(
      api.login(email: 'head@demo.example', password: 'wrong'),
      throwsA(isA<AuthError>()
          .having((e) => e.status, 'status', 401)
          .having((e) => e.isUnauthorized, 'isUnauthorized', isTrue)
          .having((e) => e.message, 'message', 'email or password is wrong')),
    );
  });

  test('a refusal that is not JSON is still a refusal with a sentence', () async {
    final api = AuthApi(
      baseUrl: 'https://accounts.example',
      client: MockClient((request) async => http.Response('<html>502 Bad Gateway</html>', 502)),
    );

    await expectLater(
      api.login(email: 'head@demo.example', password: 'whatever-long'),
      throwsA(isA<AuthError>()
          .having((e) => e.status, 'status', 502)
          .having((e) => e.message, 'message', contains('502'))),
    );
  });

  test('who-am-I carries the session token as a bearer', () async {
    late http.Request seen;
    final api = AuthApi(
      baseUrl: 'https://accounts.example',
      client: MockClient((request) async {
        seen = request;
        return http.Response(
          jsonEncode({
            'userId': 'u-1',
            'email': 'head@demo.example',
            'role': 'head',
            'doctorId': null,
            'departmentId': 'd-1',
            'department': 'Invented ED',
            'sessionExpiresAt': '2026-12-26T13:00:00.000Z',
          }),
          200,
        );
      }),
    );

    final me = await api.me('tok-1');

    expect(seen.method, 'GET');
    expect(seen.url.path, '/auth/me');
    expect(seen.headers['authorization'], 'Bearer tok-1');
    expect(me.role, 'head');
    expect(me.isHead, isTrue);
    expect(me.department, 'Invented ED');
  });

  test('an invite returns the token once and sends the head session with it', () async {
    late http.Request seen;
    final api = AuthApi(
      baseUrl: 'https://accounts.example',
      client: MockClient((request) async {
        seen = request;
        return http.Response(
          jsonEncode({'inviteToken': 'inv-1', 'expiresAt': '2026-12-29T10:00:00.000Z'}),
          201,
        );
      }),
    );

    final invite = await api.invite(
      token: 'tok-1',
      email: 'doctor@demo.example',
      doctorId: 'doc-7',
    );

    expect(seen.url.path, '/auth/invite');
    expect(seen.headers['authorization'], 'Bearer tok-1');
    final body = jsonDecode(seen.body) as Map<String, dynamic>;
    expect(body['email'], 'doctor@demo.example');
    expect(body['doctorId'], 'doc-7');
    expect(invite.token, 'inv-1');
    expect(invite.expiresAt.toUtc(), DateTime.utc(2026, 12, 29, 10));
  });

  test('an invite with no doctor id leaves the field out rather than sending an empty one', () async {
    late http.Request seen;
    final api = AuthApi(
      baseUrl: 'https://accounts.example',
      client: MockClient((request) async {
        seen = request;
        return http.Response(jsonEncode({'inviteToken': 'inv-2'}), 201);
      }),
    );

    await api.invite(token: 'tok-1', email: 'doctor@demo.example', doctorId: '');

    final body = jsonDecode(seen.body) as Map<String, dynamic>;
    expect(body.containsKey('doctorId'), isFalse);
  });

  test('a build with no address refuses before it sends anything', () async {
    var sent = 0;
    final api = AuthApi(
      baseUrl: '',
      client: MockClient((request) async {
        sent++;
        return http.Response('{}', 200);
      }),
    );

    await expectLater(
      api.login(email: 'head@demo.example', password: 'correct horse battery'),
      throwsA(isA<AuthError>().having((e) => e.status, 'status', 0)),
    );
    expect(sent, 0, reason: 'no address means no request, not a request to nowhere');
  });
}
