import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../config.dart';
import '../engine/background.dart';
import '../engine/device_engine.dart';
import '../engine/device_host.dart';
import '../engine/device_solve.dart';
import '../engine/engine_route.dart';
import '../engine/generator.dart' show GenerationStatus;
import '../engine/month_engine.dart';
import '../l10n/l10n.dart';
import '../model/model.dart';
import '../store/store.dart';

/// Builds the month under the shell and puts it on screen.
///
/// Rule 14: the month is a preview the moment it exists, before anything is
/// saved. Rule 13: it is a draft until it is saved or approved. Rule 27: the
/// days already worked do not move, so a month rebuilt mid-flight freezes them.
///
/// Rule 64: nothing is built for a department that has not finished the guided
/// path, so the caller asks [canBuild] first and the button is disabled, not
/// silent.
///
/// Which engine answers is [EngineRoute]'s decision, not this file's: the
/// server when the department has one, the phone's own solver when there is no
/// server or the server cannot be reached, and the offline scaffold only when
/// the phone cannot solve either. The month carries the path it came from in
/// its `solverVersion` - `server`, `device:<version>` or `local-greedy-1` - so
/// a month can always be traced to what built it.
Future<void> buildMonth(
  BuildContext context,
  AppStore store,
  int year,
  int month,
) async {
  final l = L10n.of(context);
  var config = store.config;
  if (config == null) return;

  // Rule 42, and the one place it is asked: the night window decides what
  // counts as a night, and fairness counts nights, so a month built on a window
  // nobody chose is a fairness number about the code rather than the department.
  // It is asked once, at the first build, and the answer generates the month in
  // the same action. A head who wants a roster is not stopped every month by a
  // setting he answered once.
  if (needsNightWindowConfirmation(config)) {
    final confirmed = await confirmNightWindowOnce(context, store, config);
    if (!context.mounted) return;
    if (confirmed == null) return; // backed out: nothing is built
    config = confirmed;
  }

  // Rule 42's gate above may have written `config`, and a local that is written
  // after the null check is not promoted by the analyzer. So the narrowed value
  // is taken here, AFTER the gate, so it carries the window the head just
  // confirmed and not the one he replaced.
  final DepartmentConfig cfg = config;

  final standing = store.monthFor(year, month);
  final now = DateTime.now();
  final freeze = standing != null && now.year == year && now.month == month
      ? DateTime(now.year, now.month, now.day)
      : null;

  // The server's engine, as it last reported itself. Asked now, and remembered
  // when it answers: the phone's engine is only allowed to build a month when it
  // can be proven to be the same one. A server that cannot be reached leaves the
  // last known value in place - a stale proof is not a proof, but a null one
  // refuses every offline month, so the last answer is kept and the comparison
  // stays real.
  if (AppConfig.hasServer) {
    final fresh =
        await RemoteEngine(Uri.parse(AppConfig.engineUrl)).fetchEngineDigest();
    if (fresh != null && fresh != store.serverEngineSha) {
      await store.setServerEngineSha(fresh);
    }
  }
  final String? serverEngineSha = store.serverEngineSha;
  final route = EngineRoute(
    // Which engine the phone carries, and which one the server said it runs.
    // A month built on an older engine is refused rather than shown.
    identity: EngineIdentity(device: kDeviceEngineSha, server: serverEngineSha),
    hasServer: AppConfig.hasServer,
    run: (path) =>
        _runPath(context, store, cfg, path, year, month, standing, freeze),
  );
  final result = await route.build();
  if (!context.mounted) return;

  if (result.timedOut) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(l.t('generateTooLong')),
        duration: const Duration(seconds: 10)));
    return;
  }
  if (result.interrupted != null) {
    // Not a cancel and not a month: the solve ended on its own and the sentence
    // says which way. Nothing was saved, and nothing pretends it was.
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(result.interrupted!),
        duration: const Duration(seconds: 10)));
    return;
  }
  if (result.refusal != null) {
    // The engine's own words, after the app's sentence: the reason a month
    // cannot be built is the useful part, and it is not something the app can
    // say for the engine.
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('${l.t('generateFailed')}: ${result.refusal}'),
        duration: const Duration(seconds: 10)));
    return;
  }
  final schedule = result.month;
  if (schedule == null) {
    // Stopped by the head: nothing is saved, and the screen says so instead of
    // going quiet and leaving the button looking like it did nothing.
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(l.t('generateCancelled')),
        duration: const Duration(seconds: 10)));
    return;
  }

  store.setPreview(schedule);
  await store.saveMonthForActive(schedule);
  if (!context.mounted) return;
  final said = switch (result.path) {
    EnginePath.device => l.t('solvedOnDevice'),
    EnginePath.offline =>
      AppConfig.hasServer ? l.t('fellBackToOffline') : l.t('provisional'),
    _ => null,
  };
  if (said != null) {
    final why = result.unavailableReason;
    final text = (why == null || why.isEmpty) ? said : '$said \u00b7 $why';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(text), duration: const Duration(seconds: 15)));
  }
}

