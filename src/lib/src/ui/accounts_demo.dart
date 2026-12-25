import 'package:flutter/material.dart';

import '../accounts/accounts_session.dart';
import '../accounts/auth_api.dart';
import '../config.dart';
import '../l10n/l10n.dart';
import 'widgets.dart';

/// The accounts section: a head signs in, a session is kept, a doctor is
/// invited.
///
/// It is a demo section on purpose. The department it names is invented and
/// nothing on this page reads or writes a month: the rota, the engine and the
/// store are not imported here at all. That is what makes it safe to put in the
/// app before the accounts service is deployed: the worst a wrong password can
/// do is show a wrong sentence.
class AccountsDemoPage extends StatefulWidget {
  /// The service, injected by a test. The app builds its own from the address
  /// compiled in ([AppConfig.accountsUrl]).
  final AuthApi? api;

  /// The session store, injected by a test so a run does not touch the device.
  final AccountsSessionStore? sessionStore;

  const AccountsDemoPage({super.key, this.api, this.sessionStore});

  @override
  State<AccountsDemoPage> createState() => _AccountsDemoPageState();
}

class _AccountsDemoPageState extends State<AccountsDemoPage> {
  late final AuthApi _api = widget.api ?? AuthApi(baseUrl: AppConfig.accountsUrl);
  late final AccountsSessionStore _sessions = widget.sessionStore ?? AccountsSessionStore();

  final _department = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _inviteEmail = TextEditingController();
  final _doctorId = TextEditingController();

