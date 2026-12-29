/// The device solver's bridge, in plain Dart: what is sent to the page, what
/// comes back, and what the screen is allowed to say about it.
///
/// The WebView itself lives in `device_host_io.dart`; this file holds no plugin
/// and no platform code, so the wording and the decisions can be tested on
/// their own and can never drift between the two platforms.
library;

import 'dart:async';
import 'dart:convert';

/// What the page reports while a solve runs. Four a second on `tick`, so the
/// elapsed counter is alive rather than a spinner.
class DeviceSolveEvent {
  final String type;
  final int? elapsedMs;
  final String? phase;
  final String? reason;
  final String? message;

  const DeviceSolveEvent(
      {required this.type, this.elapsedMs, this.phase, this.reason, this.message});

  static DeviceSolveEvent? parse(Object? raw) {
    final map = _asMap(raw);
    if (map == null) return null;
    final type = map['type'];
    if (type is! String) return null;
    return DeviceSolveEvent(
      type: type,
      elapsedMs: (map['elapsedMs'] as num?)?.toInt(),
      phase: map['phase'] as String?,
      reason: map['reason'] as String?,
      message: map['message'] as String?,
    );
  }
}

Map<String, dynamic>? _asMap(Object? raw) {
  if (raw is Map) return raw.cast<String, dynamic>();
  if (raw is String) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return decoded.cast<String, dynamic>();
    } on FormatException {
      return null;
    }
  }
  return null;
}

/// How a device solve ended. Each kind has one sentence the screen may say, so
/// nothing is softened at the call site.
///
/// `partial` is a month the solver proved feasible but did not finish proving
/// best: the rules are met, the fairness optimum is not established. It is a
/// real month and it keeps its grid, and the app marks it provisional rather
/// than presenting it as the best month the rules allow.
enum DeviceSolveKind { proven, partial, provisional, stopped, refused, failed }

class DeviceSolveOutcome {
  final DeviceSolveKind kind;

  /// The month, when the solver proved one.
  final Map<String, dynamic>? result;

  /// Why a month is provisional: cancelled, backgrounded, or the safety limit.
  final String? reason;

  /// A refusal or a failure, in the solver's own words, shown verbatim.
  final String? message;
  final String? code;

  const DeviceSolveOutcome.proven(this.result)
      : kind = DeviceSolveKind.proven,
        reason = null,
        message = null,
        code = null;

  const DeviceSolveOutcome.partial(Map<String, dynamic> this.result)
      : kind = DeviceSolveKind.partial,
        reason = null,
        message = null,
        code = null;

  const DeviceSolveOutcome.provisional(this.reason)
      : kind = DeviceSolveKind.provisional,
        result = null,
        message = null,
        code = null;

  const DeviceSolveOutcome.stopped()
      : kind = DeviceSolveKind.stopped,
        result = null,
        reason = 'cancelled',
        message = null,
        code = null;

  const DeviceSolveOutcome.refused(this.code, this.message)
      : kind = DeviceSolveKind.refused,
        result = null,
        reason = null;

  const DeviceSolveOutcome.failed(this.message)
      : kind = DeviceSolveKind.failed,
        result = null,
        reason = null,
        code = null;

  /// The exact wording the brief fixes, so nothing is softened on the way to
  /// the screen. The safety-limit sentence is its own, because a solve stopped
  /// by a limit did not finish and may never be presented as if it had.
  static const stoppedSentence = 'You stopped the solve. This month is not proven.';
  static const backgroundedSentence =
      'The solve was interrupted when the phone went to the background. '
      'This month is not proven.';
  static const safetyLimitSentence =
      'The solve was stopped by the safety limit of 180 s before optimality was '
      'proven. This month is not proven and must not be presented as finished.';

  /// What the screen says about this outcome, or null when it says nothing.
  String? get sentence {
    switch (kind) {
      case DeviceSolveKind.proven:
      case DeviceSolveKind.partial:
        return null;
      case DeviceSolveKind.provisional:
        if (reason == 'cancelled') return stoppedSentence;
        if (reason == 'backgrounded') return backgroundedSentence;
        return safetyLimitSentence;
      case DeviceSolveKind.stopped:
        return stoppedSentence;
      case DeviceSolveKind.refused:
      case DeviceSolveKind.failed:
        return message;
    }
  }

  /// A refusal is an answer, never a reason to ask the cloud engine: the cloud
  /// engine would silently ignore the pin, which is the defect this work is
  /// for. A failure to load at all is different - the app falls back quietly.
  bool get fallsBackToCloud => kind == DeviceSolveKind.failed;

  bool get carriesMonth =>
      kind == DeviceSolveKind.proven ||
      kind == DeviceSolveKind.partial ||
      kind == DeviceSolveKind.provisional ||
      kind == DeviceSolveKind.stopped;
}