/// True when this department has never confirmed its night start, so the next
/// build has to ask before it runs.
bool needsNightWindowConfirmation(DepartmentConfig config) =>
    !config.rules.nightWindowSet;

/// The one-time night-start confirmation, shown before the first build. R-44
/// and G-25 leave one number to confirm: the time night begins. There is no end
/// to ask for, so the dialog asks nothing else.
///
/// It is not a warning in a tab the head may never open: the failure it guards
/// against is a fairness count on a window nobody chose, and that looks right on
/// screen. It is also not a permanent gate: it is asked once per department, at
/// the moment it matters, and confirming it builds the month.
///
/// Returns the saved department when the head confirms, and null when he backs
/// out - in which case nothing is built.
Future<DepartmentConfig?> confirmNightWindowOnce(
    BuildContext context, AppStore store, DepartmentConfig config) async {
  final l = L10n.of(context);
  var startHour = config.rules.nightStartMin ~/ 60;

  String hh(int h) => '${h.toString().padLeft(2, '0')}:00';

  final confirmed = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        scrollable: true,
        title: Text(l.t('nightWindow')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l.t('nightWindowAsk')),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: Text(l.t('nightStartsAt'))),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.remove_circle_outline, size: 20),
                  onPressed: () => setLocal(() => startHour = (startHour + 23) % 24),
                ),
                Text(l.digits(hh(startHour))),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.add_circle_outline, size: 20),
                  onPressed: () => setLocal(() => startHour = (startHour + 1) % 24),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l.t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l.t('confirmNightWindow')),
          ),
        ],
      ),
    ),
  );

  if (confirmed != true) return null;
  final next = config.copyWith(
    rules: config.rules.copyWith(
      nightStartMin: startHour * 60,
      nightWindowSet: true,
    ),
  );
  await store.saveConfig(next);
  return next;
}

/// What a screen may say about a path that could not answer.
///
/// The engine's own words when it spoke; nothing when the request never got an
/// answer, because a transport failure's text is a Dart exception, not a
/// sentence a head of department can use. Split on 22 Dec after the sweep read
/// the live banner: "...built offline and is provisional · ClientException:
/// Failed to fetch, uri=https://engine.resuspass.com/solve".
String? unavailableMessageFor(Object error) {
  if (error is EngineUnavailable) return error.message;
  return null;
}

/// What a solve that ended without a month becomes.
///
/// Three endings share one outcome, and only one of them is the head's cancel:
/// the page's safety limit, the phone going to the background, and a result that
/// came back unproven. The first is a hang he has to hear about; the other two
/// are not his doing and must not read like his cancel. Each gets its own
/// sentence, and none of them is a month.
EngineAttempt attemptForProvisional(DeviceSolveOutcome outcome, L10n l) {
  return switch (outcome.reason) {
    'safetyLimit' => const EngineAttempt.timedOut(),
    'backgrounded' => EngineAttempt.interrupted(l.t('generateBackgrounded')),
    'unproven' => EngineAttempt.interrupted(l.t('generateUnproven')),
    _ => const EngineAttempt.stopped(),
  };
}

