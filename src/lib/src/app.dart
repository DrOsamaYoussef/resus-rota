import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'accounts/accounts_session.dart';
import 'accounts/doctor_row.dart';
import 'config.dart';
import 'accounts/server_month_lookup.dart';
import 'l10n/l10n.dart';
import 'store/store.dart';
import 'theme/theme.dart';
import 'ui/backup_restore.dart';
import 'ui/doctor.dart';
import 'ui/doctor_account.dart';
import 'ui/doctor_entry.dart';
import 'ui/first_run_choices.dart';
import 'ui/import_month.dart';
import 'ui/setup.dart';
import 'ui/shell.dart';
import 'ui/splash.dart';

class ResusRotaApp extends StatelessWidget {
  final AppStore store;

  /// The doctor link read in main() before the app started.
  final DoctorLink link;

  /// The signed-in account, when there is one. A doctor's session opens his own
  /// month the same way a link does; the link is never required and is never
  /// replaced - a doctor with both sees the same screen either way.
  final AccountsSessionStore? sessions;

  /// A build can name the language it opens in (`--dart-define=APP_LOCALE`);
  /// the store's own language is the default and stays the head's choice.
  final Locale? localeOverride;

  /// The clock the app's screens read, when a test needs a fixed day: Today
  /// prints the date, so a golden of Today recorded on one day can never match
  /// on another. Null means the device's own clock.
  final DateTime Function()? now;

  const ResusRotaApp(
      {super.key,
      required this.store,
      this.link = DoctorLink.none,
      this.sessions,
      this.localeOverride,
      this.now});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation:
          sessions == null ? store : Listenable.merge([store, sessions!]),
      builder: (context, _) {
        // Rule 75 reads who is signed in. The session store drives the rebuild,
        // so this is a copy for the store to answer with, not a second state.
        store.adoptIdentity(sessions?.identity);
        final palette = paletteById(store.themeId);
        return AppScope(
          store: store,
          child: MaterialApp(
            title: 'Resus-Rota',
            debugShowCheckedModeBanner: false,
            locale: localeOverride ?? Locale(store.languageCode),
            supportedLocales: L10n.supported,
            localizationsDelegates: const [
              L10nDelegate(),
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            theme: palette.toThemeData(),
            // A mouse drags as a finger does, in the app's own theme rather
            // than one widget at a time.
            scrollBehavior: const AppScrollBehavior(),
            // A doctor link opens his own month and nothing else; every other
            // way in is the head's app. A link that was there and did not
            // decode says so, in the app's own words, rather than pretending
            // the address was empty.
            home: Builder(builder: (context) {
              final invite = link.invite;
              if (invite != null) return DoctorPage(invite: invite);
              if (link.broken) return DoctorLinkBrokenPage(error: link.error);
              // A doctor signed in with an account: his month comes from the
              // account, and the link stays the second way in.
              final signedIn = sessions;
              if (signedIn != null && signedIn.identity?.role == 'doctor') {
                return DoctorAccountGate(
                  sessions: signedIn,
                  // With an accounts service configured the month is asked of
                  // it; with none, or when it is down, the device's own store
                  // answers. Both are DoctorMonthSource, so nothing above this
                  // line knows which one it got.
                  lookup: AppConfig.hasAccounts
                      ? ServerMonthLookup(
                          baseUrl: AppConfig.accountsUrl,
                          local: DoctorMonthLookup(store),
                          token: () => signedIn.token,
                        )
                      : DoctorMonthLookup(store),
                );
              }
              // The wizard sits in the gate's CHILD position, not in place of
              // the gate: a first run still shows the splash he approved and
              // then opens on setup, rather than jumping from a black screen
              // into a form.
              return SplashGate(child: _FirstRunGate(now: now));
            }),
          ),
        );
      },
    );
  }
}

/// The first run opens the wizard, not the shell.
///
/// The decision is taken once, at the first frame, and held until the wizard
/// says it is done. It cannot be read off the store on every build: the wizard
/// saves the department as it goes, so a gate that re-decided would replace the
/// wizard with the shell halfway through the second step and lose the page he
/// was filling in.
///
/// A wizard abandoned after the department was saved leaves a department and no
/// month; the next start goes straight to the shell and Today says in one line
/// that the month has not been built. A wizard abandoned before anything was
/// saved opens again. Either way the app never lands on a screen with no way in.
class _FirstRunGate extends StatefulWidget {
  /// The clock the shell hands to Today. Null means the device's own.
  final DateTime Function()? now;

  const _FirstRunGate({this.now});

  @override
  State<_FirstRunGate> createState() => _FirstRunGateState();
}

class _FirstRunGateState extends State<_FirstRunGate> {
  bool? _needsWizard;
  bool _startFromScratch = false;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final needs = _needsWizard ??= store.config == null;
    if (needs && !_startFromScratch) {
      return FirstRunChoices(
        onStart: () => setState(() => _startFromScratch = true),
        onImport: () async {
          final imported = await importFirstRosterFlow(context, store);
          if (mounted && imported) setState(() => _needsWizard = false);
        },
        onRestore: () async {
          await Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => const BackupRestorePage(),
          ));
          if (mounted && store.config != null) {
            setState(() => _needsWizard = false);
          }
        },
      );
    }
    if (needs) {
      return GuidedSetupPage(
        onDone: () => setState(() => _needsWizard = false),
      );
    }
    return HomeShell(now: widget.now);
  }
}
