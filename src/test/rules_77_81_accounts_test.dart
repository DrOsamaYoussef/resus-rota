import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/accounts/accounts_session.dart';
import 'package:resus_rota/src/accounts/auth_api.dart';
import 'package:resus_rota/src/accounts/doctor_row.dart';
import 'package:resus_rota/src/accounts/server_month_lookup.dart';

/// Rules 77 to 81, added to the document on 28 December 2026 (his agreement,
/// 19:05-19:08). Each one is a rule about the account layer, and each test here
/// fails if the rule leaves the app's code - not if a screen's wording changes.
///
///   77. The roster's data is its own database
///       "no table is shared with the platform"
///   78. Every department has a head account with a sign-in
///       "no department is open, and nothing is read without an account"
///   79. One account may manage more than one department
///       "an account is not tied to one department"
///   80. A doctor belongs to one department and sees only it
///   81. The department comes from the signed session, not from the request
///       "the request body is ignored for it"
///
/// What the app can prove is what it puts on the wire and what it keeps on the
/// device: the accounts service's own tables are not in this repository, so a
/// rule about them is proved here by the app never carrying roster data to that
/// service and never deciding a department itself.

/// Every path the accounts client can reach, and the body it sends, recorded in
/// one place. A new call added later shows up here as a new path - which is
/// exactly what rules 77 and 81 are about.
class _Wire {
  final List<http.Request> requests = [];
  int status = 200;
  Map<String, dynamic> reply = {};

  AuthApi api() => AuthApi(
        baseUrl: 'https://accounts.example',
        client: MockClient((request) async {
          requests.add(request);
          return http.Response(jsonEncode(reply), status,
              headers: {'content-type': 'application/json'});
        }),
      );

  List<String> get paths => [for (final r in requests) r.url.path];

  List<Map<String, dynamic>> get bodies => [
        for (final r in requests)
          if (r.body.isNotEmpty)
            (jsonDecode(r.body) as Map).cast<String, dynamic>(),
      ];
}

Future<void> _exerciseWholeSurface(_Wire wire) async {
  final api = wire.api();
  wire.reply = {'token': 'tok-1', 'expiresAt': '2027-01-01T00:00:00.000Z'};
  await api.createHead(
      department: 'ED', email: 'head@demo.example', password: 'pw-1');
  await api.login(email: 'head@demo.example', password: 'pw-1');
  wire.reply = {
    'userId': 'u1',
    'email': 'head@demo.example',
    'role': 'head',
    'departmentId': 'dept-ed',
    'department': 'ED',
  };
  await api.me('tok-1');
  wire.reply = {'inviteToken': 'inv-1', 'expiresAt': '2027-01-01T00:00:00.000Z'};
  await api.invite(token: 'tok-1', email: 'doc@demo.example');
  wire.reply = {'token': 'tok-2', 'expiresAt': '2027-01-01T00:00:00.000Z'};
  await api.acceptInvite(inviteToken: 'inv-1', password: 'pw-2');
  await api.logout('tok-1');
}