/// One path, run. Each engine answers in its own vocabulary; this turns the
/// three of them into one [EngineAttempt] so the route can decide.
Future<EngineAttempt> _runPath(
  BuildContext context,
  AppStore store,
  DepartmentConfig config,
  EnginePath path,
  int year,
  int month,
  MonthSchedule? standing,
  DateTime? freeze,
) async {
  // Rule 16: the month before is read, not typed. Every path is handed the
  // previous month's saved roster, so a doctor's last shift and the run he
  // ended the month on cross into this month on the server, on the phone and
  // offline alike. The store reads it the same way in AppStore.generateMonth.
  final previous = month == 1
      ? store.monthFor(year - 1, 12)
      : store.monthFor(year, month - 1);
  switch (path) {
    case EnginePath.server:
      try {
        // The server path is the one a real department takes, and a solve there
        // runs for about a minute. A minute of waiting has to look like a
        // minute of work, so this path carries the same wait surface the device
        // path has: the dialog, its bar and its live counter, from the moment
        // the request goes out until the job answers.
        final made = await _withServerWait(
          context,
          () => RemoteEngine(Uri.parse(AppConfig.engineUrl)).generate(
            config,
            year,
            month,
            existing: standing,
            previousMonth: previous,
            frozenUntil: freeze,
            ledger: store.ledgerFor(config.id, year),
          ),
        );
        return EngineAttempt.month(made);
      } on EngineRefused catch (e) {
        // A refusal ends the route: the engine reached a decision about this
        // month, and the device or the offline scaffold building a different
        // month would hide the contradiction instead of showing it.
        return EngineAttempt.refused(e.message);
      } on EngineUnavailable catch (e) {
        // The engine's own sentence travels: a status and a body from the
        // engine is the useful part, and the generic banner was hiding it.
        return EngineAttempt.unavailable(e.message);
      } on Object catch (e) {
        // A request that never got an answer has no reason to show. The class
        // name of a Dart exception means nothing to a head of department and
        // makes the app look broken; the banner says only that the engine could
        // not be reached. The engine's own words still travel when it gave any
        // (EngineUnavailable above); this text goes to the console, where
        // whoever is diagnosing it can read it.
        debugPrint('engine unreachable: $e');
        return EngineAttempt.unavailable(unavailableMessageFor(e));
      }
    case EnginePath.device:
      return _onDevice(context, store, config, year, month, standing, freeze);
    case EnginePath.offline:
      final made = await _inBackground(
          context, store, config, year, month, standing, freeze);
      return made == null
          ? const EngineAttempt.stopped()
          : EngineAttempt.month(made);
  }
}

/// The server's wait: the dialog that says the month is being built.
///
/// It is raised here, around the server call and nothing else, so the device
/// and offline paths keep their own dialog and a month that falls through to
/// them never carries two. It comes down on every ending - a month, a refusal,
/// a timeout, a crash - because it comes down in a finally, and the notifier is
/// disposed only after the dialog has finished leaving the screen.
Future<MonthSchedule> _withServerWait(
  BuildContext context,
  Future<MonthSchedule> Function() run,
) async {
  final started = DateTime.now();
  final elapsed = ValueNotifier<Duration>(Duration.zero);
  final timer = Timer.periodic(const Duration(milliseconds: 200), (_) {
    elapsed.value = DateTime.now().difference(started);
  });
  var dismissed = false;
  void close() {
    if (dismissed) return;
    dismissed = true;
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
    }
  }

  final dialog = showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => GenerationProgressDialog(elapsed: elapsed),
  );
  try {
    return await run();
  } finally {
    timer.cancel();
    close();
    await dialog;
    elapsed.dispose();
  }
}

/// The phone's own solver: CP-SAT in WebAssembly, against the bundle the app
/// already ships. Every way it can end is an answer, and none of them throws.
Future<EngineAttempt> _onDevice(
  BuildContext context,
  AppStore store,
  DepartmentConfig config,
  int year,
  int month,
  MonthSchedule? standing,
  DateTime? freeze,
) async {
  // Rule 16: the phone is handed the same previous month the server is.
  final previous = month == 1
      ? store.monthFor(year - 1, 12)
      : store.monthFor(year, month - 1);
  final host = DeviceSolveHost();
  var ready = false;
  try {
    ready = await host.start();
  } on Object {
    ready = false;
  }
  if (!ready || host.widget == null || !context.mounted) {
    await host.dispose();
    return const EngineAttempt.unavailable();
  }
  try {
    final request = deviceSolveRequest(
      config,
      year,
      month,
      existing: standing,
      previousMonth: previous,
      frozenUntil: freeze,
      ledger: store.ledgerFor(config.id, year),
    );
    final outcome = await _withDeviceDialog(context, host, request);
    if (outcome == null) return const EngineAttempt.stopped();
    switch (outcome.kind) {
      case DeviceSolveKind.proven:
      case DeviceSolveKind.partial:
        return EngineAttempt.month(
            deviceSchedule(config, year, month, outcome.result!));
      case DeviceSolveKind.refused:
        return EngineAttempt.refused(outcome.message);
      case DeviceSolveKind.stopped:
        return const EngineAttempt.stopped();
      case DeviceSolveKind.provisional:
        // Three ways a solve can end without a month, and only one of them is
        // the head's own cancel. The page's safety limit is a hang he has to
        // hear about, not a silent fall to another engine that would take as
        // long. The phone going to the background happened while it was in his
        // pocket, and an unproven result is a solve that finished without
        // proving anything - both used to arrive here as `stopped` and read as
        // silence, which is how a solve that died and a solve he cancelled
        // became the same event.
        return attemptForProvisional(outcome, L10n.of(context));
      case DeviceSolveKind.failed:
        // The page never came up, or died without a word: the quiet path.
        return const EngineAttempt.unavailable();
    }
  } finally {
    await host.dispose();
  }
}

