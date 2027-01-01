// The three ways a solve can end without a month, and what each one says.
//
// They used to share one outcome: anything that was not the page's safety limit
// arrived as `stopped`, and `stopped` is the head's own cancel, so a solve that
// died while the phone was in his pocket read exactly like a solve he had
// deliberately stopped. Each ending now has its own verdict, and each test here
// says two things: what the screen is given, and that no month was saved.
//
// The sentences come from the app's own translations, read here through the same
// `L10n` the screens use, so a key that goes missing or a sentence that gets
// emptied fails this file rather than the morning.

import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/engine/device_solve.dart';
import 'package:resus_rota/src/engine/engine_route.dart';
import 'package:resus_rota/src/engine/month_engine.dart';
import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/ui/generate.dart';

/// The app's own words for the two endings, in English and Arabic, so the test
/// fails if a key is renamed, emptied or left in one language only.
const _english = L10n(Locale('en'), {});
const _arabic = L10n(Locale('ar'), {});

/// The route's answer for one attempt, as the screen would receive it.
Future<EngineRouteResult> _routeTo(EngineAttempt attempt) {
  // The device path is only asked when its engine is proven to be the server's
  // (engine_route.dart: `deviceIsCurrent`). Without an identity the route skips
  // the device path entirely and answers "every path unavailable", so these
  // tests measured the skip and not the ending they are about.
  final route = EngineRoute(
      hasServer: false,
      identity:
          const EngineIdentity(device: 'same-engine', server: 'same-engine'),
      run: (path) async {
        if (path == EnginePath.device) return attempt;
        return const EngineAttempt.unavailable();
      });
  return route.build();
}

void main() {
  test('the head stops the solve: silence, and nothing saved', () async {
    final attempt = attemptForProvisional(
        const DeviceSolveOutcome.provisional('cancelled'), _english);
    expect(attempt.verdict, AttemptVerdict.stopped,
        reason: 'his own cancel is the one ending that says nothing');

    final result = await _routeTo(attempt);
    expect(result.month, isNull, reason: 'nothing is saved');
    expect(result.stopped, isTrue);
    expect(result.interrupted, isNull,
        reason: 'a cancel is not an interruption and must not be reported as one');
  });

  test('the phone goes to the background: a sentence, and nothing saved',
      () async {
    final attempt = attemptForProvisional(
        const DeviceSolveOutcome.provisional('backgrounded'), _english);
    expect(attempt.verdict, AttemptVerdict.interrupted,
        reason: 'he did not stop it, so it must not read like a cancel');
    expect(attempt.message, _english.t('generateBackgrounded'));
    expect(attempt.message, isNotEmpty);
    expect(_arabic.t('generateBackgrounded'), isNotEmpty,
        reason: 'the sentence exists in Arabic too');

    final result = await _routeTo(attempt);
    expect(result.month, isNull, reason: 'nothing is saved');
    expect(result.stopped, isFalse);
    expect(result.interrupted, _english.t('generateBackgrounded'),
        reason: 'the screen is handed the sentence that says what happened');
  });

  test('the result comes back unproven: a sentence, and nothing saved',
      () async {
    final attempt =
        attemptForProvisional(const DeviceSolveOutcome.provisional('unproven'), _english);
    expect(attempt.verdict, AttemptVerdict.interrupted);
    expect(attempt.message, _english.t('generateUnproven'));
    expect(attempt.message, isNotEmpty);
    expect(_arabic.t('generateUnproven'), isNotEmpty);

    final result = await _routeTo(attempt);
    expect(result.month, isNull);
    expect(result.interrupted, _english.t('generateUnproven'));
  });

  test('the page safety limit still ends as a timeout, not as a month',
      () async {
    final attempt = attemptForProvisional(
        const DeviceSolveOutcome.provisional('safetyLimit'), _english);
    expect(attempt.verdict, AttemptVerdict.timedOut);
    final result = await _routeTo(attempt);
    expect(result.timedOut, isTrue);
    expect(result.month, isNull);
  });

  test('an engine result is not a month until it is proven', () {
    // The server's stopped solve: a structurally valid result, an empty
    // assignment list, and `proven: false`. Turning this into a schedule used to
    // produce a month with every post open.
    final stopped = <String, dynamic>{
      'status': 'UNKNOWN',
      'proven': false,
      'stoppedBySafetyLimit': true,
      'assignments': <dynamic>[],
      'reason': 'the solve was stopped by the safety limit before optimality '
          'was proven',
    };
    expect(unprovenRefusal(stopped), contains('safety limit'),
        reason: "the engine's own sentence is the one the head reads");

    final statusOnly = <String, dynamic>{'status': 'INFEASIBLE', 'proven': false};
    expect(unprovenRefusal(statusOnly), contains('INFEASIBLE'),
        reason: 'a result with no sentence still says what state it is in');

    // The head's decision of 30 December 2026 22:38 changed what the last two
    // assertions can say. A body with no assignments is still not a month -
    // that is the stopped solve above, and the reason it is refused is that it
    // carries nothing to build. What no longer decides is the word the engine
    // puts on it: `proven` and OPTIMAL stopped being the price of a month.
    final provenButEmpty =
        <String, dynamic>{'status': 'OPTIMAL', 'proven': true};
    expect(unprovenRefusal(provenButEmpty), contains('OPTIMAL'),
        reason: 'no assignments is no month, whatever it is called');

    final feasibleWithAMonth = <String, dynamic>{
      'status': 'FEASIBLE',
      'clean': true,
      'assignments': [
        {'date': '2027-01-01', 'code': 'A', 'doctorId': 'doc-alpha'},
      ],
    };
    expect(unprovenRefusal(feasibleWithAMonth), isNull,
        reason: 'a clean FEASIBLE month is a month: proven is not a condition');
  });

  test('a month is provisional unless the thing that built it proved it', () {
    final built = MonthSchedule(
      year: 2027,
      month: 1,
      days: const <String, List<Slot>>{},
      report: const GenerationReport(required: 0, filled: 0),
    );
    expect(built.provisional, isTrue,
        reason: 'the default is "not proven", so a path that forgets the '
            'question cannot claim a proven month');
  });
}