void main() {
  test('rule 77: the roster never travels to the accounts service', () async {
    final wire = _Wire();
    await _exerciseWholeSurface(wire);
    // The doctor's month read is the other door to that service.
    final lookup = ServerMonthLookup(
      baseUrl: 'https://accounts.example',
      token: () => 'tok-1',
      local: _NoLocal(),
      client: MockClient((request) async {
        wire.requests.add(request);
        return http.Response('{}', 404);
      }),
    );
    await lookup.forAccount(const AccountIdentity(
        userId: 'u1', email: 'doc@demo.example', role: 'doctor'));

    // The document's rule 77: the roster's data lives in its own database and
    // no table is shared with the platform. The app's side of that is that the
    // accounts service is only ever asked about accounts and one doctor's own
    // month - never handed a roster.
    final rosterKeys = {
      'days', 'schedule', 'shifts', 'slots', 'doctors', 'roster',
      'assignments', 'month',
    };
    for (final body in wire.bodies) {
      for (final key in body.keys) {
        expect(rosterKeys.contains(key), isFalse,
            reason: 'a request to the accounts service carries "$key": that is '
                'roster data leaving its own database (rule 77)');
      }
    }
    // And the only paths are account paths plus the one month read.
    expect(wire.paths.toSet(), {
      '/auth/head',
      '/auth/login',
      '/auth/me',
      '/auth/invite',
      '/auth/accept-invite',
      '/auth/logout',
      '/doctor/month',
    }, reason: 'the accounts service is reached on these routes and no other');
  });

  test('rule 78: a department is only ever created together with its head account',
      () async {
    final wire = _Wire();
    await _exerciseWholeSurface(wire);

    // "No department is open": there is no route that makes a department
    // without a sign-in, and the one that makes it carries the head's email and
    // password in the same request.
    final creation = wire.requests
        .where((r) => r.method == 'POST' && r.url.path == '/auth/head')
        .toList();
    expect(creation.length, 1,
        reason: 'a department is created on /auth/head, once, with its head');
    final body = (jsonDecode(creation.single.body) as Map).cast<String, dynamic>();
    expect(body['department'], 'ED');
    expect(body['email'], 'head@demo.example');
    expect(body['password'], 'pw-1',
        reason: 'a department whose head has no sign-in is a department open to '
            'anyone (rule 78)');
    expect(
        wire.paths.where((p) => p.contains('department') || p.contains('departments')),
        isEmpty,
        reason: 'no separate department-creation route exists beside the head');
  });

  test('rule 79: an account is not tied to one department on the device', () async {
    SharedPreferences.setMockInitialValues({});
    final first = AccountsSessionStore();
    await first.load();
    await first.adopt(
      AccountSession(
          token: 'tok-1', expiresAt: DateTime.now().add(const Duration(hours: 8))),
      identity: const AccountIdentity(
        userId: 'u1',
        email: 'head@demo.example',
        role: 'head',
        departmentId: 'dept-ed',
        department: 'ED',
      ),
    );
    expect(first.identity?.departmentId, 'dept-ed');

    // A restart: the token survives, the department does not. It is asked of
    // the service on every start (accounts_session.dart), which is what lets one
    // account carry more than one department - the device never decides which.
    final second = AccountsSessionStore();
    await second.load();
    expect(second.token, 'tok-1');
    expect(second.identity, isNull,
        reason: 'a department kept on the device would bind this account to it '
            '(rule 79)');
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('resusrota.account.session') ?? '';
    expect(raw.contains('dept-ed'), isFalse,
        reason: 'the stored session holds the token and its expiry, nothing else');
  });

  test('rule 80: a doctor asks for his month without naming a department',
      () async {
    late Uri seen;
    final lookup = ServerMonthLookup(
      baseUrl: 'https://accounts.example',
      token: () => 'tok-doc',
      local: _NoLocal(),
      client: MockClient((request) async {
        seen = request.url;
        return http.Response('{}', 404);
      }),
    );
    await lookup.forAccount(const AccountIdentity(
      userId: 'u2',
      email: 'doc@demo.example',
      role: 'doctor',
      doctorId: 'd1',
      departmentId: 'dept-ed',
    ));

    expect(seen.path, '/doctor/month');
    expect(seen.queryParameters, isEmpty,
        reason: 'a department in the query is a doctor able to ask for another '
            'one (rule 80)');
    // The month he reads is the one the service hands back for his own token.
    expect(seen.toString(), 'https://accounts.example/doctor/month');
  });

  test('rule 81: the department is read from the session, never sent with the request',
      () async {
    final wire = _Wire();
    wire.reply = {'token': 'tok-1', 'expiresAt': '2027-01-01T00:00:00.000Z'};
    final api = wire.api();
    await api.login(email: 'head@demo.example', password: 'pw-1');

    // The sign-in names nobody's department: it is the account that decides.
    final login = wire.bodies.single;
    expect(login.keys.toSet(), {'email', 'password'},
        reason: 'the request body is ignored for the department (rule 81)');

    // And who the session is, department included, is the service's answer.
    wire.reply = {
      'userId': 'u1',
      'email': 'head@demo.example',
      'role': 'head',
      'departmentId': 'dept-other',
      'department': 'Other',
    };
    final identity = await api.me('tok-1');
    expect(identity.departmentId, 'dept-other',
        reason: 'the department comes from the signed session (rule 81)');
    expect(identity.department, 'Other');
    expect(wire.paths.last, '/auth/me');
  });
}

/// A device with no month of its own, so the service's answer is the only one.
class _NoLocal implements DoctorMonthSource {
  const _NoLocal();

  @override
  Future<DoctorMonth?> forAccount(AccountIdentity identity) async => null;

  @override
  Future<bool> pendingFor(AccountIdentity identity) async => false;
}
