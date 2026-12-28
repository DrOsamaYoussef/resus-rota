import 'dart:convert';

import 'package:http/http.dart' as http;

import '../model/model.dart';
import 'auth_api.dart';
import 'doctor_row.dart';

/// The month a signed-in doctor reads, from the accounts service.
///
/// The route, written down here because the app is the only caller and the
/// server side is not in this repository yet. Nothing below guesses where the
/// month is stored; it only says what the app asks and what it does with each
/// answer.
///
///   GET {accountsUrl}/doctor/month
///   Authorization: Bearer <the session token>
///
///   200  { "doctorId": "...", "config": {...}, "schedule": {...} }
///        config and schedule are the same JSON the store persists, so
///        DepartmentConfig.fromJson and MonthSchedule.fromJson read them. The
///        server sends only an APPROVED month on this route: a draft is a 409,
///        not a 200 with a state field the app has to re-check.
///   409  a month exists for this account and is not approved
///   404  no month for this account at all
///   401  not signed in, or the token is no longer good
///   403  signed in, and this month is not his
///
/// Anything else - a 5xx, a timeout, no network, no accounts service configured
/// - falls back to [local]. That is deliberate: the local store is what the app
/// ships with, and a doctor on a device that holds his own month must not lose
/// it because a service is down.
class ServerMonthLookup implements DoctorMonthSource {
  final String baseUrl;
  final http.Client client;
  final DoctorMonthSource local;

  /// The token is read at call time, not held: a session that signs in after
  /// this object was built must still be found.
  final String? Function() token;

  bool _pending = false;

  ServerMonthLookup({
    required this.baseUrl,
    required this.local,
    required this.token,
    http.Client? client,
  }) : client = client ?? http.Client();

  Uri get _uri {
    final base = baseUrl.replaceAll(RegExp(r'/+$'), '');
    return Uri.parse('$base/doctor/month');
  }

  @override
  Future<DoctorMonth?> forAccount(AccountIdentity identity) async {
    final t = token();
    if (t == null || t.isEmpty) return local.forAccount(identity);
    http.Response response;
    try {
      response = await client.get(_uri, headers: {'Authorization': 'Bearer $t'});
    } catch (_) {
      return local.forAccount(identity);
    }
    switch (response.statusCode) {
      case 200:
        final body = jsonDecode(response.body);
        if (body is! Map) return null;
        final json = body.cast<String, dynamic>();
        final config = json['config'];
        final schedule = json['schedule'];
        final doctorId = json['doctorId'];
        if (config is! Map || schedule is! Map || doctorId is! String) {
          return null;
        }
        final parsed = MonthSchedule.fromJson(schedule.cast<String, dynamic>());
        if (parsed.state != MonthState.approved) return null;
        _pending = false;
        return DoctorMonth(
          config: DepartmentConfig.fromJson(config.cast<String, dynamic>()),
          schedule: parsed,
          doctorId: doctorId,
        );
      case 409:
        _pending = true;
        return null;
      case 404:
        _pending = false;
        return null;
      case 401:
      case 403:
        // The service answered and this account may not read this month here.
        // The local month is still his on his own device, so it answers.
        return local.forAccount(identity);
      default:
        return local.forAccount(identity);
    }
  }

  @override
  Future<bool> pendingFor(AccountIdentity identity) async {
    if (_pending) return true;
    return local.pendingFor(identity);
  }
}