  bool _started = false;
  bool _busy = false;
  String? _error;
  DoctorInvite? _invite;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _department.dispose();
    _email.dispose();
    _password.dispose();
    _inviteEmail.dispose();
    _doctorId.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    await _sessions.load();
    if (!mounted) return;
    setState(() => _started = true);
    final token = _sessions.token;
    // A token that survived the restart is checked against the service before
    // the page shows a name: a session the service has revoked is not a session.
    if (token != null) await _refresh(token);
  }

  Future<void> _refresh(String token) async {
    try {
      final me = await _api.me(token);
      if (!mounted) return;
      _sessions.remember(me);
      setState(() {});
    } on AuthError catch (error) {
      if (!mounted) return;
      if (error.isUnauthorized) {
        await _sessions.clear();
        if (!mounted) return;
        setState(() => _error = L10n.of(context).t('accountsExpired'));
      } else {
        setState(() => _error = error.message);
      }
    }
  }

  Future<void> _run(Future<void> Function() work, {bool wrongPassword = false}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
    } on AuthError catch (error) {
      if (!mounted) return;
      final l = L10n.of(context);
      setState(() {
        _error = wrongPassword && error.isUnauthorized ? l.t('accountsWrong') : error.message;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signIn() => _run(() async {
        final session = await _api.login(
          email: _email.text.trim(),
          password: _password.text,
        );
        await _sessions.adopt(session);
        _password.clear();
        await _refresh(session.token);
      }, wrongPassword: true);

  Future<void> _createHead() => _run(() async {
        final session = await _api.createHead(
          department: _department.text.trim(),
          email: _email.text.trim(),
          password: _password.text,
        );
        await _sessions.adopt(session);
        _password.clear();
        await _refresh(session.token);
      });

  Future<void> _inviteDoctor() => _run(() async {
        final token = _sessions.token;
        if (token == null) throw const AuthError(401, 'no session');
        final invite = await _api.invite(
          token: token,
          email: _inviteEmail.text.trim(),
          doctorId: _doctorId.text.trim(),
        );
        if (!mounted) return;
        setState(() {
          _invite = invite;
          _inviteEmail.clear();
          _doctorId.clear();
        });
      });

  Future<void> _signOut() async {
    final token = _sessions.token;
    setState(() {
      _busy = true;
      _error = null;
      _invite = null;
    });
    try {
      if (token != null) await _api.logout(token);
    } on AuthError {
      // A session the service already dropped is still a session to forget
      // here: the point of signing out is that this device stops carrying it.
    }
    await _sessions.clear();
    if (mounted) setState(() => _busy = false);
  }

  /// The link a doctor opens. It points at wherever this app is served from,
  /// because that is where the doctor's page will live; the token is the only
  /// part that comes from the service.
  String _inviteLink(String token) => Uri.base.replace(fragment: 'invite=$token').toString();

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final text = Theme.of(context).textTheme;
    final hasAddress = widget.api != null || AppConfig.hasAccounts;

    return Scaffold(
      appBar: titledBar(context, title: l.t('accountsTitle')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
        children: [
          SectionCard(
            title: l.t('accountsDemo'),
            child: Text(l.t('accountsDemoBanner'), style: text.bodySmall),
          ),
          const SizedBox(height: 12),
          if (!hasAddress)
            SectionCard(
              title: l.t('accountsTitle'),
              child: Text(l.t('accountsNoAddress'), style: text.bodyMedium),
            )
          else if (!_started)
            const Padding(
              padding: EdgeInsets.all(28),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_sessions.isSignedIn)
            ..._signedIn(l, text)
          else
            ..._signInForm(l, text),
          if (_error != null) ...[
            const SizedBox(height: 12),
            SectionCard(
              title: l.t('accountsTitle'),
              child: Text(
                _error!,
                style: text.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _signInForm(L10n l, TextTheme text) => [
        SectionCard(
          title: l.t('accountsSignIn'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('accounts.email'),
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                enabled: !_busy,
                decoration: InputDecoration(labelText: l.t('accountsEmail')),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('accounts.password'),
                controller: _password,
                obscureText: true,
                enabled: !_busy,
                decoration: InputDecoration(labelText: l.t('accountsPassword')),
              ),
              const SizedBox(height: 14),
              FilledButton(
                key: const Key('accounts.signIn'),
                onPressed: _busy ? null : _signIn,
                child: Text(l.t('accountsSignIn')),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SectionCard(
          title: l.t('accountsCreateHead'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('accounts.department'),
                controller: _department,
                enabled: !_busy,
                decoration: InputDecoration(labelText: l.t('accountsDepartmentName')),
              ),
              const SizedBox(height: 10),
              Text(
                l.t('accountsCreateHeadHint'),
                style: text.bodySmall,
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                key: const Key('accounts.createHead'),
                onPressed: _busy ? null : _createHead,
                child: Text(l.t('accountsCreateHead')),
              ),
            ],
          ),
        ),
        if (_busy) ...[
          const SizedBox(height: 12),
          Center(child: Text(l.t('accountsBusy'), style: text.bodySmall)),
        ],
      ];

  List<Widget> _signedIn(L10n l, TextTheme text) {
    final identity = _sessions.identity;
    final session = _sessions.session;
    final role = identity == null
        ? ''
        : identity.isHead
            ? l.t('accountsRoleHead')
            : l.t('accountsRoleDoctor');
    return [
      SectionCard(
        title: l.t('accountsSignedIn'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(identity?.email ?? '', style: text.titleSmall),
            const SizedBox(height: 4),
            if (identity != null && identity.department != null)
              Text(l.t('accountsDepartmentValue').replaceAll('{name}', identity.department!),
                  style: text.bodyMedium),
            if (role.isNotEmpty) Text(l.t('accountsRoleValue').replaceAll('{role}', role),
                style: text.bodyMedium),
            if (session != null)
              Text(
                l
                    .t('accountsSessionEnds')
                    .replaceAll('{when}', l.digits(_clock(session.expiresAt))),
                style: text.bodySmall,
              ),
            const SizedBox(height: 14),
            OutlinedButton(
              key: const Key('accounts.signOut'),
              onPressed: _busy ? null : _signOut,
              child: Text(l.t('accountsSignOut')),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      if (identity == null || identity.isHead)
        SectionCard(
          title: l.t('accountsInviteTitle'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('accounts.inviteEmail'),
                controller: _inviteEmail,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                enabled: !_busy,
                decoration: InputDecoration(labelText: l.t('accountsEmail')),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('accounts.doctorId'),
                controller: _doctorId,
                enabled: !_busy,
                decoration: InputDecoration(labelText: l.t('accountsDoctorId')),
              ),
              const SizedBox(height: 14),
              FilledButton(
                key: const Key('accounts.invite'),
                onPressed: _busy ? null : _inviteDoctor,
                child: Text(l.t('accountsInvite')),
              ),
            ],
          ),
        ),
      if (_invite != null) ...[
        const SizedBox(height: 12),
        SectionCard(
          title: l.t('accountsInviteLink'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(
                _inviteLink(_invite!.token),
                key: const Key('accounts.inviteLink'),
                style: text.bodyMedium,
              ),
              const SizedBox(height: 8),
              Text(l.t('accountsInviteOnce'), style: text.bodySmall),
              const SizedBox(height: 4),
              Text(
                l.t('accountsInviteNotYet').replaceAll(
                    '{when}', l.digits(_clock(_invite!.expiresAt))),
                style: text.bodySmall,
              ),
            ],
          ),
        ),
      ],
      if (_busy) ...[
        const SizedBox(height: 12),
        Center(child: Text(l.t('accountsBusy'), style: text.bodySmall)),
      ],
    ];
  }

  /// A time a person reads: 21:40, not an ISO stamp.
  String _clock(DateTime at) {
    final String Function(int) two = (int n) => n.toString().padLeft(2, '0');
    return '${two(at.hour)}:${two(at.minute)}';
  }
}
