import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'src/accounts/accounts_session.dart';
import 'src/app.dart';
import 'src/boot_timing.dart';
import 'src/build_stamp.dart';
import 'src/crash.dart';
import 'src/model/model.dart';
import 'src/store/store.dart';
import 'src/ui/doctor_entry.dart';

/// The two switches a build can carry, and nothing in the app reads them.
///
/// They exist so a language and a fixture can be photographed without a switch
/// on a screen a head would touch: a build made with `--dart-define=APP_LOCALE=ar`
/// opens in Arabic, and `--dart-define=FIXTURE=one-breach` seeds the one-breach
/// fixture when the device holds no department of its own. A normal build passes
/// neither and behaves exactly as before.
const String appLocale = String.fromEnvironment('APP_LOCALE');
const String appFixture = String.fromEnvironment('FIXTURE');

/// Seeds the named fixture into an empty store.
///
/// The fixture is a whole document - the department and its solved month - so
/// the month on screen is the one the file holds, not one this build generates.
Future<void> seedFixture(AppStore store) async {
  final raw = await rootBundle.loadString('assets/fixtures/one_breach.json');
  final doc = jsonDecode(raw) as Map<String, dynamic>;
  for (final entry in (doc['departments'] as List)) {
    final department =
        DepartmentConfig.fromJson((entry as Map).cast<String, dynamic>());
    await store.saveDepartment(department);
    await store.setActiveDepartment(department.id);
  }
  for (final entry in (doc['months'] as Map<String, dynamic>).entries) {
    final key = entry.key;
    final cut = key.lastIndexOf('|');
    if (cut < 0) continue;
    await store.saveMonth(
        key.substring(0, cut),
        MonthSchedule.fromJson(
            (entry.value as Map).cast<String, dynamic>()));
  }
}

Future<void> main() async {
  // From here to the first frame is the number the About panel prints: the wait
  // a head sees as a blank screen, split from everything else.
  final boot = Stopwatch()..start();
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
    // A build that names a fixture and a device that holds nothing gets the
    // fixture. A device that already holds a department keeps its own: the
    // switch seeds, it never overwrites.
    if (appFixture == 'one-breach' && store.departments.isEmpty) {
      try {
        await seedFixture(store);
      } catch (error, stack) {
        await recordCrash(error, stack, context: 'seedFixture');
      }
    }
    runApp(ResusRotaApp(
      store: store,
      link: link,
      sessions: sessions,
      localeOverride:
          appLocale.isEmpty ? null : Locale(appLocale),
    ));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      boot.stop();
      BootTiming.firstFrameMs = boot.elapsedMilliseconds;
    });
  }, (error, stack) {
    unawaited(recordCrash(error, stack, context: 'zone'));
  });
}
