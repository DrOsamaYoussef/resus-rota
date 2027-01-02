/// Which engine builds the month, in which order, and what each answer means.
///
/// The order is the whole point of the device solver existing: the server first
/// when the department has one, the phone's own solver when there is no server
/// or the server cannot be reached, and the offline greedy scaffold only when
/// the phone cannot solve either. Before this file the phone was never asked,
/// so a department without a server went straight to the scaffold.
///
/// A refusal ends the route. A refusal means the request contradicts itself -
/// a pin on a day the coverage does not offer, a rule the model cannot honour -
/// and building something else would hide the contradiction instead of showing
/// it.
///
/// Nothing here knows about WebViews, isolates or dialogs: it is given a way to
/// run one path and it decides what to do with the answer, so the route can be
/// tested without a phone or a server.
library;

import '../model/model.dart';

/// The three engines a month can come from.
/// Where a month may be built. Two paths, and no third: his decision of
/// 2 January 2027 - «الغي قاعدة الاوف لاين» - one engine builds the app's
/// months, and a month built by a different one is not a month the department
/// can sign. The offline scaffold (`local-greedy-1`) is gone from this enum, not
/// disabled and not hidden: it cannot be asked for.
enum EnginePath { server, device }

/// What one path did.
enum AttemptVerdict {
  /// A month came back.
  done,

  /// This path could not be tried or could not answer; the next one is asked.
  unavailable,

  /// The request contradicts itself. There is no month, and no other engine
  /// should be asked to invent one.
  refused,

  /// The solve was stopped by a time limit. Nothing is saved.
  timedOut,

  /// The solve ended without a month and not because the head said so: the
  /// phone went to the background, or the result came back unproven. It is not
  /// a cancel, so it is not silent, and it is not a month either.
  interrupted,

  /// The head stopped it. Nothing is saved.
  stopped,
}

/// One path's answer.
class EngineAttempt {
  final MonthSchedule? month;
  final AttemptVerdict verdict;

  /// The engine's own words when it refused, shown to the head.
  final String? message;

  const EngineAttempt.month(MonthSchedule this.month)
      : verdict = AttemptVerdict.done,
        message = null;
  const EngineAttempt.unavailable([this.message])
      : month = null,
        verdict = AttemptVerdict.unavailable;
  const EngineAttempt.refused(this.message)
      : month = null,
        verdict = AttemptVerdict.refused;
  const EngineAttempt.timedOut()
      : month = null,
        verdict = AttemptVerdict.timedOut,
        message = null;
  const EngineAttempt.stopped()
      : month = null,
        verdict = AttemptVerdict.stopped,
        message = null;
  const EngineAttempt.interrupted(this.message)
      : month = null,
        verdict = AttemptVerdict.interrupted;
}

/// How the route ended.
class EngineRouteResult {
  /// The month, when one was built.
  final MonthSchedule? month;

  /// Which path built it.
  final EnginePath? path;

  /// The engine's own words when the request was refused.
  final String? refusal;

  /// The solve was stopped by a time limit: say so, save nothing.
  final bool timedOut;

  /// The solve ended without a month and not because the head stopped it. The
  /// sentence is the engine's own, and the screen says it: a backgrounded solve
  /// and an unproven one both used to arrive here as a cancel and read as
  /// silence.
  final String? interrupted;

  /// The head stopped it: say nothing, save nothing.
  final bool stopped;

  /// Why the paths that could not answer could not answer. The engine's own
  /// words when it said any: a refusal and a dead host used to arrive on screen
  /// as the same sentence, which is how an evening got spent guessing.
  final String? unavailableReason;

  const EngineRouteResult(
      {this.month,
      this.path,
      this.refusal,
      this.timedOut = false,
      this.interrupted,
      this.stopped = false,
      this.unavailableReason});
}

/// The order the engines are asked in.
///
/// With no server the phone is asked first: it is the only real engine such a
/// department has, and asking the scaffold first would put a provisional month
/// on screen while a proven one was one step away.
List<EnginePath> engineOrder({required bool hasServer}) => hasServer
    ? const [EnginePath.server, EnginePath.device]
    : const [EnginePath.device];

/// The engine compiled into the phone's bundle, and the engine the server says
/// it is running.
///
/// The phone's model is a port, and a port drifts: on 30 December 2026 the one
/// in the app was pinned to an engine from before the leave change the head
/// approved, so an offline solve would have produced a month that quietly
/// disagreed with the server's on the number a doctor on leave carries. A month
/// built on an older engine is a wrong month delivered without a word, which is
/// worse than "you need a connection for this one".
class EngineIdentity {
  /// The engine the device bundle carries. Null when the build carries none.
  final String? device;

  /// What the server reported last. Null when it was never reached.
  final String? server;

  const EngineIdentity({this.device, this.server});

  /// True only when both are known and equal. Unknown is not current: a build
  /// that cannot prove its engine matches does not get to build a month offline.
  bool get deviceIsCurrent =>
      device != null && server != null && device == server;

  String get behindReason =>
      "the phone's engine is ${device ?? 'unknown'} and the server's is "
      "${server ?? 'unknown'}: connect once so the phone builds with the "
      'current engine';
}

class EngineRoute {
  final bool hasServer;

  /// Which engine the phone carries and which the server runs.
  final EngineIdentity identity;

  /// Runs one path. Supplied by the screen, which knows about dialogs.
  final Future<EngineAttempt> Function(EnginePath path) run;

  const EngineRoute({required this.hasServer, this.identity = const EngineIdentity(), required this.run});

  Future<EngineRouteResult> build() async {
    final reasons = <String>[];
    for (final path in engineOrder(hasServer: hasServer)) {
      // The device path is only asked when its engine is proven to be the
      // server's. Otherwise the phone is skipped, and the screen is told why.
      if (path == EnginePath.device && !identity.deviceIsCurrent) {
        reasons.add(identity.behindReason);
        continue;
      }
      final attempt = await run(path);
      if (attempt.month != null) {
        return EngineRouteResult(
            month: attempt.month,
            path: path,
            unavailableReason: reasons.isEmpty ? null : reasons.join(' \u00b7 '));
      }
      switch (attempt.verdict) {
        case AttemptVerdict.refused:
          return EngineRouteResult(
              refusal: attempt.message,
              unavailableReason: reasons.isEmpty ? null : reasons.join(' \u00b7 '));
        case AttemptVerdict.timedOut:
          return const EngineRouteResult(timedOut: true);
        case AttemptVerdict.interrupted:
          return EngineRouteResult(
              interrupted: attempt.message,
              unavailableReason: reasons.isEmpty ? null : reasons.join(' \u00b7 '));
        case AttemptVerdict.stopped:
          return const EngineRouteResult(stopped: true);
        case AttemptVerdict.unavailable:
        case AttemptVerdict.done:
          final why = attempt.message;
          if (why != null && why.isNotEmpty) reasons.add(why);
          continue;
      }
    }
    // Every path was unavailable. A stale device engine is a refusal, not a
    // silence: there is no month, and the reason is the one the screen shows.
    if (!identity.deviceIsCurrent && identity.device != null) {
      return EngineRouteResult(
          refusal: identity.behindReason,
          unavailableReason: reasons.isEmpty ? null : reasons.join(' \u00b7 '));
    }
    // The caller shows what they said; a build that produced nothing is not a
    // month and is not saved.
    return EngineRouteResult(
        unavailableReason: reasons.isEmpty ? null : reasons.join(' \u00b7 '));
  }
}
