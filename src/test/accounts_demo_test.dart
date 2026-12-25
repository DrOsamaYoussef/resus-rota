import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/accounts/accounts_session.dart';
import 'package:resus_rota/src/accounts/auth_api.dart';
import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/theme/theme.dart';
import 'package:resus_rota/src/ui/accounts_demo.dart';

/// The accounts section as a person meets it: a sign-in that either opens the
/// department or says the password is wrong, a session line, and the invite link
/// that appears once.
///
/// The service is faked here. What is under test is the screen's own behaviour -
/// which words it shows when a login is refused, and whether the invite link it
/// puts on the page is the one the service just made.
class _FakeApi extends AuthApi {
  _FakeApi({this.password = 'correct horse battery'}) : super(baseUrl: 'https://demo.example');

  final String password;
  int logins = 0;
  int invites = 0;
  String? lastInviteEmail;

  @override
  Future<AccountSession> login({required String email, required String password}) async {
    logins++;
    if (password != this.password) {
      throw const AuthError(401, 'email or password is wrong');
    }
    return AccountSession(
      token: 'tok-1',
      expiresAt: DateTime.now().add(const Duration(hours: 12)),
    );
  }

  @override
  Future<AccountIdentity> me(String token) async => const AccountIdentity(
        userId: 'u-1',
        email: 'head@demo.example',
        role: 'head',
        departmentId: 'd-1',
        department: 'Invented ED',
      );

  @override
  Future<DoctorInvite> invite({
    required String token,
    required String email,
    String? doctorId,
  }) async {
    invites++;
    lastInviteEmail = email;
    return DoctorInvite(
      token: 'inv-1',
      expiresAt: DateTime.now().add(const Duration(hours: 72)),
    );
  }

  @override
  Future<void> logout(String token) async {}
}

Widget _app(Widget child) => MaterialApp(
      locale: const Locale('en'),
      supportedLocales: L10n.supported,
      localizationsDelegates: const [
        L10nDelegate(),
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: palettes.first.toThemeData(),
      home: child,
    );

/// The page is one long list, and a list builds only what fits the window: a
/// card below the fold is not in the tree at all, so a test that reads the
/// refusal or the invite link at the bottom has to give the window room for it.
/// Without this the finder reports the sentence missing when the screen simply
/// had not scrolled to it.
Future<void> _tallWindow(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(500, 1600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('with no accounts address the section says so instead of asking for a password',
      (tester) async {
    await tester.pumpWidget(_app(const AccountsDemoPage()));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('accounts.email')), findsNothing);
    expect(
      find.textContaining('No accounts address is set in this build'),
      findsOneWidget,
    );
  });

  testWidgets('a right password opens the department, a wrong one says so and stays on the form',
      (tester) async {
    await _tallWindow(tester);
    final api = _FakeApi();
    await tester.pumpWidget(_app(AccountsDemoPage(
      api: api,
      sessionStore: AccountsSessionStore(),
    )));
    await tester.pumpAndSettle();

    // The wrong password first: the form must survive a refusal with its fields.
    await tester.enterText(find.byKey(const Key('accounts.email')), 'head@demo.example');
    await tester.enterText(find.byKey(const Key('accounts.password')), 'wrong password');
    await tester.tap(find.byKey(const Key('accounts.signIn')));
    await tester.pumpAndSettle();

    expect(find.text('Email or password is wrong'), findsOneWidget);
    expect(find.byKey(const Key('accounts.password')), findsOneWidget,
        reason: 'a refusal does not take the form away');
    expect(api.logins, 1);

    // Then the right one.
    await tester.enterText(find.byKey(const Key('accounts.password')), 'correct horse battery');
    await tester.tap(find.byKey(const Key('accounts.signIn')));
    await tester.pumpAndSettle();

    expect(api.logins, 2);
    expect(find.text('head@demo.example'), findsOneWidget);
    expect(find.textContaining('Invented ED'), findsOneWidget);
    expect(find.byKey(const Key('accounts.signIn')), findsNothing);
    expect(find.byKey(const Key('accounts.signOut')), findsOneWidget);
    expect(find.textContaining('The session ends'), findsOneWidget);
  });

  testWidgets('the invite link is the token the service made, shown with its expiry',
      (tester) async {
    await _tallWindow(tester);
    final api = _FakeApi();
    await tester.pumpWidget(_app(AccountsDemoPage(
      api: api,
      sessionStore: AccountsSessionStore(),
    )));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('accounts.email')), 'head@demo.example');
    await tester.enterText(find.byKey(const Key('accounts.password')), 'correct horse battery');
    await tester.tap(find.byKey(const Key('accounts.signIn')));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('accounts.inviteEmail')), 'doctor@demo.example');
    await tester.tap(find.byKey(const Key('accounts.invite')));
    await tester.pumpAndSettle();

    expect(api.invites, 1);
    expect(api.lastInviteEmail, 'doctor@demo.example');
    final link = tester.widget<SelectableText>(find.byKey(const Key('accounts.inviteLink')));
    expect(link.data, endsWith('#invite=inv-1'));
    expect(find.textContaining('The link is shown once'), findsOneWidget);
  });

  testWidgets('signing out returns to the form and forgets the session on the device',
      (tester) async {
    final store = AccountsSessionStore();
    final api = _FakeApi();
    await tester.pumpWidget(_app(AccountsDemoPage(api: api, sessionStore: store)));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('accounts.email')), 'head@demo.example');
    await tester.enterText(find.byKey(const Key('accounts.password')), 'correct horse battery');
    await tester.tap(find.byKey(const Key('accounts.signIn')));
    await tester.pumpAndSettle();
    expect(store.isSignedIn, isTrue);

    await tester.tap(find.byKey(const Key('accounts.signOut')));
    await tester.pumpAndSettle();

    expect(store.isSignedIn, isFalse);
    expect(find.byKey(const Key('accounts.signIn')), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('resusrota.account.session'), isNull);
  });
}