/// The call that starts a solve. The payload is encoded twice: once to JSON,
/// once more to make it a JavaScript string literal, as the bridge expects.
String startScript(Map<String, dynamic> request) =>
    'window.rotaStart(${jsonEncode(jsonEncode(request))})';

const stopScript = 'window.rotaStop()';

/// Turns the messages the page sends back into outcomes. The page posts
/// `{"handler": "rotaEvent"|"rotaResult", "payload": {...}}` on one channel.
class DeviceSolveSession {
  final Map<String, dynamic> request;
  final _outcome = Completer<DeviceSolveOutcome>();
  final _events = StreamController<DeviceSolveEvent>.broadcast();

  /// The moment a first month is on the table, if the solve runs long.
  String? progressNote;
  int elapsedMs = 0;
  bool ready = false;

  DeviceSolveSession(this.request);

  Stream<DeviceSolveEvent> get events => _events.stream;
  Future<DeviceSolveOutcome> get outcome => _outcome.future;
  bool get isDone => _outcome.isCompleted;

  /// The envelope a channel message carries: `{"handler": ..., "payload": ...}`.
  /// Exposed because the host reads it before a solve exists - the page's ready
  /// note arrives while nothing is being solved.
  static Map<String, dynamic>? envelope(Object? raw) => _asMap(raw);

  /// A message as the JavaScript channel delivers it.
  void onMessage(Object? raw) {
    final envelope = _asMap(raw);
    if (envelope == null) return;
    final handler = envelope['handler'];
    final payload = envelope['payload'];
    if (handler == 'rotaEvent') {
      _onEvent(payload);
    } else if (handler == 'rotaResult') {
      _onResult(payload);
    }
  }

  void _onEvent(Object? payload) {
    final event = DeviceSolveEvent.parse(payload);
    if (event == null) return;
    if (event.type == 'ready') {
      ready = true;
    } else if (event.type == 'tick' && event.elapsedMs != null) {
      elapsedMs = event.elapsedMs!;
    } else if (event.type == 'progress') {
      if (event.phase == 'solution' && elapsedMs > 0) {
        progressNote =
            'a month is on the table at ${(elapsedMs / 1000).round()} s, '
            'proving it is the best one found so far';
      }
    } else if (event.type == 'provisional') {
      _finish(DeviceSolveOutcome.provisional(event.reason ?? 'cancelled'));
    }
    if (!_events.isClosed) _events.add(event);
  }

  void _onResult(Object? payload) {
    final map = _asMap(payload);
    if (map == null) {
      _finish(const DeviceSolveOutcome.failed('the solver sent no answer'));
      return;
    }
    if (map['refused'] == true) {
      _finish(DeviceSolveOutcome.refused(
          map['code'] as String?, (map['message'] as String?) ?? ''));
      return;
    }
    if (map['failed'] == true) {
      _finish(DeviceSolveOutcome.failed(
          (map['message'] as String?) ?? 'the solver could not run here'));
      return;
    }
    if (map['stoppedBySafetyLimit'] == true) {
      _finish(const DeviceSolveOutcome.provisional('safetyLimit'));
      return;
    }
    if (map['provisional'] == true) {
      _finish(DeviceSolveOutcome.provisional(
          (map['reason'] as String?) ?? 'cancelled'));
      return;
    }
    // OPTIMAL is the solver saying it proved this month is the best one the
    // model admits - the same statement `proven` makes. The engine has never
    // sent `proven`, so requiring it marked every optimal month unproven and
    // the app refused a month the solver had finished with. FEASIBLE is not
    // proof and is not accepted here.
    if (map['proven'] == true || map['status'] == 'OPTIMAL') {
      _finish(DeviceSolveOutcome.proven(map));
      return;
    }
    // No month satisfies the rules and the pins. That is an answer, not a
    // failure: the solver says which way the request contradicts itself, and
    // the app shows it instead of quietly asking another engine for something
    // else.
    if (map['status'] == 'INFEASIBLE') {
      _finish(DeviceSolveOutcome.refused('infeasible',
          (map['reason'] as String?) ?? 'no month satisfies these rules and pins'));
      return;
    }
    // A feasible month the solver did not finish proving: real, not proven.
    final assignments = map['assignments'];
    if (assignments is List && assignments.isNotEmpty) {
      _finish(DeviceSolveOutcome.partial(map));
      return;
    }
    // A result that claims neither is not a month this app may present.
    _finish(const DeviceSolveOutcome.provisional('unproven'));
  }

  void _finish(DeviceSolveOutcome outcome) {
    if (!_outcome.isCompleted) _outcome.complete(outcome);
  }

  /// The page never became ready, or the app is closing the host: the solve
  /// ends as a failure, which is the quiet cloud path.
  void fail(String message) {
    if (!_outcome.isCompleted) {
      _finish(DeviceSolveOutcome.failed(message));
    }
  }

  Future<void> dispose() async {
    fail('the host closed');
    await _events.close();
  }
}
