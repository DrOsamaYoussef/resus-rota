import '../model/model.dart';
import 'generator.dart';
import 'ledger.dart';

/// Builds a month on the web, where there are no isolates: `Isolate.spawn`
/// throws `Unsupported operation: _Namespace` in a browser, so the work runs on
/// the page's own thread. The month is the same month; what changes is that the
/// screen cannot repaint while the engine chews, so the caller keeps its
/// progress dialog up and its time limit on.
class BackgroundGeneration {
  /// Which implementation this is. The tests read it to prove the web build
  /// took this file and not the isolate one.
  static const String implementation = 'web-main-thread';

  bool _stopped = false;

  /// Runs one month. Returns null when the head stopped it.
  Future<MonthSchedule?> run(DepartmentConfig config, int year, int month,
      {int seed = 0,
      MonthSchedule? previousMonth,
      MonthSchedule? existing,
      DateTime? frozenUntil,
      YearLedger? ledger,
      int attempts = 600}) async {
    _stopped = false;
    // One frame for the progress dialog to reach the screen before the engine
    // takes the thread.
    await Future<void>.delayed(const Duration(milliseconds: 16));
    if (_stopped) return null;
    final schedule = RosterEngine(config,
            seed: seed,
            attempts: attempts,
            previousMonth: previousMonth,
            existing: existing,
            frozenUntil: frozenUntil,
            ledger: ledger)
        .generate(year, month);
    if (_stopped) return null;
    return schedule;
  }

  /// Stops the work. On the web the engine cannot be interrupted mid-run, so
  /// this marks the result unwanted: nothing is saved when it returns.
  void stop() {
    _stopped = true;
  }
}
