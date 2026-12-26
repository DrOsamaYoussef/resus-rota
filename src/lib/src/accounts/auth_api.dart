import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// What the accounts service says when it says no.
///
/// The message is the service's own sentence ("email or password is wrong"), so
/// a screen can show it instead of inventing a reason. A reply that is not JSON
/// still becomes an [AuthError]: a 502 from a proxy is a refusal too, and an app
/// that throws a format exception on it tells the person nothing.
class AuthError implements Exception {
  final int status;
  final String message;

  const AuthError(this.status, this.message);

  bool get isUnauthorized => status == 401;
  bool get isForbidden => status == 403;

  @override
  String toString() => 'AuthError($status): $message';
}

/// A live session: the token the app carries, and the moment it stops working.
class AccountSession {
  final String token;
  final DateTime expiresAt;

  const AccountSession({required this.token, required this.expiresAt});

  /// The service decides when a session ends; the app obeys. A token past its
  /// expiry is treated as gone before a request goes out, so the screen says
  /// "sign in again" rather than showing a 401 as a mystery.
  bool isExpired(DateTime now) => !expiresAt.isAfter(now);

  Map<String, dynamic> toJson() => {
        'token': token,
        'expiresAt': expiresAt.toUtc().toIso8601String(),
      };

  static AccountSession? fromJson(Object? json) {
    if (json is! Map) return null;
    final token = json['token'];
    final at = DateTime.tryParse('${json['expiresAt'] ?? ''}');
    if (token is! String || token.isEmpty || at == null) return null;
    return AccountSession(token: token, expiresAt: at.toLocal());
  }
}

/// Who a session belongs to. [role] is 'head' or 'doctor'; a head invites, a
/// doctor accepts.
class AccountIdentity {
  final String userId;
  final String email;
  final String role;
  final String? doctorId;
  final String? departmentId;
  final String? department;
  final DateTime? sessionExpiresAt;

  const AccountIdentity({
    required this.userId,
    required this.email,
    required this.role,
    this.doctorId,
    this.departmentId,
    this.department,
    this.sessionExpiresAt,
  });

  bool get isHead => role == 'head';

  static AccountIdentity fromJson(Map<String, dynamic> json) => AccountIdentity(
        userId: '${json['userId'] ?? ''}',
        email: '${json['email'] ?? ''}',
        role: '${json['role'] ?? ''}',
        doctorId: json['doctorId'] as String?,
        departmentId: json['departmentId'] as String?,
        department: json['department'] as String?,
        sessionExpiresAt: DateTime.tryParse('${json['sessionExpiresAt'] ?? ''}')?.toLocal(),
      );
}

/// The token for an invite link. The service returns it once and keeps only its
/// hash, so this is the one moment the link can be built.
class DoctorInvite {
  final String token;
  final DateTime expiresAt;

  const DoctorInvite({required this.token, required this.expiresAt});
}

/// The accounts service: create a department and its head, sign in, sign out,
/// ask who the session is, invite a doctor, accept an invite.
///
/// Nothing here touches the rota. It is the account layer on its own, which is
/// why it can be exercised without a month, an engine or a screen.
class AuthApi {
  final String baseUrl;
  final http.Client _client;

  AuthApi({required this.baseUrl, http.Client? client}) : _client = client ?? http.Client();

  Uri _uri(String path) {
    final base = baseUrl.replaceAll(RegExp(r'/+$'), '');
    return Uri.parse('$base$path');
  }

  Future<AccountSession> createHead({
    required String department,
    required String email,
    required String password,
  }) async {
    final body = await _send('POST', '/auth/head', {
      'department': department,
      'email': email,
      'password': password,
    });
    return _session(body);
  }

  Future<AccountSession> login({required String email, required String password}) async {
    final body = await _send('POST', '/auth/login', {'email': email, 'password': password});
    return _session(body);
  }

  Future<AccountIdentity> me(String token) async {
    final body = await _send('GET', '/auth/me', null, token: token);
    return AccountIdentity.fromJson(body);
  }

  Future<void> logout(String token) async {
    await _send('POST', '/auth/logout', null, token: token);
  }

  Future<DoctorInvite> invite({
    required String token,
    required String email,
    String? doctorId,
  }) async {
    final body = await _send('POST', '/auth/invite', {
      'email': email,
      if (doctorId != null && doctorId.isNotEmpty) 'doctorId': doctorId,
    }, token: token);
    return DoctorInvite(
      token: '${body['inviteToken'] ?? ''}',
      expiresAt: DateTime.tryParse('${body['expiresAt'] ?? ''}')?.toLocal() ??
          DateTime.now().add(const Duration(hours: 72)),
    );
  }

  Future<AccountSession> acceptInvite({
    required String inviteToken,
    required String password,
  }) async {
    final body = await _send('POST', '/auth/accept-invite', {
      'token': inviteToken,
      'password': password,
    });
    return _session(body);
  }

  AccountSession _session(Map<String, dynamic> body) {
    final token = '${body['token'] ?? ''}';
    if (token.isEmpty) {
      throw const AuthError(200, 'the service answered without a session');
    }
    return AccountSession(
      token: token,
      expiresAt: DateTime.tryParse('${body['expiresAt'] ?? ''}')?.toLocal() ??
          DateTime.now().add(const Duration(hours: 12)),
    );
  }

  Future<Map<String, dynamic>> _send(
    String method,
    String path,
    Map<String, dynamic>? payload, {
    String? token,
  }) async {
    if (baseUrl.isEmpty) {
      throw const AuthError(0, 'no accounts address is set in this build');
    }
    final headers = <String, String>{'accept': 'application/json'};
    if (payload != null) headers['content-type'] = 'application/json';
    if (token != null) headers['authorization'] = 'Bearer $token';
    final body = payload == null ? null : jsonEncode(payload);
    final uri = _uri(path);
    late http.Response reply;
    try {
      final request = method == 'GET'
          ? _client.get(uri, headers: headers)
          : _client.post(uri, headers: headers, body: body);
      reply = await request.timeout(const Duration(seconds: 20));
    } on TimeoutException {
      throw const AuthError(0, 'the accounts service did not answer');
    } on http.ClientException {
      throw const AuthError(0, 'the accounts service could not be reached');
    }

    final decoded = _decode(reply.body);
    if (reply.statusCode < 200 || reply.statusCode >= 300) {
      final message = decoded != null && decoded['error'] is String
          ? decoded['error'] as String
          : 'the accounts service refused (${reply.statusCode})';
      throw AuthError(reply.statusCode, message);
    }
    return decoded ?? <String, dynamic>{};
  }

  Map<String, dynamic>? _decode(String text) {
    if (text.isEmpty) return null;
    try {
      final value = jsonDecode(text);
      return value is Map<String, dynamic> ? value : null;
    } catch (_) {
      return null;
    }
  }
}