/// The dialog that says the month is being built, with the WebView inside it
/// and a way to stop. Returns null when the head stopped it.
Future<DeviceSolveOutcome?> _withDeviceDialog(
  BuildContext context,
  DeviceSolveHost host,
  Map<String, dynamic> request,
) async {
  final started = DateTime.now();
  final elapsed = ValueNotifier<Duration>(Duration.zero);
  final timer = Timer.periodic(const Duration(milliseconds: 250), (_) {
    elapsed.value = DateTime.now().difference(started);
  });
  final answer = Completer<DeviceSolveOutcome?>();
  var dismissed = false;
  void close() {
    if (dismissed) return;
    dismissed = true;
    if (context.mounted) {
      Navigator.of(context, rootNavigator: true).pop();
    }
  }

  final dialog = showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _DeviceProgressDialog(
      elapsed: elapsed,
      onStop: () {
        unawaited(host.stop());
        if (!answer.isCompleted) answer.complete(null);
        close();
      },
      page: host.widget,
    ),
  );
  unawaited(host.solve(request).then((outcome) {
    if (!answer.isCompleted) answer.complete(outcome);
  }, onError: (Object error) {
    if (!answer.isCompleted) {
      answer.complete(DeviceSolveOutcome.failed('the solve failed: $error'));
    }
  }));

  final outcome = await answer.future;
  timer.cancel();
  close();
  await dialog;
  elapsed.dispose();
  return outcome;
}

/// The build's dialog: the title, the bar, the seconds, and - when the build is
/// the page's own engine - how far the search has got and a Stop that stops it.
///
/// A server solve cannot be cancelled from here, so a caller that has no stop
/// passes none: a button that does nothing when pressed would be a second lie.
class GenerationProgressDialog extends StatelessWidget {
  final ValueListenable<Duration> elapsed;

  /// The search's own ceiling, when the caller knows it: the head is told what
  /// the wait is against, not only how long it has been. Null leaves the line
  /// as it was - a caller that cannot say must not invent a limit.
  final Duration? ceiling;

  /// How many attempts the search has run of how many it was allowed. Null when
  /// the caller cannot say, in which case the dialog says nothing about it.
  final ValueListenable<(int, int)?>? progress;

  /// The search's four live numbers: the stage it is held back by, the attempt
  /// it is on, the cover the best month so far holds, and the clock. Null when
  /// the caller has nothing to say, and then the dialog says nothing.
  final ValueListenable<GenerationStatus?>? status;
  final VoidCallback? onStop;

