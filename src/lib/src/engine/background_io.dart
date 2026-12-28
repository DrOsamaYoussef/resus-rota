import 'dart:isolate';

import '../model/model.dart';
import 'generator.dart';
import 'ledger.dart';

/// Builds a month off the screen's thread, so the screen can say it is working
/// and the head can stop it.
///
/// The greedy engine is the offline fallback: it is the only engine that runs on
/// the device, and a big roster makes it slow. A generate that shows nothing
/// while it chews looks like a dead button, which is exactly what it looked
/// like before this existed.
class BackgroundGeneration {
  /// Which implementation this is, so a test can tell the two apart.
  static const String implementation = 'isolate';

  Isolate? _isolate;
  ReceivePort? _port;

  /// Runs one month. Returns null when the head stopped it.
  Future<MonthSchedule?> run(DepartmentConfig config, int year, int month,
      {int seed = 0,
      MonthSchedule? previousMonth,
      MonthSchedule? existing,
      DateTime? frozenUntil,
      YearLedger? ledger,
      int attempts = 600,
      void Function(int done, int total)? onProgress,
      void Function(GenerationStatus status)? onStatus}) async {
    final port = ReceivePort();
    _port = port;
    final payload = <String, dynamic>{
      'config': config.toJson(),
      'year': year,
      'month': month,
      'seed': seed,
      'attempts': attempts,
      if (previousMonth != null) 'previousMonth': previousMonth.toJson(),
      'existing': existing?.toJson(),
      'frozenUntil': frozenUntil?.toIso8601String(),
      if (ledger != null) 'ledger': ledger.toJson(),
    };
    _isolate = await Isolate.spawn(_entry, [port.sendPort, payload]);
    // The isolate says where the search is after every attempt, so the dialog
    // can count instead of only clocking. The last message is the month.
    Map<String, dynamic> map = const {};
    await for (final message in port) {
      final got = (message as Map).cast<String, dynamic>();
      final progress = got['progress'];
      if (progress is List) {
        onProgress?.call(
            (progress[0] as num).toInt(), (progress[1] as num).toInt());
        final status = got['status'];
        if (status is Map) onStatus?.call(_statusFrom(status));
        continue;
      }
      map = got;
      break;
    }
    port.close();
    _port = null;
    _isolate = null;
    if (map['ok'] == null) {
      throw StateError('${map['error'] ?? 'the engine stopped'}');
    }
    return MonthSchedule.fromJson(
        (map['ok'] as Map).cast<String, dynamic>());
  }

  /// Stops the work. Nothing is half-saved: the month only exists when the
  /// engine returns it.
  void stop() {
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _port?.close();
    _port = null;
  }

  /// The status as it crossed the isolate: plain values, no objects.
  static GenerationStatus _statusFrom(Map raw) {
    final map = raw.cast<String, dynamic>();
    int at(String key) => (map[key] as num?)?.toInt() ?? 0;
    return GenerationStatus(
      stage: (map['stage'] as String?) ?? '',
      stageIndex: at('stageIndex'),
      stages: at('stages'),
      attempts: at('attempts'),
      attemptBudget: at('attemptBudget'),
      covered: at('covered'),
      required: at('required'),
      elapsedMs: at('elapsedMs'),
      ceilingMs: at('ceilingMs'),
    );
  }

  static void _entry(List<Object> args) {
    final send = args[0] as SendPort;
    final payload = (args[1] as Map).cast<String, dynamic>();
    try {
      final config = DepartmentConfig.fromJson(
          (payload['config'] as Map).cast<String, dynamic>());
      final previous = payload['previousMonth'] == null
          ? null
          : MonthSchedule.fromJson(
              (payload['previousMonth'] as Map).cast<String, dynamic>());
      final existing = payload['existing'] == null
          ? null
          : MonthSchedule.fromJson(
              (payload['existing'] as Map).cast<String, dynamic>());
      final frozen = payload['frozenUntil'] == null
          ? null
          : DateTime.parse(payload['frozenUntil'] as String);
      final ledger = payload['ledger'] == null
          ? null
          : YearLedger.fromJson(
              (payload['ledger'] as Map).cast<String, dynamic>());
      final schedule = RosterEngine(config,
              seed: (payload['seed'] as num?)?.toInt() ?? 0,
              attempts: (payload['attempts'] as num?)?.toInt() ?? 600,
              previousMonth: previous,
              existing: existing,
              frozenUntil: frozen,
              ledger: ledger)
          .generate((payload['year'] as num).toInt(),
              (payload['month'] as num).toInt(),
              onAttempt: (done, total) => send.send({
                    'progress': [done, total]
                  }),
              onStatus: (status) => send.send({
                    'progress': [status.attempts, status.attemptBudget],
                    'status': {
                      'stage': status.stage,
                      'stageIndex': status.stageIndex,
                      'stages': status.stages,
                      'attempts': status.attempts,
                      'attemptBudget': status.attemptBudget,
                      'covered': status.covered,
                      'required': status.required,
                      'elapsedMs': status.elapsedMs,
                      'ceilingMs': status.ceilingMs,
                    },
                  }));
      send.send({'ok': schedule.toJson()});
    } catch (e) {
      send.send({'error': '$e'});
    }
  }
}
