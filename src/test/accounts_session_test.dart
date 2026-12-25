import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/accounts/accounts_session.dart';
import 'package:resus_rota/src/accounts/auth_api.dart';

/// The session the device keeps: it survives a restart, and it stops working
/// when the service said it would.
void main() {
  test('a session survives a restart while it is still live', () async {
    SharedPreferences.setMockInitialValues({});
    final first = AccountsSessionStore();
    await first.load();
    await first.adopt(AccountSession(
      token: 'tok-1',
      expiresAt: DateTime.now().add(const Duration(hours: 11)),
    ));

    final second = AccountsSessionStore();
    await second.load();

    expect(second.isSignedIn, isTrue);
    expect(second.token, 'tok-1');
  });

  test('a session past its expiry is dropped on load, not carried into a request', () async {
    SharedPreferences.setMockInitialValues({});
    final first = AccountsSessionStore();
    await first.load();
    await first.adopt(AccountSession(
      token: 'tok-old',
      expiresAt: DateTime.now().subtract(const Duration(minutes: 1)),
    ));

    final second = AccountsSessionStore();
    await second.load();

    expect(second.isSignedIn, isFalse);
    expect(second.token, isNull);
  });

  test('signing out forgets the token on the device', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AccountsSessionStore();
    await store.load();
    await store.adopt(AccountSession(
      token: 'tok-1',
      expiresAt: DateTime.now().add(const Duration(hours: 11)),
    ));

    await store.clear();

    expect(store.isSignedIn, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('resusrota.account.session'), isNull);
  });

  test('a session written by another version and unreadable is ignored, not fatal', () async {
    SharedPreferences.setMockInitialValues({
      'resusrota.account.session': 'not json at all',
    });
    final store = AccountsSessionStore();
    await store.load();

    expect(store.isSignedIn, isFalse);
    expect(store.isLoaded, isTrue);
  });
}