  const GenerationProgressDialog(
      {super.key,
      required this.elapsed,
      this.ceiling,
      this.progress,
      this.status,
      this.onStop});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    return AlertDialog(
        scrollable: true,
      title: Text(l.t('generating')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const LinearProgressIndicator(),
          const SizedBox(height: 12),
          ValueListenableBuilder<Duration>(
            valueListenable: elapsed,
            // The seconds the build has taken: a number and its unit as one
            // left-to-right run (item 50), so "12.3 s" cannot come out "s 3.12".
            builder: (context, value, _) => Text(
              // Elapsed against the ceiling: one number beside the number it is
              // measured against, so "12.3 s" and "of 2:00" cannot be read as
              // two separate facts.
              ceiling == null
                  ? l.digits(
                      '${(value.inMilliseconds / 1000).toStringAsFixed(1)} s')
                  : '${l.digits('${(value.inMilliseconds / 1000).toStringAsFixed(1)} s')}'
                      ' ${l.t('generateOfCeiling')} '
                      '${l.digits('${ceiling!.inMinutes}:${(ceiling!.inSeconds % 60).toString().padLeft(2, '0')}')}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          if (progress != null)
            ValueListenableBuilder<(int, int)?>(
              valueListenable: progress!,
              builder: (context, value, _) {
                if (value == null) return const SizedBox.shrink();
                final (done, total) = value;
                return Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l.t('generateProgressOf')
                            .replaceAll('{done}', l.digits('$done'))
                            .replaceAll('{total}', l.digits('$total')),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(l.t('generateProgressLabel'),
                          style: Theme.of(context).textTheme.bodySmall),
                      if (status != null)
                        ValueListenableBuilder<GenerationStatus?>(
                          valueListenable: status!,
                          builder: (context, s, _) {
                            if (s == null) return const SizedBox.shrink();
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '${l.t('generateStage')} '
                                  '${l.t('stage_${s.stage}')}',
                                  style:
                                      Theme.of(context).textTheme.bodyMedium,
                                ),
                                Text(
                                  l.t('generateCoverage')
                                      .replaceAll('{done}', l.digits('${s.covered}'))
                                      .replaceAll('{total}', l.digits('${s.required}')),
                                  style:
                                      Theme.of(context).textTheme.bodyMedium,
                                ),
                              ],
                            );
                          },
                        ),
                    ],
                  ),
                );
              },
            ),
          const SizedBox(height: 8),
          Text(l.t('generatingBodyServer'),
              style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
      actions: [
        if (onStop != null)
          TextButton(onPressed: onStop, child: Text(l.t('stop'))),
      ],
    );
  }
}

class _DeviceProgressDialog extends StatelessWidget {
  final ValueListenable<Duration> elapsed;
  final VoidCallback onStop;
  final Widget? page;

  const _DeviceProgressDialog({
    required this.elapsed,
    required this.onStop,
    this.page,
  });

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    return AlertDialog(
        scrollable: true,
      title: Text(l.t('generating')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const LinearProgressIndicator(),
          const SizedBox(height: 12),
          ValueListenableBuilder<Duration>(
            valueListenable: elapsed,
            // The seconds the build has taken: a number and its unit as one
            // left-to-right run (item 50), so "12.3 s" cannot come out "s 3.12".
            builder: (context, value, _) => Text(
              l.digits(
                  '${(value.inMilliseconds / 1000).toStringAsFixed(1)} s'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          const SizedBox(height: 8),
          Text(l.t('generatingBody'),
              style: Theme.of(context).textTheme.bodySmall),
          if (page != null)
            // The solver's home, one pixel square and all but invisible. It is
            // mounted while this dialog is up, so closing the dialog takes the
            // page, its worker and the loopback server with it.
            SizedBox(
              width: 1,
              height: 1,
              child: Opacity(opacity: 0.01, child: page),
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: onStop, child: Text(l.t('stop'))),
      ],
    );
  }
}

/// The offline engine, off this thread, behind a dialog that says it is working
/// and offers a way to stop. Returns null when the head stopped it.
Future<MonthSchedule?> _inBackground(
  BuildContext context,
  AppStore store,
  DepartmentConfig config,
  int year,
  int month,
  MonthSchedule? standing,
  DateTime? freeze,
) async {
  final l = L10n.of(context);
  // Rule 16: the offline engine reads the previous month too.
  final previous = month == 1
      ? store.monthFor(year - 1, 12)
      : store.monthFor(year, month - 1);
  final job = BackgroundGeneration();
  var stopped = false;
  var dismissed = false;
  final dialog = showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
        scrollable: true,
      title: Text(l.t('generating')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const LinearProgressIndicator(),
          const SizedBox(height: 12),
          Text(l.t('generatingBody'),
              style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () {
            stopped = true;
            dismissed = true;
            job.stop();
            Navigator.pop(context);
          },
          child: Text(l.t('stop')),
        ),
      ],
    ),
  );
  await Future<void>.delayed(const Duration(milliseconds: 40));
  try {
    final made = await job
        .run(config, year, month,
            seed: year * 100 + month,
            existing: standing,
            previousMonth: previous,
            frozenUntil: freeze,
            ledger: store.ledgerFor(config.id, year))
        .timeout(const Duration(seconds: 90));
    if (!context.mounted) return null;
    if (!dismissed) {
      dismissed = true;
      Navigator.of(context, rootNavigator: true).pop();
    }
    await dialog;
    return stopped ? null : made;
  } on TimeoutException {
    job.stop();
    if (!context.mounted) return null;
    if (!dismissed) {
      dismissed = true;
      Navigator.of(context, rootNavigator: true).pop();
    }
    await dialog;
    if (!context.mounted) return null;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(l.t('generateTooLong')),
        duration: const Duration(seconds: 10)));
    return null;
  } catch (error) {
    job.stop();
    if (!context.mounted) return null;
    if (!dismissed) {
      dismissed = true;
      Navigator.of(context, rootNavigator: true).pop();
    }
    await dialog;
    if (!context.mounted) return null;
    final said = error is Error && error.toString().isEmpty
        ? error.runtimeType.toString()
        : error.toString();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('${l.t('generateFailed')}: $said'),
        duration: const Duration(seconds: 10)));
    return null;
  }
}

