// The server-backed month, tested against a fake service.
//
// The route itself is not in this repository yet, so what is tested here is the
// app's half of the contract written down in lib/src/accounts/server_month_lookup.dart:
// an approved month on 200, "not approved yet" on 409, "no month" on 404, and
// the device's own store answering when the service is unreachable. The local
// path has to keep working - a doctor with his month on his device must not lose
// it because a service is down.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/accounts/auth_api.dart';
import 'package:resus_rota/src/accounts/doctor_row.dart';
import 'package:resus_rota/src/accounts/server_month_lookup.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-ed',
      name: 'Emergency Department',
      hospital: 'Northwind Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
      weekendDays: [5, 6],
      coverage: {1: ['A'], 2: ['A'], 3: ['A'], 4: ['A'], 5: ['A'], 6: ['A'], 7: ['A']},
      shiftCodes: [ShiftCode(code: 'A', startMin: 420, endMin: 900)],
      doctors: [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 2, accountEmail: 'dr.one@hospital.sa'),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 2),
      ],
    );

MonthSchedule _month(MonthState state) => MonthSchedule(
      year: 2026,
      month: 12,
      days: {
        '2026-12-01': [Slot(code: 'A', doctorId: 'doc-one')],
        '2026-12-02': [Slot(code: 'A', doctorId: 'doc-two')],
      },
      report: const GenerationReport(required: 2, filled: 2),
      state: state,
      revision: 3,
      approvedBy: state == MonthState.approved ? 'Dr Head' : '',
    );

const _identity = AccountIdentity(
  userId: 'user-1',
  email: 'dr.one@hospital.sa',
  role: 'doctor',
  departmentId: 'dept-ed',
);

Future<AppStore> _localStore({MonthState state = MonthState.approved}) async {
  SharedPreferences.setMockInitialValues({});
  final store = AppStore();
  await store.load();
  await store.saveDepartment(_department());
  await store.saveMonth('dept-ed', _month(state));
  if (state == MonthState.approved) {
    await store.approveMonth('dept-ed', _month(state), overrideReason: 'fixture');
  }
  return store;
}

ServerMonthLookup _lookup(http.Client client, {required AppStore local, String? token = 'token-1'}) =>
    ServerMonthLookup(
      baseUrl: 'https://accounts.example/',
      local: DoctorMonthLookup(local),
      token: () => token,
      client: client,
    );

void main() {
  test('an approved month from the service is the month the doctor reads', () async {
    final local = await _localStore();
    final body = jsonEncode({
      'doctorId': 'doc-one',
      'config': _department().toJson(),
      'schedule': _month(MonthState.approved).toJson(),
    });
    final client = MockClient((request) async {
      expect(request.url.toString(), 'https://accounts.example/doctor/month');
      expect(request.headers['Authorization'], 'Bearer token-1');
      return http.Response(body, 200);
    });

    final month = await _lookup(client, local: local).forAccount(_identity);
    expect(month, isNotNull);
    expect(month!.doctorId, 'doc-one');
    expect(month.schedule.state, MonthState.approved);
    expect(month.config.id, 'dept-ed');
  });

  test('409 is "not approved yet", not a month and not an error', () async {
    final local = await _localStore();
    final client = MockClient((_) async => http.Response('{"reason":"draft"}', 409));
    final lookup = _lookup(client, local: local);

    expect(await lookup.forAccount(_identity), isNull);
    expect(await lookup.pendingFor(_identity), isTrue,
        reason: 'the screen has a sentence for this, so it has to know');
  });

  test('404 is "no month", and it does not read as pending approval', () async {
    final local = await _localStore();
    final client = MockClient((_) async => http.Response('{}', 404));
    final lookup = _lookup(client, local: local);

    expect(await lookup.forAccount(_identity), isNull);
    expect(await lookup.pendingFor(_identity), isFalse);
  });

  test('a 200 carrying a month that is not approved is not drawn as one', () async {
    final local = await _localStore();
    final body = jsonEncode({
      'doctorId': 'doc-one',
      'config': _department().toJson(),
      'schedule': _month(MonthState.draft).toJson(),
    });
    final client = MockClient((_) async => http.Response(body, 200));

    expect(await _lookup(client, local: local).forAccount(_identity), isNull);
  });

  test('a service that cannot be reached leaves the device answering', () async {
    final local = await _localStore();
    final client = MockClient((_) async => throw http.ClientException('no route'));
    final month = await _lookup(client, local: local).forAccount(_identity);

    expect(month, isNotNull, reason: 'the local month is still his');
    expect(month!.schedule.state, MonthState.approved);
  });

  test('with no token at all the local store answers and nothing is sent', () async {
    final local = await _localStore();
    final client = MockClient((_) async => fail('no request should be sent'));
    final month = await _lookup(client, local: local, token: null).forAccount(_identity);
    expect(month, isNotNull);
  });
}
