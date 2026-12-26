import 'dart:async';

import 'package:flutter/material.dart';

import 'src/accounts/accounts_session.dart';
import 'src/app.dart';
import 'src/crash.dart';
import 'src/store/store.dart';
import 'src/ui/doctor_entry.dart';

Future<void> main() async {
  // Everything runs inside one guarded zone, the binding included: a binding
  // made in a different zone than the one that runs the app is its own fault,
  // and this file is about removing faults rather than adding them.
  //
  // A release build says nothing when it dies: no red screen, no dialog, no
  // file. The handlers go in before the first frame, so the first fault of a
  // fresh install is written down instead of being invisible.
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    installCrashHandlers();

    // The address is read here, once, before the app starts.
    //
    // A doctor link lives in the fragment. The framework rewrites the address as
    // it settles - on the web the fragment is gone a moment after start-up - so a
    // link read inside a widget build can already be empty. That is how a
    // doctor's link used to land on the head's app.
    final link = doctorLinkFromUrl();
    final store = AppStore();
    // The account is loaded before the first frame: a doctor who signed in
    // yesterday opens on his month, not on the head's wizard while a token is
    // read in the background.
    final sessions = AccountsSessionStore();
    try {
      await sessions.load();
    } catch (error, stack) {
      await recordCrash(error, stack, context: 'sessions.load');
    }
    // A store that cannot be read is a fault to record, not a reason to show
    // nothing: the app starts empty and the fault is in the log.
    try {
      await store.load();
    } catch (error, stack) {
      await recordCrash(error, stack, context: 'store.load');
    }
    runApp(ResusRotaApp(store: store, link: link, sessions: sessions));
  }, (error, stack) {
    unawaited(recordCrash(error, stack, context: 'zone'));
  });
}