/// Builds the month through the store, with the progress dialog over it.
///
/// The dialog is the one the server route already uses - title, bar and live
/// counter - and the work is [AppStore.generateMonth], so the Generate button
/// has one path and one set of tests. It never throws at a screen: the result
/// carries either the month or the key of the sentence to show.
Future<MonthGeneration> generateMonthWithProgress(
  BuildContext context,
  AppStore store, {
  int? year,
  int? month,
}) async {
  // A number larger than the days the doctor can work is not a wall: the
  // number is the head's. It is said before the build, with the numbers, so the
  // month is never built short by a figure the calendar could not hold without
  // him having been told (measured 28 December 2026: 8 for a doctor who left on
  // 8 January, and the month ended 7/8).
  final check = store.numberCheckFor(year: year, month: month);
  if (!check.isEmpty && context.mounted) {
    final said = await showDialog<bool>(
      context: context,
      builder: (inner) {
        final li = L10n.of(inner);
        return AlertDialog(
        scrollable: true,
          title: Text(li.t('numberBeyondTitle')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final warning in check.doctors)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(li
                      .t('numberBeyondLine')
                      .replaceAll('{name}', warning.doctorName)
                      .replaceAll('{number}', li.digits('${warning.number}'))
                      .replaceAll('{days}', li.digits('${warning.availableDays}'))
                      .replaceAll('{max}', li.digits('${warning.maxPossible}'))),
                ),
              if (check.totalBeyond)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(li
                      .t('numbersBeyondTotal')
                      .replaceAll('{numbers}', li.digits('${check.numbersTotal}'))
                      .replaceAll('{days}', li.digits('${check.daysTotal}'))),
                ),
              Text(li.t('numberBeyondBody'),
                  style: Theme.of(inner).textTheme.bodySmall),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(inner).pop(false),
                child: Text(li.t('cancel'))),
            TextButton(
                onPressed: () => Navigator.of(inner).pop(true),
                child: Text(li.t('continueAnyway'))),
          ],
        );
      },
    );
    if (said != true) {
      return const MonthGeneration(errorKey: 'generateCancelled');
    }
    if (!context.mounted) {
      return const MonthGeneration(errorKey: 'generateCancelled');
    }
  }
  final elapsed = ValueNotifier<Duration>(Duration.zero);
  final progress = ValueNotifier<(int, int)?>(null);
  final status = ValueNotifier<GenerationStatus?>(null);
  final watch = Stopwatch()..start();
  final ticker = Timer.periodic(const Duration(milliseconds: 100), (_) {
    elapsed.value = watch.elapsed;
  });
  BuildContext? dialogContext;
  final dialog = showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (inner) {
      dialogContext = inner;
      return GenerationProgressDialog(
        elapsed: elapsed,
        // Setting S40: the department's own budget, the number the search is
        // actually held to.
        ceiling: Duration(
            minutes: store.activeDepartment?.rules.searchBudgetMinutes ?? 2),
        progress: progress,
        status: status,
        onStop: store.stopGeneration,
      );
    },
  );
  try {
    return await store.generateMonth(year: year, month: month,
        onProgress: (done, total) => progress.value = (done, total),
        onStatus: (s) => status.value = s);
  } finally {
    ticker.cancel();
    watch.stop();
    final ctx = dialogContext;
    if (ctx != null && ctx.mounted) {
      Navigator.of(ctx, rootNavigator: true).pop();
    }
    await dialog;
    elapsed.dispose();
    progress.dispose();
    status.dispose();
  }
}
