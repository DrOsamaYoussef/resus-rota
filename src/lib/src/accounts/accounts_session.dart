import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'auth_api.dart';

/// The session the app keeps between starts.
///
/// It holds the token and the moment the service said it ends, and nothing
/// else: the person's name, role and department are asked of the service on
/// every start ([AuthApi.me]), because a copy kept on the device goes stale the
/// day the department is renamed and a session record is not the place to
/// decide who someone is.
///
/// A token found past its expiry is dropped on load rather than carried into a
/// request: the screen then asks for a sign-in instead of failing on a 401 that
/// looks like a wrong password.
class AccountsSessionStore extends ChangeNotifier {
  static const _key = 'resusrota.account.session';

  AccountSession? _session;
  AccountIdentity? _identity;
  bool _loaded = false;

  AccountSession? get session => _session;
  AccountIdentity? get identity => _identity;
  bool get isLoaded => _loaded;
  bool get isSignedIn => _session != null && !_session!.isExpired(DateTime.now());

  /// The token to send, or null when there is none that still works.
  String? get token => isSignedIn ? _session!.token : null;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw != null) {
      Object? json;
      try {
        json = jsonDecode(raw);
      } catch (_) {
        json = null;
      }
      final found = AccountSession.fromJson(json);
      if (found != null && !found.isExpired(DateTime.now())) _session = found;
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> adopt(AccountSession session, {AccountIdentity? identity}) async {
    _session = session;
    if (identity != null) _identity = identity;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(session.toJson()));
    notifyListeners();
  }

  void remember(AccountIdentity identity) {
    _identity = identity;
    notifyListeners();
  }

  Future<void> clear() async {
    _session = null;
    _identity = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
    notifyListeners();
  }
}
