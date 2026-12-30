/// The month generator.
///
/// It takes a department configuration and produces a month with no questions
/// asked: everything it can settle by rule it settles, and what it could not
/// settle it names in one line. It never returns a month that breaks a hard
/// rule silently - a breach is recorded in the report.
library;

import 'dart:math' as math;

import '../model/model.dart';
import 'corpus_dump.dart';
import 'fairness_stages.dart';
import 'month_map.dart';
import 'feasibility.dart';
import 'ledger.dart';
import 'repair.dart';

/// Small deterministic generator so the same seed gives the same month.
class _Lcg {
  int _state;
  _Lcg(int seed) : _state = seed & 0x7fffffff;

  /// The same sequence the naive multiply gives, computed so every
  /// intermediate stays under 2^53.
  ///
  /// The naive line was `_state * 1103515245 + 12345`: a state up to 2^31 times
  /// a constant near 2^30 is about 2^61. On the Dart VM an int is 64-bit and
  /// that is exact. On the web an int is a double and it is not, so dart2js
  /// silently rounded and the same seed built a different month in the browser
  /// than in the APK - the deployed site and the app disagreeing about the
  /// department's rota.
  ///
  /// The product is split into a high and a low half, each multiplied
  /// separately: the high half is at most 2^45, the low half at most 2^46, both
  /// exact in a double. Only the low 31 bits of the high half can survive the
  /// final mask, so the high half is masked before it is shifted back up. The
  /// result is the same number the 64-bit line produced, on both platforms.
  static const int _a = 1103515245;

  double next() {
    final hi = (_state >> 16) * _a;
    final lo = (_state & 0xFFFF) * _a;
    _state = (((hi & 0x7FFF) * 65536) + lo + 12345) & 0x7fffffff;
    return _state / 0x7fffffff;
  }
}

/// The hard-rule breaches in a finished month, checked again before a month is
/// approved. A table that breaks rest, a run limit, leave or an allowed code is
/// never published.
List<String> hardBreachesOf(DepartmentConfig config, MonthSchedule schedule) {
  final dates = schedule.orderedDates.map(parseDateKey).toList();
  return RosterEngine(config)
      .validate(schedule.days, dates)
      .where((b) => !b.contains('shifts against a number'))
      .toList();
}

/// The version of the thing that produced a month. It travels with the month,
/// because a rota reproduced on another version is a different arrangement and
/// the stored table is what the department works from.
const String solverVersion = 'local-greedy-1';

/// Whether the search narrates itself. Off by default: the tabu walk used to
/// print one line per walk from production code, and a single widget test
/// collected 2,651 of them - noise on every generate the doctor runs, and a
/// stdout write on the page's own thread. Turn it on for a diagnosis with
/// `--dart-define=RESUS_TRACE_SEARCH=true`; the step count the walk reports
/// then comes from the trace, not from the screen.
const bool traceSearch =
    bool.fromEnvironment('RESUS_TRACE_SEARCH', defaultValue: false);

/// The term the gathering pass accepts a move on that is not about the month's
/// switches. It is here, public and pure, so a test can state it exactly instead
/// of inferring it from a generated month: a guard that can only be observed
/// through a search is a guard nobody can prove.
class GatherGuard {
  /// How far one doctor's night count sits from the department's mean, in
  /// integer arithmetic on `nights * doctors` against the total, so the mean is
  /// never rounded and there is nothing to argue about at a half.
  static int nightDistance({
    required int nights,
    required int doctors,
    required int totalNights,
  }) {
    if (doctors <= 0) return 0;
    return (nights * doctors - totalNights).abs();
  }

  /// Whether a move that shifts night counts by [delta] takes any doctor
  /// further from the mean. The one decision the nights bound makes, in one
  /// place, so a check can hand it a case that must be refused and read the
  /// answer instead of waiting for a month to happen to produce one.
  static bool nightStepWorse({
    required Map<String, int> delta,
    required Map<String, int> nights,
    required int doctors,
    required int totalNights,
  }) {
    if (doctors <= 0) return false;
    for (final entry in delta.entries) {
      if (entry.value == 0) continue;
      final now = nightDistance(
        nights: nights[entry.key] ?? 0,
        doctors: doctors,
        totalNights: totalNights,
      );
      final after = nightDistance(
        nights: (nights[entry.key] ?? 0) + entry.value,
        doctors: doctors,
        totalNights: totalNights,
      );
      if (after > now) return true;
    }
    return false;
  }
}

/// What the search is doing, as the four numbers the head watches.
///
/// Every field is something that changes while the build runs; a number that
/// does not move is not on the bar. The stage is one of the seven in
/// [FairnessStage], named by the first one the best month so far has not yet
/// cleared - the thing the search is still being held back by, which is the
/// only stage worth showing while the attempts are running.
class GenerationStatus {
  /// The stage's own name, from the seven. The screen turns it into words.
  final String stage;
  final int stageIndex;
  final int stages;

  final int attempts;
  final int attemptBudget;

  /// Posts of the cover the best month so far holds, of the posts asked for.
  final int covered;
  final int required;

  final int elapsedMs;
  final int ceilingMs;

  const GenerationStatus({
    required this.stage,
    required this.stageIndex,
    required this.stages,
    required this.attempts,
    required this.attemptBudget,
    required this.covered,
    required this.required,
    required this.elapsedMs,
    required this.ceilingMs,
  });
}

class RosterEngine {
  final DepartmentConfig config;

  /// Same seed, same month. The app passes a seed derived from the month so a
  /// regeneration gives a different month only when asked to.
  final int seed;

  /// How many independent passes to try before keeping the best one.
  final int attempts;

  /// The month before, when it exists: rule 16 reads its last days so the rest
  /// and run limits are checked across the edge instead of restarting at the
  /// first of the month. The depth read is the department's setting (S22).
  final MonthSchedule? previousMonth;

  /// The month as it already stands, and the day from which it may change.
  /// Rule 27: the lock freezes the days that have passed. A leave added in the
  /// middle of the month must not move a day that has already been worked.
  final MonthSchedule? existing;
  final DateTime? frozenUntil;

  /// The department's year so far, when it has one. Fairness is measured on the
  /// ledger plus this month (M3), and on this month alone when there is no
  /// ledger yet - a department in its first month still has to get a fair one
  /// (rule 36). Which of the two a month was built on is recorded in its own
  /// report, so a ledgerless month is never read as a regression.
  final YearLedger? ledger;

  /// Rules 67 and 68: the absences recorded for this month, and the day a
  /// doctor's contract starts. Both are inputs to the build and both are copied
  /// into the month's own terms, so the month is judged against what it was
  /// built with rather than against today's department (rule 8, plan item 21).
  final List<MonthAbsence> absences;

  /// Rule 44 diagnosis: record the components of every candidate score on the
  /// opening days and wherever a family switch is being decided. Recording
  /// only - `_score` returns the same value with this on or off - so a tree
  /// carrying it produces the same month, byte for byte, as one that does not.
  final bool traceScores;

  /// Rule 44 diagnosis: one line per block-exchange candidate, naming the
  /// doctor, his island, the partner and the clause that refused the move or
  /// the word accepted. The aggregate tally says how many candidates each
  /// clause refused; it cannot say why one doctor was never touched, and that
  /// is the question a doctor left at two switches asks. Recording only, off by
  /// default like [traceScores], and nothing reads it but a probe.
  final bool traceGather;

  RosterEngine(this.config,
      {this.seed = 1,
      this.attempts = 600,
      this.previousMonth,
      this.existing,
      this.frozenUntil,
      this.ledger,
      this.absences = const [],
      this.traceScores = false,
      this.traceGather = false});

  /// The day a doctor's contract starts, as this month knows it: the month's own
  /// copy when it has one, the department's row otherwise.
  String? startDateFor(String doctorId) {
    final fromMonth = existing?.terms.startDates[doctorId];
    if (fromMonth != null && fromMonth.isNotEmpty) return fromMonth;
    return config.doctorById(doctorId)?.startDate;
  }

  /// Rule 67: true when the doctor is away on [key] (yyyy-MM-dd).
  bool awayOn(String doctorId, String key) {
    for (final absence in _absencesOf()) {
      if (absence.doctorId == doctorId && absence.covers(key)) return true;
    }
    return false;
  }

  /// The absences this build is against: the month's own record when it has one,
  /// the ones handed in otherwise.
  List<MonthAbsence> _absencesOf() {
    final fromMonth = existing?.terms.absences ?? const <MonthAbsence>[];
    if (fromMonth.isNotEmpty && absences.isEmpty) {
      return withoutDuplicateAbsences(fromMonth);
    }
    return withoutDuplicateAbsences(absences);
  }

  /// Runs one month to the end, on this thread.
  ///
  /// `onAttempt` is told the search's place after every attempt. It is how a
  /// caller that can wait - the isolate, a test - shows a real count instead of
  /// a spinner that says nothing.
  MonthSchedule generate(int year, int month,
      {void Function(int done, int total)? onAttempt,
      void Function(GenerationStatus status)? onStatus}) {
    final search = _beginSearch(year, month);
    while (search.step()) {
      onAttempt?.call(search.done(), search.total);
      onStatus?.call(search.status());
    }
    return search.result();
  }

  /// Runs one month, pausing between attempts so the page can paint.
  ///
  /// The web has no isolates: `Isolate.spawn` throws there, so the build runs on
  /// the page's own thread and a synchronous `generate` freezes the screen for
  /// the whole of it - measured at 12.6 s on a nine-doctor department. One
  /// attempt is about 20 ms, so the search is stepped one attempt at a time and
  /// the thread is handed back between them: the screen repaints, the counter
  /// moves, and a cancel is seen at the next attempt boundary. An attempt is a
  /// whole month built from the same inputs, so stopping between attempts never
  /// leaves half a month: nothing is returned, and nothing is saved.
  ///
  /// Returns null when `cancelled` said stop.
  Future<MonthSchedule?> generateChunked(
    int year,
    int month, {
    void Function(int done, int total)? onProgress,
    void Function(GenerationStatus status)? onStatus,
    bool Function()? cancelled,
    Duration pause = Duration.zero,
  }) async {
    final search = _beginSearch(year, month);
    onProgress?.call(0, search.total);
    onStatus?.call(search.status());
    // One frame before the first attempt, so the progress the caller just set
    // reaches the screen before the engine takes the thread.
    await Future<void>.delayed(pause);
    while (search.step()) {
      onProgress?.call(search.done(), search.total);
      onStatus?.call(search.status());
      if (cancelled?.call() ?? false) return null;
      await Future<void>.delayed(pause);
    }
    if (cancelled?.call() ?? false) return null;
    return search.result();
  }

  /// One month's search, opened but not run.
  ///
  /// The rules do not know who is waiting, so the search is one object with two
  /// ways to drive it: [generate] steps it to the end on this thread, and
  /// [generateChunked] steps it between frames. Both go through the same
  /// [step], so a month built in chunks is the month built in one go.
  _Search _beginSearch(int year, int month) {
    // Rule 72: a doctor whose contract has ended is not shown in a month that
    // starts after it, and in the month he left he is drawn for the days he
    // worked while the rest of it is an absence under rule 67. The month's own
    // record wins: a month already built keeps the doctor it was built with,
    // because deleting him would take him out of the month he worked.
    final firstDay = dateKey(DateTime(year, month, 1));
    final lastDay = dateKey(DateTime(year, month + 1, 0));
    final present = <Doctor>[];
    final leftAbsences = <MonthAbsence>[];
    for (final doctor in this.config.doctors) {
      final left = doctor.leftDate;
      if (left == null || left.isEmpty) {
        present.add(doctor);
        continue;
      }
      if (left.compareTo(firstDay) < 0) continue;
      present.add(doctor);
      if (left.compareTo(lastDay) < 0) {
        final after = DateTime.parse(left).add(const Duration(days: 1));
        leftAbsences.add(MonthAbsence(
          doctorId: doctor.id,
          from: dateKey(after),
          reason: 'contract ended ${doctor.leftDate}',
        ));
      }
    }
    // The rest of this method reads `config`, so the local shadows the field:
    // every number, every cover and every doctor from here on is the month's.
    //
    // Item 9: the number each doctor must reach in THIS month. A doctor whose
    // contract covers only part of it works the part, so his number is his own
    // number over the days he is here - his words, 22 December 2026 00:55:41.
    // A doctor with no contract dates, or dates that span the month, gets his
    // own number to the shift because the ratio is exactly one, so every month
    // built before this rule keeps the month it had; the identity is asserted in
    // test/item9_month_target_test.dart rather than argued here.
    // One number, one place: a number written on the month is taken literally
    // and the settings' number is the default that rule 31 prorates. The build
    // used to prorate whatever it was handed, so a written number was rounded a
    // second time and the month was judged against a number nobody set.
    final monthTerms = existing?.terms;
    final targetsMove = present.any((doctor) =>
        numberForMonth(doctor, monthTerms, year, month,
            prorate: this.config.prorateTarget) !=
        doctor.targetShifts);
    final config = present.length == this.config.doctors.length && !targetsMove
        ? this.config
        : this.config.copyWith(doctors: [
            for (final doctor in present)
              doctor.copyWith(
                targetShifts: numberForMonth(doctor, monthTerms, year, month,
                    prorate: this.config.prorateTarget),
              ),
          ]);
    final dates = <DateTime>[];
    for (var d = DateTime(year, month, 1);
        d.month == month;
        d = DateTime(year, month, d.day + 1)) {
      dates.add(d);
    }

    // Rules 67 and 68: the month's own copies of the start dates and the
    // absences, taken before anything is placed and written into the month's
    // terms at the end (plan item 20). They are read before the plan because
    // rule 67 item 4 makes an absence change the month's size.
    final startDates = <String, String>{};
    for (final doctor in config.doctors) {
      final start = startDateFor(doctor.id);
      if (start != null && start.isNotEmpty) startDates[doctor.id] = start;
    }
    final monthAbsences = [..._absencesOf(), ...leftAbsences];

    // Rules 30-32: the plan, worked out before anything is distributed. The
    // requirement is the cover the department asked for; the month may carry
    // more posts than that once the surplus numbers are placed, and the report
    // counts what the month actually holds.
    final capacity = config.doctors.fold<int>(0, (sum, d) => sum + d.targetShifts);
    final requirement =
        dates.fold<int>(0, (sum, d) => sum + config.postsFor(d).length);
    final rawSurplus = capacity > requirement ? capacity - requirement : 0;
    // Rule 67 item 4: his shifts are core, so the surplus is what falls. A
    // doctor away for part of the month cannot work his own number, and the
    // posts the numbers paid for ABOVE the cover are the first to go, because
    // the others' capacity has to reach the core before anything is carried as
    // an extra. What is left after that is distributed by the rules (item 5),
    // and overtime is only the answer when the core itself cannot be reached
    // (item 6) - which the local engine reports as a shortfall rather than
    // distributing, since overtime is the server's pass.
    final absentDebt = _absentDebt(dates, monthAbsences);
    final surplus = rawSurplus > absentDebt ? rawSurplus - absentDebt : 0;

    // Rule 35 and rule 67 item 6: when the numbers cannot cover the cover, the
    // overtime card adds capacity - the requirement stays and the ceiling rises
    // to meet it. This engine used to hand overtime to the server ("overtime is
    // the server's pass" below) and leave the posts open, so a month built on
    // the web carried a shortfall the card was meant to close. Measured 27
    // December 2026 on this engine: two doctors at five shifts against 28 posts
    // filled 10 of 28 with a five-day card and 10 of 28 without it, a difference
    // of zero, and no overtime note at all.
    //
    // The allowance is the doctor's own card number; a department that sets the
    // card as days instead gives every doctor the card's days in this month, and
    // the extra may then land only on those days.
    final cardDays = <String>{};
    for (final day in config.rules.overtimeDays) {
      final parsed = DateTime.tryParse(day);
      if (parsed != null && parsed.year == year && parsed.month == month) {
        cardDays.add(dateKey(parsed));
      }
    }
    final overtimeExtra = <String, int>{};
    if (capacity < requirement) {
      final room = requirement - capacity;
      var given = 0;
      for (final doctor in config.doctors) {
        if (given >= room) break;
        var allowance = doctor.overtimeShifts;
        if (allowance <= 0 && cardDays.isNotEmpty) allowance = cardDays.length;
        if (allowance <= 0) continue;
        final take = allowance < room - given ? allowance : room - given;
        overtimeExtra[doctor.id] = take;
        given += take;
      }
    }

    // Rule 51: the retries walk more than one arrangement of the month - the
    // days forwards, backwards and thinnest first, and with longer or shorter
    // blocks kept - before a post is left open. The first three attempts are
    // those three walks, so "more than one arrangement" holds whatever the
    // budget is; after that four in five stay on the forward walk, which fills
    // best, and the fifth walks another order.
    //
    // What the attempts are judged by is not a score. Plan item 4: the four
    // stages in fairness_stages.dart, applied in order, each one's optimum
    // fixing a constraint on the next. While the search runs a bounded pool of
    // the months that can still win is kept, in stage order; the choice itself
    // is made stage by stage once every attempt has run.
    final pool = <_Pooled>[];
    final arrangements = <String>{};
    // The retries are what costs time, and their value falls as the roster
    // grows: eight doctors get the full set, thirty get a smaller one, so the
    // screen answers in about a second either way.
    final roster = config.doctors.isEmpty ? 1 : config.doctors.length;
    // Work is slots x retries: the budget keeps a month on screen in about a
    // second whatever the roster size, because a fallback engine that makes the
    // screen look dead is worse than one that tries fewer orders.
    final work = roster * dates.length;
    final scaled = 240000 ~/ (work < 120 ? 120 : work);
    // Setting S40 `search_budget`: two minutes or 200 attempts, whichever comes
    // first, and changeable (rule 74 item 3). The ceiling is the department's;
    // the work estimate below only lowers it so the screen answers in time.
    final ceiling = config.rules.searchBudgetAttempts;
    final started = DateTime.now();
    final deadline =
        started.add(Duration(minutes: config.rules.searchBudgetMinutes));
    // The two live numbers besides the attempts: what the best month so far
    // holds of the cover, and the first of the seven stages it has not cleared.
    var coveredNow = 0;
    var stageNow = (FairnessStage.values.first.name, 0);
    final budget =
        (attempts <= 8 ? attempts : scaled.clamp(8, attempts)).clamp(1, ceiling);
    var a = 0;
    // One attempt. False when the budget or the clock says the search is over.
    bool step() {
      if (a >= budget) return false;
      if (a > 0 && DateTime.now().isAfter(deadline)) return false;
      final int order;
      final int blockBias;
      if (a < 3) {
        order = a;
        blockBias = 0;
      } else if (a % 5 == 4) {
        order = 1 + (a ~/ 5) % 2;
        blockBias = 1 + (a ~/ 10) % 2;
      } else {
        order = 0;
        blockBias = 0;
      }
      arrangements.add('$order/$blockBias');
      final attempt = _Attempt(config, dates, _Lcg(seed * 7919 + a * 104729),
          previousMonth: previousMonth,
          surplus: surplus,
          existing: existing,
          frozenUntil: frozenUntil,
          order: order,
          blockBias: blockBias,
          absences: monthAbsences,
          traceScores: traceScores,
          traceGather: traceGather,
          searchDeadline: deadline,
          startDates: startDates,
          overtimeExtra: overtimeExtra,
          overtimeDays: cardDays,
          // The month-level hard-rule check, handed down because `validate` is
          // a method of this class and the pass that needs it lives on the
          // month being built. See [_Attempt.monthBreaches].
          monthBreaches: (month) => validate(month.days, month.dates));
      attempt.run();
      // The four stages, measured on the month the attempt produced. The hard
      // rules other than the doctors' numbers are not checked here - the
      // attempt keeps to them as it places, and the full rule check runs once on
      // the months in the pool. Checking every candidate made a thirty-doctor
      // department take minutes.
      final values = attempt.stageValues(ledger);
      // The cover this month holds, and the stage it is still held back by. A
      // stage whose value is zero is cleared; the first that is not is the one
      // the search is still working on, and the only one worth naming.
      coveredNow = requirement - values.coverUnfilled;
      for (var i = 0; i < FairnessStage.values.length; i++) {
        if (values.valueOf(FairnessStage.values[i]) > 0) {
          stageNow = (FairnessStage.values[i].name, i);
          break;
        }
      }
      final entry = _Pooled(attempt, values);
      if (pool.length < 6) {
        pool.add(entry);
        pool.sort((a, b) => MonthStageValues.compare(a.values, b.values));
      } else if (MonthStageValues.compare(values, pool.last.values) < 0) {
        pool[pool.length - 1] = entry;
        pool.sort((a, b) => MonthStageValues.compare(a.values, b.values));
      }
      // No early exit. The only month that could not be beaten is one at the
      // floor of every stage, and `otherBreaches` is not known inside this loop
      // at all - it is filled in over the pool afterwards - so any break here
      // would be testing a proxy for the stage values and could stop on a month
      // that a later attempt would have bettered. The break that used to sit
      // here tested `fairnessSpread()`, the spread of the doctors' totals,
      // while stage 1 is the largest deviation on the ledger: a month can be
      // level on totals and four nights out on nights. With the pool keeping
      // the six best by stage values, running the whole budget can only add
      // candidates and never displace a better one, so the search runs it.
      a++;
      return true;
    }

    // Everything the attempts were for: the stage-by-stage choice between them,
    // the report, and the month with its own terms written into it.
    MonthSchedule result() {

    // Stage 0's last term: the hard rules other than the numbers, checked on the
    // pool rather than on every candidate. A month that breaks one is never
    // preferred to a month that does not, whatever it reaches below.
    final candidates = <_Pooled>[
      for (final entry in pool)
        _Pooled(
            entry.attempt,
            entry.values.withOtherBreaches(validate(entry.attempt.days, dates)
                .where((b) => !b.contains('shifts against a number'))
                .length)),
    ];
    final selection = selectByStages<_Pooled>(candidates, (c) => c.values);
    final chosen = selection.chosen.attempt;
    final report = _report(chosen, dates,
        capacity: capacity,
        baseRequirement: requirement,
        arrangements: arrangements.length,
        selection: selection,
        carriedSurplus: surplus,
        searchAttempts: a,
        searchMs: DateTime.now().difference(started).inMilliseconds,
        monthConfig: config);
    final built = MonthSchedule(
      year: year,
      month: month,
      days: chosen.days,
      // Rule 33 stage 0: the month carries the drawing it was built from.
      map: chosen.map,
      report: report,
      seed: seed,
      solverVersion: solverVersion,
      // The greedy is the offline fallback, never the record: a month it
      // produces is marked provisional until the real engine makes one.
      provisional: true,
      // Rules 18, 8 and 66: the month keeps the numbers it was given, the
      // settings it was built against, and which version those were. From here
      // on the month is judged against this, not against today's settings.
      terms: MonthTerms(
        numbers: {
          for (final d in config.doctors) d.id: d.targetShifts
        },
        // Rule 73 item 4: the number a leave is prorated from. The month's
        // numbers here are the department's flat targets, so the base is the
        // same number - recorded so a later proration has something to prorate
        // that a proration never touched.
        baseNumbers: {
          for (final d in config.doctors) d.id: d.targetShifts
        },
        // `config` here is the month's own copy, so the snapshot carries the
        // month's numbers. A month built before item 9 therefore records flat
        // targets and a month built after it records pro-rated ones, which is
        // correct - each keeps the numbers it was built with - and is meant to
        // be read side by side without either being called the odd one.
        settings: config.toJson(),
        settingsVersion: config.settingsVersion,
        takenAt: DateTime.now().toIso8601String(),
        startDates: startDates,
        absences: _absenceRecords(chosen, dates, monthAbsences),
        joins: _joinRecords(chosen, dates, startDates, monthAbsences),
      ),
    );
    // The corpus gate reads the month the engine just built, in the engine's own
    // words. A run with no ROTA_DUMP_DIR set writes nothing.
      CorpusDump.writeIfAsked(config, built);
      return built;
    }

    return _Search(step, result, budget, () => a, () => GenerationStatus(
          stage: stageNow.$1,
          stageIndex: stageNow.$2,
          stages: FairnessStage.values.length,
          attempts: a,
          attemptBudget: budget,
          covered: coveredNow,
          required: requirement,
          elapsedMs: DateTime.now().difference(started).inMilliseconds,
          ceilingMs: deadline.difference(started).inMilliseconds,
        ));
  }

  GenerationReport _report(_Attempt a, List<DateTime> dates,
      {int capacity = 0,
      int baseRequirement = 0,
      int arrangements = 1,
      StagedSelection<_Pooled>? selection,
      int? carriedSurplus,
      int searchAttempts = 0,
      int searchMs = 0,
      // The month's own config when its numbers are not the department's - a
      // doctor whose contract covers part of the month carries the number for
      // the part. Passed in rather than read off the field, because `_report`
      // runs after `generate` has shadowed `config` with the month's copy and
      // the field still holds the department's flat numbers.
      DepartmentConfig? monthConfig}) {
    final numbersConfig = monthConfig ?? config;
    final perDoctor = <String, int>{};
    for (final d in config.doctors) {
      perDoctor[d.id] = 0;
    }
    // Rule 32: `required` is the department's cover and nothing else. The posts
    // the doctors' numbers paid for above it are a separate number, counted
    // separately - one figure may never add the two together.
    var required = 0;
    var surplusHeld = 0;
    for (final date in dates) {
      final key = dateKey(date);
      final cover = a._coverSlots[key] ?? const <Slot>{};
      for (final slot in a.days[key]!) {
        if (cover.contains(slot)) {
          required++;
        } else if (slot.doctorId != null) {
          surplusHeld++;
        }
        if (slot.doctorId != null) {
          perDoctor[slot.doctorId!] = (perDoctor[slot.doctorId!] ?? 0) + 1;
        }
      }
    }
    // The doctors' numbers, by the same key the counts use: a doctor who was
    // placed nowhere still has a number, and the report must carry him so no
    // line can call the month complete while he sits at nothing.
    final targets = {
      for (final d in numbersConfig.doctors) d.id: d.targetShifts
    };
    final analysis = analyse(a, dates);
    final breaches = validate(a.days, dates);
    final filled = perDoctor.values.fold(0, (x, y) => x + y);
    // One definition of the requirement: the posts the month holds, extras
    // included, so the headline and the arithmetic line under it cannot state
    // two different post counts for the same month.
    // Surplus and shortfall are the doctors' numbers against the rule's cover,
    // not against the slots the placer happened to fill. The surplus is the one
    // the month actually carried: rule 67 item 4 takes an absence out of it
    // before anything is distributed, and a report that recomputed the raw
    // figure would state a number the month was never built with - the record
    // and the placement disagreeing about the same month.
    final rawSurplus = capacity > baseRequirement ? capacity - baseRequirement : 0;
    final surplus = carriedSurplus ?? rawSurplus;
    // Rule 32: the shortfall a head acts on is the cover posts nobody holds, not
    // the arithmetic gap between the doctors' numbers and the cover. A month can
    // carry capacity above the cover and still leave cover posts empty - the
    // numbers went onto surplus posts - and a report that said "no shortfall"
    // beside a sheet with empty cover posts was stating two different things.
    // It is computed below, once the month's own posts have been walked.
    final extras = required > baseRequirement ? required - baseRequirement : 0;

    final notes = <ReportNote>[];
    // Rule 67 item 4 and item 22: what the absence took out of the surplus is
    // recorded, so the raw figure is not lost and the month says both what the
    // numbers carried and what it kept.
    if (rawSurplus != surplus) {
      notes.add(ReportNote('absencePaidFromSurplus', {
        'value': rawSurplus - surplus,
        'surplus': surplus,
      }));
    }
    // Plan item 7: a post nobody holds is reported with the smallest single
    // change that would have let it be held - a doctor's number, an allowed
    // code, or the day's cover - and never by putting a doctor above his own
    // number and calling the month fine.
    final changes = <SmallestChange>[];
    var openPosts = 0;
    var openCoverPosts = 0;
    for (final date in dates) {
      final key = dateKey(date);
      final cover = a._coverSlots[key] ?? const <Slot>{};
      for (final slot in a.days[key]!) {
        if (slot.doctorId != null) continue;
        openPosts++;
        if (cover.contains(slot)) openCoverPosts++;
        // Rule 51: a post is never left open without the reason it is open.
        notes.add(ReportNote('unfilledPost', {
          'day': date.day,
          'code': slot.code,
          'reason':
              openPostReason(config, a.days, perDoctor, key, slot.code),
        }));
        final change = Feasibility(config).smallestChangeFor(
          date,
          slot.code,
          remaining: {
            for (final doctor in config.doctors)
              doctor.id: (targets[doctor.id] ?? doctor.targetShifts) -
                  (perDoctor[doctor.id] ?? 0),
          },
          busy: a.worked[key]!.keys.toSet(),
        );
        if (change != null) changes.add(change);
      }
    }
    // Rule 51: how many arrangements of the month were tried before it was
    // declared short. A month is never reported short by a search that never
    // tried a second arrangement.
    if (openPosts > 0) {
      notes.add(ReportNote('arrangementsTried', {
        'value': arrangements,
        'open': openPosts,
      }));
    }
    for (final e in a.notes) {
      notes.add(e);
    }
    // Rule 37 and 39: the ceilings are reported, never enforced, and a month is
    // never made short for them. These lines are what "reported" means.
    if (a.surplusPlacedPosts > 0) {
      notes.add(ReportNote('surplusPlaced', {'value': a.surplusPlacedPosts}));
    }
    // Rule 10: a technical boundary is not a rule - and it is not silence
    // either. The shifts the numbers paid for that the month cannot hold are a
    // number on the screen, so a head reading the month sees the boundary
    // instead of finding the numbers quietly smaller than he set them.
    final shortOfNumbers =
        surplus > a.surplusPlacedPosts ? surplus - a.surplusPlacedPosts : 0;
    if (shortOfNumbers > 0) {
      notes.add(ReportNote('shortOfNumbers', {'value': shortOfNumbers}));
    }
    // Rule 32: the cover posts the month could not hold, by day and code, with
    // the doctors who could have taken each one - read off the audit so the
    // report and the table cannot disagree about the same month.
    for (final open in a.auditOpen) {
      notes.add(ReportNote('openCoverPost', {
        'day': open.date,
        'code': open.code,
        'couldTake': open.couldTake,
        'blocked': [
          for (final entry in open.blocked.entries)
            '${entry.key}:${entry.value}'
        ],
      }));
    }
    // Rule 33 item 1 and setting S37: a shift code that is not marked
    // distributable takes no surplus. When no code in the department is marked,
    // the surplus cannot be placed at all - and the month used to say only that
    // capacity went unspent, never why. A head reading "eight doctors under
    // their number" needs the one fact that explains it.
    if (surplus > 0 &&
        !config.shiftCodes.any((c) => c.distributable)) {
      final under = [
        for (final d in numbersConfig.doctors)
          if ((perDoctor[d.id] ?? 0) < d.targetShifts) d
      ].length;
      notes.add(ReportNote('surplusNoDistributableCode', {
        'surplus': surplus,
        'doctors': under,
      }));
    }
    for (final unspent in a.auditUnspent) {
      notes.add(ReportNote('unspentCapacity', {
        'doctor': unspent.doctorId,
        'left': unspent.left,
        'couldTake': unspent.couldTake,
      }));
    }
    // Rule 32: the shortfall a head acts on is the cover posts nobody holds,
    // walked off the month's own table - not the arithmetic gap between the
    // doctors' numbers and the cover, which read `shortfall 0` beside a sheet
    // with empty cover posts.
    final shortfall = openCoverPosts;
    if (shortfall > 0) {
      notes.add(ReportNote('shortfall', {'value': shortfall}));
    }
    // His ruling of 28 December 2026: the process is not broken by a day that
    // cannot be covered - the engine carries on and places the surplus the
    // numbers paid for - and what is forbidden is the CLAIM. A month that holds
    // surplus posts while cover posts stand empty says all three numbers in one
    // line: the days short of cover, the surplus it did place, and the surplus
    // it could not place. No reader can then take "surplus placed" for "the
    // month is complete".
    // Rule 33 stage 0: the map's own numbers - for each day and code the
    // surplus pass looked at, how many doctors could take it when it looked.
    // Carried as a note because it is a fact about the drawing, not a figure
    // the head acts on.
    if (a.surplusEligibleAtDraw.isNotEmpty) {
      notes.add(ReportNote(
          'surplusEligibility', {'cells': a.surplusEligibleAtDraw}));
    }
    if (shortfall > 0) {
      notes.add(ReportNote('coverShortBesideSurplus', {
        'openCoverPosts': shortfall,
        'surplusPlaced': a.surplusPlacedPosts,
        'surplusUnplaced': surplus > a.surplusPlacedPosts
            ? surplus - a.surplusPlacedPosts
            : 0,
      }));
    }
    // Rule 33 item 5: the spread of the posts above the cover across the days,
    // against the department's own tolerance (setting S41). A month that cannot
    // meet it says so, with the reason - the document asks for the difference in
    // the check, not for the cover to be spent buying it back.
    if (dates.isNotEmpty) {
      var fewest = 1 << 30;
      var most = 0;
      for (final date in dates) {
        final key = dateKey(date);
        final cover = a._coverSlots[key] ?? const <Slot>{};
        final n = a.days[key]!.where((slot) => !cover.contains(slot)).length;
        if (n < fewest) fewest = n;
        if (n > most) most = n;
      }
      final spread = most - (fewest == 1 << 30 ? 0 : fewest);
      if (spread > config.rules.fairnessTolerance) {
        notes.add(ReportNote('surplusDaySpread', {
          'value': spread,
          'tolerance': config.rules.fairnessTolerance,
          'reason': 'the cover and the numbers come before fairness (rule 45), '
              'so the extra could not be spread within the tolerance',
        }));
      }
    }
    analysis.forEach((doctor, a) {
      for (final hit in a.overCeilings) {
        notes.add(ReportNote('overCeiling', {
          'doctor': doctor,
          'measure': hit.measure,
          'value': hit.value,
          'cap': hit.cap,
        }));
      }
    });
    // Rule 67 item 6: overtime is the last resort and comes only when total
    // capacity cannot cover the minimum. This engine never places a doctor
    // above his number - `_candidates` skips him once his need is spent - so
    // the rule holds here because nothing can break it, and that is not the
    // same as the month keeping it. The month therefore records it: what the
    // ENGINE placed, counted apart from the slots that are pinned or frozen,
    // because a head may put a doctor above his number on purpose and his own
    // edit is a warning about the month, never a defect in the engine.
    final enginePlaced = <String, int>{};
    for (final date in dates) {
      for (final slot in a.days[dateKey(date)]!) {
        final id = slot.doctorId;
        if (id == null || slot.pinned) continue;
        enginePlaced[id] = (enginePlaced[id] ?? 0) + 1;
      }
    }
    final overByEngine = <String>[
      for (final entry in enginePlaced.entries)
        if (entry.value > (targets[entry.key] ?? 0)) entry.key,
    ];
    if (overByEngine.isNotEmpty) {
      var excess = 0;
      for (final id in overByEngine) {
        excess += enginePlaced[id]! - (targets[id] ?? 0);
      }
      // With a shortfall the overtime is the rule's last resort being used; with
      // capacity covering the minimum it is a defect and says so under its own
      // code, so "no breaches" can never stand in for "the engine kept to the
      // numbers".
      // The card is the last resort when the numbers could not cover the cover
      // at all - the case the card exists for - whether or not the extra closed
      // every post. Above the numbers with capacity to spare is another thing
      // entirely and says so under its own code.
      notes.add(ReportNote(
          (shortfall > 0 || capacity < baseRequirement)
              ? 'overtimeLastResort'
              : 'overtimeWithoutShortfall',
          {'value': excess, 'doctors': overByEngine}));
    }

    // Rule 33 stage 4, and rule 36: every axis of fairness carries its number,
    // and an axis whose doctors are further apart than S41 allows is a LINE,
    // not only a figure in the record. «محور من غير رقم انحراف = فشل» and
    // «انحراف فوق السماحية من غير سطر = فشل». The four axes are the count, each
    // kind of shift, the weekend and holiday days, and the nights.
    final fairnessCounts = monthCounts(config, dates, a.worked);
    final axes = <String>{
      for (final per in fairnessCounts.values) ...per.keys
    };
    for (final axis in axes.toList()..sort()) {
      String? highDoctor, lowDoctor;
      var high = 0, low = 0;
      var first = true;
      for (final entry in fairnessCounts.entries) {
        final v = entry.value[axis] ?? 0;
        if (first) {
          high = v;
          low = v;
          highDoctor = entry.key;
          lowDoctor = entry.key;
          first = false;
          continue;
        }
        if (v > high) {
          high = v;
          highDoctor = entry.key;
        }
        if (v < low) {
          low = v;
          lowDoctor = entry.key;
        }
      }
      if (first) continue;
      if (high - low <= config.rules.fairnessTolerance) continue;
      notes.add(ReportNote('axisDeviation', {
        'axis': axis,
        'high': highDoctor,
        'highCount': high,
        'low': lowDoctor,
        'lowCount': low,
        'gap': high - low,
        'tolerance': config.rules.fairnessTolerance,
      }));
    }

    // Rule 58: a doctor still off his number is named with the reason. The
    // reasons are the repair's own vocabulary and the repair's own calculation
    // (repair.dart), asked here for a month that was generated rather than
    // repaired: a generated month used to name no reason at all, and the Check
    // screen could only report that absence.
    // The month's own numbers, not the department's flat ones: a doctor whose
    // contract ends inside the month was given a prorated number by the build,
    // and a repairer handed the flat number calls him short by the difference
    // he can never work (map line 31, measured 29 December: he held 7, the
    // number he was given, and the note said 15 and named him short).
    for (final note in shortReasonsFor(numbersConfig, a.days)) {
      notes.add(note);
    }
    return GenerationReport(
      familySwitchTrace: Map<String, int>.from(a.switchTrace),
      // Only what happened, not the seeded buffer. The attempt's map carries
      // all twelve keys so its own readers never have to interpret a zero; the
      // report carries only the non-zero ones, so `gatherTrace.isNotEmpty` is a
      // guard that can actually fail. It could not before: the seeded map was
      // copied whole, so the guard was decorative and every month serialised
      // twelve zeros. Printers get the full line from
      // `GenerationReport.gatherTraceKeys` and decide whether the pass ran from
      // `familySwitchTrace['afterGather']`, which is already there.
      //
      // This guard fix rides in the same cut as the block exchange below, on
      // purpose, and it cannot confound the result: it adds no condition,
      // removes none, reorders none, and the only line of code it changes is
      // how a diagnostic map is copied into the report. If the block exchange
      // moves a number, it moved it.
      gatherTrace: {
        for (final entry in a.gatherTrace.entries)
          if (entry.value != 0) entry.key: entry.value,
      },
      scoreTrace: List<String>.from(a.scoreTrace),
      gatherBlockTrace: List<String>.from(a.gatherBlockTrace),
      required: required,
      filled: filled,
      notes: notes,
      perDoctor: perDoctor,
      targets: targets,
      breaches: breaches,
      analysis: analysis,
      capacity: capacity,
      baseRequirement: baseRequirement,
      // The requirement is the rule's cover and nothing else. What the placer
      // put on top is a separate number, stored separately.
      requirement: baseRequirement,
      // Held, not created. `_addSurplus` counts the posts it adds, and a post
      // added on a day where nobody could hold it stayed empty: the report said
      // "surplus placed 4, surplus unplaced 0" over a sheet with one of those
      // four blank. `surplusHeld` is walked off the month's own table, so the
      // number a head reads is the number of extra shifts someone works.
      surplusPlaced: a.surplusPlacedPosts,
      surplusRowPlaced: a.surplusRowPlacedPosts,
      surplusFallback: a.surplusFallbackPosts,
      surplus: surplus,
      surplusUnplaced: surplus > a.surplusPlacedPosts
          ? surplus - a.surplusPlacedPosts
          : 0,
      shortfall: shortfall,
      searchAttempts: searchAttempts,
      searchMs: searchMs,
      smallestChanges: changes,
      // Plan item 4: which stage decided the month, what the hard set reached,
      // and the largest fairness gap in it, named per doctor. Recorded with the
      // month rather than left in a score nobody can read back, and carrying
      // whether the ledger was part of the measurement.
      fairness: _fairnessReport(a, dates, selection),
    );
  }

  FairnessStageReport _fairnessReport(
      _Attempt a, List<DateTime> dates, StagedSelection<_Pooled>? selection) {
    final deviation = deviationOf(
      config: config,
      month: monthCounts(config, dates, a.worked),
      ledger: ledger,
    );
    final values = selection?.chosen.values ?? a.stageValues(ledger);
    return FairnessStageReport(
      decidedBy: selection == null
          ? FairnessStage.hardSet.name
          : selection.decidedBy.name,
      undecided: selection?.undecided ?? false,
      ledgered: deviation.ledgered,
      basis: deviation.basis.name,
      candidates: selection == null || selection.steps.isEmpty
          ? 1
          : selection.steps.first.kept,
      coverUnfilled: values.coverUnfilled,
      numberGap: values.numberGap,
      otherBreaches: values.otherBreaches,
      largestDeviationScaled: deviation.largestScaled,
      totalDeviationScaled: deviation.totalScaled,
      familySwitches: values.familySwitches,
      preferenceMisses: values.preferenceMisses,
      scale: deviation.scale,
      deviationByDoctorScaled: deviation.byDoctorScaled,
      steps: [
        for (final step in selection?.steps ?? const <StageStep>[])
          FairnessStageStep(step.stage.name, step.best, step.kept),
      ],
    );
  }

  /// Rule 67 item 4: how many shifts the month cannot place because a doctor is
  /// away - his number minus the days he could still work. A day counts as his
  /// only if the department asks for a code he may take, the weekend rule allows
  /// him and he is not on leave, which is the same test a joiner's available
  /// days get and for the same reason: a day with nothing he can work is not a
  /// day he could have worked.
  int _absentDebt(List<DateTime> dates, List<MonthAbsence> absences) {
    var debt = 0;
    for (final absence in absences) {
      final doctor = config.doctorById(absence.doctorId);
      if (doctor == null) continue;
      var workable = 0;
      for (final date in dates) {
        final key = dateKey(date);
        if (absence.covers(key)) continue;
        if (doctor.unavailableDates.contains(key)) continue;
        if (!doctor.worksOn(date.weekday, config.weekendDays)) {
          continue;
        }
        var asked = false;
        for (final code in config.postsFor(date)) {
          if (doctor.allows(code)) {
            asked = true;
            break;
          }
        }
        if (asked) workable++;
      }
      final owed = doctor.targetShifts - workable;
      if (owed > 0) debt += owed;
    }
    return debt;
  }

  /// Rule 67 item 1 and item 22, as the month records it: the hours he worked
  /// before he went, the number he was reduced to, and the shifts his absence
  /// left uncovered with the reason each is open.
  ///
  /// Recorded, never recomputed: these are read back off the month's own terms
  /// afterwards, so a department edited later cannot change an old month's
  /// verdict (rule 8, plan item 21).
  List<MonthAbsence> _absenceRecords(
      _Attempt a, List<DateTime> dates, List<MonthAbsence> absences) {
    final out = <MonthAbsence>[];
    // What each doctor holds this month, once, for the suggestions below.
    final counts = <String, int>{for (final d in config.doctors) d.id: 0};
    for (final onDay in a.worked.values) {
      for (final id in onDay.keys) {
        counts[id] = (counts[id] ?? 0) + 1;
      }
    }
    for (final absence in absences) {
      var minutes = 0;
      var worked = 0;
      for (final date in dates) {
        final key = dateKey(date);
        // The days before the absence, and only those: what he worked before he
        // went is his account and it is not redistributed (item 1).
        if (key.compareTo(absence.from) >= 0) continue;
        final code = a.worked[key]?[absence.doctorId];
        if (code == null) continue;
        worked++;
        final shift = config.shiftByCode(code);
        if (shift != null) minutes += shift.durationMinutes;
      }
      // Rule 67 item 2: what he still owed becomes uncovered shifts. His debt
      // is his number minus what he worked before he went, and it shows as the
      // month's open posts - which are not necessarily on his own days: a month
      // built forwards fills the early days first and leaves the gap at the end.
      // Rule 67 item 4 is the reason the list can be shorter than his debt: his
      // shifts are covered from the others' surplus first, and only what nobody
      // could take stays open.
      final doctor = config.doctorById(absence.doctorId);
      final owed = doctor == null
          ? 0
          : (doctor.targetShifts - worked) < 0
              ? 0
              : doctor.targetShifts - worked;
      final uncovered = <UnfilledPost>[];
      final cover = <CoverSuggestion>[];
      var stillOwed = owed;
      for (final date in dates) {
        if (stillOwed <= 0) break;
        final key = dateKey(date);
        final slots = a.days[key] ?? const <Slot>[];
        final demanded = <String, int>{};
        for (final code in config.postsFor(date)) {
          demanded[code] = (demanded[code] ?? 0) + 1;
        }
        for (final entry in demanded.entries) {
          if (stillOwed <= 0) break;
          var held = 0;
          for (final slot in slots) {
            if (slot.code == entry.key && slot.doctorId != null) held++;
          }
          if (held < entry.value) {
            final open = (entry.value - held) < stillOwed
                ? entry.value - held
                : stillOwed;
            stillOwed -= open;
            uncovered.add(UnfilledPost(
              date: key,
              code: entry.key,
              count: open,
              reason: 'absence',
            ));
            // Item 13: who could take it, from the same hard set the build used.
            // Not a placement and not a promise: every name here passed the same
            // availability, allowed-code, rest and run checks the placer runs.
            final candidates = <CoverSuggestion>[];
            for (final doctor in config.doctors) {
              if (doctor.id == absence.doctorId) continue;
              if (!doctor.allows(entry.key)) continue;
              if (doctor.unavailableDates.contains(key)) continue;
              if (a._away(doctor.id, key)) continue;
              if (a._beforeStart(doctor.id, key)) continue;
              if (!doctor.worksOn(date.weekday, config.weekendDays)) {
                continue;
              }
              if (a.worked[key]!.containsKey(doctor.id)) continue;
              if (!a._restAllows(doctor, date, entry.key)) continue;
              candidates.add(CoverSuggestion(
                date: key,
                code: entry.key,
                doctorId: doctor.id,
                worked: counts[doctor.id] ?? 0,
                number: doctor.targetShifts,
              ));
            }
            // Inside their number first, then whoever carries least, then the
            // department's own order: the same fairness the build is judged by.
            final order = <String, int>{
              for (var i = 0; i < config.doctors.length; i++)
                config.doctors[i].id: i,
            };
            candidates.sort((x, y) {
              if (x.withinNumber != y.withinNumber) {
                return x.withinNumber ? -1 : 1;
              }
              if (x.worked != y.worked) return x.worked.compareTo(y.worked);
              return (order[x.doctorId] ?? 0).compareTo(order[y.doctorId] ?? 0);
            });
            cover.addAll(candidates);
          }
        }
      }
      out.add(absence.copyWith(
        hoursBeforeAbsence: minutes ~/ 60,
        reducedNumber: worked,
        uncovered: uncovered,
        cover: cover,
      ));
    }
    return out;
  }

  /// Rule 68 item 1 and item 23, as the month records it: the days he was
  /// available from his start date, the capacity his number adds, and the shifts
  /// that were re-reviewed because the capacity rose (item 6).
  List<MonthJoin> _joinRecords(_Attempt a, List<DateTime> dates,
      Map<String, String> startDates, List<MonthAbsence> absences) {
    final out = <MonthJoin>[];
    if (dates.isEmpty) return out;
    final first = dateKey(dates.first);
    final last = dateKey(dates.last);
    for (final doctor in config.doctors) {
      final start = startDates[doctor.id];
      if (start == null || start.isEmpty) continue;
      // He was there from the first day, or his contract starts after this
      // month: neither is a joiner inside this month.
      if (start.compareTo(first) <= 0) continue;
      if (start.compareTo(last) > 0) continue;
      var days = 0;
      final reReviewed = <String>[];
      for (final date in dates) {
        final key = dateKey(date);
        if (key.compareTo(start) < 0) continue;
        // Rule 68 item 1: the days AVAILABLE to him, not the calendar days
        // left - his own leave, a weekend the department keeps off, and an
        // absence of his own are not days he could work.
        var away = false;
        for (final absence in absences) {
          if (absence.doctorId == doctor.id && absence.covers(key)) {
            away = true;
            break;
          }
        }
        // A day is available to him when he is there, the department's weekend
        // rule allows him, AND the day asks for at least one post of a code he
        // may work. A Saturday with no cover on it is not a day he can work, and
        // counting it would overstate the days his quota is spread over.
        var asked = false;
        for (final code in config.postsFor(date)) {
          if (doctor.allows(code)) {
            asked = true;
            break;
          }
        }
        final available = !away &&
            !doctor.unavailableDates.contains(key) &&
            doctor.worksOn(date.weekday, config.weekendDays) &&
            asked;
        if (available) days++;
        final code = a.worked[key]?[doctor.id];
        if (code != null) reReviewed.add('$key|$code');
      }
      // Rule 68 item 1, as main ruled on 22 December: his number times the
      // average length of the codes he may work, weighted by the department's
      // own cover requirement for those codes this month. Recorded with its
      // derivation, so the figure can be checked rather than trusted.
      var weight = 0;
      var weightedMinutes = 0;
      var plainMinutes = 0;
      var codesWithHours = 0;
      final allowed = doctor.allowedCodes.isEmpty
          ? config.shiftCodes
          : config.shiftCodes
              .where((c) => doctor.allowedCodes.contains(c.code))
              .toList();
      for (final shift in allowed) {
        if (shift.noHours) continue;
        codesWithHours++;
        plainMinutes += shift.durationMinutes;
        var demand = 0;
        for (final date in dates) {
          for (final code in config.postsFor(date)) {
            if (code == shift.code) demand++;
          }
        }
        weight += demand;
        weightedMinutes += demand * shift.durationMinutes;
      }
      final average = weight > 0
          ? weightedMinutes ~/ weight
          : (codesWithHours > 0 ? plainMinutes ~/ codesWithHours : 0);
      out.add(MonthJoin(
        doctorId: doctor.id,
        startDate: start,
        daysAvailable: days,
        capacityAdded: doctor.targetShifts,
        reReviewed: reReviewed,
        averageShiftMinutes: average,
        quotaHours: (doctor.targetShifts * average) ~/ 60,
        weightedBy: weight > 0
            ? 'cover'
            : (codesWithHours > 0 ? 'codes' : 'none'),
      ));
    }
    return out;
  }

  /// Rule 37 and rule 39: block counts, family switches, days off owed and
  /// taken, and how far each doctor sits from the ceilings the department set.
  Map<String, DoctorAnalysis> analyse(_Attempt a, List<DateTime> dates) {
    final out = <String, DoctorAnalysis>{};
    for (final doctor in config.doctors) {
      var blocks = 0;
      var singleDay = 0;
      var switches = 0;
      var owed = 0;
      var taken = 0;
      var longestOff = 0;
      var runOff = 0;
      String? blockCode;
      String? lastFamily;
      var blockLen = 0;
      var longestBlock = 0;

      void closeBlock() {
        if (blockLen == 0) return;
        blocks++;
        if (blockLen == 1) singleDay++;
        longestBlock = math.max(longestBlock, blockLen);
        owed += blockLen >= config.rules.daysOffBlockThreshold
            ? config.rules.daysOffPerLongBlock
            : config.rules.daysOffPerShortBlock;
        blockLen = 0;
      }

      for (final date in dates) {
        final code = a.worked[dateKey(date)]?[doctor.id];
        if (code == null) {
          closeBlock();
          blockCode = null;
          taken++;
          runOff++;
          longestOff = math.max(longestOff, runOff);
          continue;
        }
        runOff = 0;
        final family = _familyOf(code);
        if (lastFamily != null && family != null && family != lastFamily) {
          switches++;
        }
        if (family != null) lastFamily = family;
        if (code != blockCode) {
          closeBlock();
          blockCode = code;
        }
        blockLen++;
      }
      closeBlock();

      final over = <CeilingHit>[];
      final r = config.rules;
      if (r.maxBlocks != null && blocks > r.maxBlocks!) {
        over.add(CeilingHit('blocks', blocks, r.maxBlocks!));
      }
      if (r.maxSingleDayBlocks != null && singleDay > r.maxSingleDayBlocks!) {
        over.add(CeilingHit('singleDayBlocks', singleDay, r.maxSingleDayBlocks!));
      }
      if (r.maxFamilySwitches != null && switches > r.maxFamilySwitches!) {
        over.add(CeilingHit('familySwitches', switches, r.maxFamilySwitches!));
      }
      if (r.blockMaxDays != null && longestBlock > r.blockMaxDays!) {
        over.add(CeilingHit('blockLength', longestBlock, r.blockMaxDays!));
      }
      if (longestOff > r.maxDaysOffInRow) {
        over.add(CeilingHit('daysOffInRow', longestOff, r.maxDaysOffInRow));
      }
      // Keyed by id, not by name: two doctors who share a name are two people,
      // and a map keyed by name merges them silently - the second one's numbers
      // simply absent from a report that still looks right. In an Arabic
      // department of eight, two Ahmeds are ordinary.
      out[doctor.id] = DoctorAnalysis(
        doctorId: doctor.id,
        blocks: blocks,
        singleDayBlocks: singleDay,
        familySwitches: switches,
        daysOffOwed: owed,
        daysOffTaken: taken,
        longestDaysOffRun: longestOff,
        overCeilings: over,
      );
    }
    return out;
  }

  /// Rule 43: a family is the part of the day a code occupies, derived from its
  /// own start and end. A code with no hours falls into no family. One
  /// definition, in fairness_stages.dart, because the gathering stage and the
  /// block analysis must never disagree about which family a code is in.
  String? _familyOf(String code) => familyOf(config, code);

  /// Every hard rule in the department, checked against a finished month.
  List<String> validate(Map<String, List<Slot>> days, List<DateTime> dates) {
    final breaches = <String>[];
    final byDoctor = <String, Map<String, String>>{}; // doctor -> date -> code
    for (final date in dates) {
      final key = dateKey(date);
      final seen = <String>{};
      for (final slot in days[key]!) {
        final id = slot.doctorId;
        if (id == null) continue;
        if (!seen.add(id)) {
          breaches.add('$key: ${_name(id)} holds two posts the same day');
        }
        (byDoctor[id] ??= {})[key] = slot.code;
        final doctor = config.doctorById(id);
        if (doctor == null) continue;
        if (!doctor.allows(slot.code)) {
          breaches.add('$key: ${_name(id)} is not allowed on ${slot.code}');
        }
        if (doctor.unavailableDates.contains(key)) {
          breaches.add('$key: ${_name(id)} is on leave');
        }
        // Rule 67: the days he is away are not his to work.
        if (awayOn(id, key)) {
          breaches.add('$key: ${_name(id)} is away (rule 67)');
        }
        // Rule 68 item 5: nor the days before his contract starts.
        final start = startDateFor(id);
        if (start != null && start.isNotEmpty && key.compareTo(start) < 0) {
          breaches.add('$key: ${_name(id)} is before his start date (rule 68)');
        }
        if (!doctor.worksOn(date.weekday, config.weekendDays)) {
          breaches.add(doctor.blockedByWeekend(date.weekday, config.weekendDays)
              ? '$key: ${_name(id)} does not work weekends'
              : '$key: ${_name(id)} does not work that weekday (rule 24)');
        }
      }
    }
    for (final entry in byDoctor.entries) {
      final id = entry.key;
      final worked = entry.value;
      var run = 0;
      var nightRun = 0;
      DateTime? prev;
      for (final date in dates) {
        final key = dateKey(date);
        final code = worked[key];
        if (code == null) {
          run = 0;
          nightRun = 0;
          prev = date;
          continue;
        }
        final shift = config.shiftByCode(code);
        run += 1;
        if (run > config.rules.maxConsecutiveShifts) {
          breaches.add('$key: ${_name(id)} works more than '
              '${config.rules.maxConsecutiveShifts} days in a row');
        }
        if (shift != null && config.isNightShift(code)) {
          nightRun += 1;
          if (nightRun > config.rules.maxConsecutiveNights) {
            breaches.add('$key: ${_name(id)} works more than '
                '${config.rules.maxConsecutiveNights} nights in a row');
          }
        } else {
          nightRun = 0;
        }
        if (prev != null && date.difference(prev).inDays == 1) {
          final prevKey = dateKey(prev);
          final prevCode = worked[prevKey];
          final prevShift = prevCode == null ? null : config.shiftByCode(prevCode);
          if (prevShift != null && shift != null) {
            final prevEnd = (prev.day) * 1440 + prevShift.startMin + prevShift.durationMinutes;
            final thisStart = date.day * 1440 + shift.startMin;
            final rest = thisStart - prevEnd;
            if (rest < config.rules.minRestHours * 60) {
              breaches.add('$key: ${_name(id)} has ${(rest / 60).toStringAsFixed(1)}h '
                  'rest after $prevCode (needs ${config.rules.minRestHours}h)');
            }
            if (config.rules.noBackwardShiftWithoutDayOff &&
                shift.startMin < prevShift.startMin) {
              breaches.add('$key: ${_name(id)} goes from $prevCode to $code '
                  'without a day off');
            }
          }
        }
        prev = date;
      }
    }
    for (final doctor in config.doctors) {
      final n = byDoctor[doctor.id]?.length ?? 0;
      // Rule 11 and 23: the number is hard. A doctor one shift off is a breach
      // and the month is reported short, never relaxed to pass.
      if (n != doctor.targetShifts) {
        breaches.add('${doctor.name}: $n shifts against a number of '
            '${doctor.targetShifts}');
      }
    }
    return breaches;
  }

  String _name(String id) => config.doctorById(id)?.name ?? id;
}

/// One month in the running, with the four stages already measured on it.
///
/// The pool holds only the months that can still win, so the hard-rule check
/// runs on a handful of candidates instead of on all of them.
class _Pooled {
  final _Attempt attempt;
  final MonthStageValues values;

  const _Pooled(this.attempt, this.values);
}

/// One pass of the search. Kept private: the engine only exposes a month.
/// How long one inner walk may run: its own ceiling, or what is left of the
/// search's budget when that is shorter.
///
/// One rule in one place, because the walk and the search disagreeing about the
/// clock is exactly the overrun this is written against. A deadline already
/// passed gives zero, not a negative number: "no time left" and "minus four
/// seconds left" are the same instruction to a loop.
int innerWalkCapMs(DateTime? searchDeadline,
    {DateTime? now, int ceilingMs = 20000}) {
  if (searchDeadline == null) return ceilingMs;
  final left = searchDeadline.difference(now ?? DateTime.now()).inMilliseconds;
  if (left <= 0) return 0;
  return left < ceilingMs ? left : ceilingMs;
}

class _Attempt {
  final DepartmentConfig config;
  final List<DateTime> dates;
  final _Lcg rng;

  /// The tail of the month before: how many days back, and per doctor the code
  /// he worked on each of those days (null when he did not work).
  final Map<String, List<String?>> history = {};

  /// 0 fills the month forwards, 1 backwards, 2 thinnest day first.
  final int order;

  /// Rule 51: how hard the attempt pulls a doctor back onto the shift he worked
  /// yesterday, which is what makes a block. 0 keeps the department's own pull,
  /// 1 makes longer blocks and 2 shorter ones, so a retry can try a different
  /// number of blocks instead of the same arrangement again.
  final int blockBias;

  final Map<String, List<Slot>> days = {};

  /// Rules 67 and 68: the absences this build is against, and the day each
  /// doctor's contract starts. A doctor is never placed on a day he is away or
  /// on a day before his contract.
  final List<MonthAbsence> absences;
  final Map<String, String> startDates;

  /// When the whole search must be over, carried down into the inner walk.
  ///
  /// The walk has its own twenty-second ceiling, and a search with one second
  /// left of its budget used to spend twenty in a single walk: the deadline was
  /// checked between attempts only, so the last attempt could overrun it by
  /// nineteen seconds. A stepped search pays that on the screen's thread, which
  /// is the freeze the head reported. Null means no deadline to inherit.
  final DateTime? searchDeadline;

  /// date -> its position in the month, computed once: the rest and run checks
  /// walk days, and looking the position up by scanning made a thirty-doctor
  /// department take twelve seconds.
  late final Map<String, int> dateIndex = {
    for (var i = 0; i < dates.length; i++) dateKey(dates[i]): i
  };
  late final Map<String, DateTime> dateByKey = {
    for (final d in dates) dateKey(d): d
  };

  /// Running counts of the two things the score compares a doctor against the
  /// average for. They are kept as work is placed: recomputing the average by
  /// walking every doctor and every day, for every candidate of every post, is
  /// what made a thirty-doctor month take fourteen seconds.
  final Map<String, int> restDays = {};
  final Map<String, int> nightShifts = {};

  /// Rules 43 and 44, stage 3: what one family switch costs in the placement.
  /// Derived from the largest number in the month so it always sits below one
  /// shift of the load term (`55 / number`), whatever the department's numbers
  /// are: `(55 / largest) - 1`, and 0 when even that is not positive.
  ///
  /// Two things limit it, and both are structural rather than a matter of
  /// tuning. It sits below the random jitter (0-12, mean 6), so it can only
  /// decide between candidates that land within two points of each other after
  /// every other term. And the fill is the only pass that reads `_score`: by the
  /// time it reaches the end of the month most doctors are at `need <= 0` and
  /// are filtered out of `_candidates` before `_score` is ever called, so the
  /// last days - where a block most easily breaks into a switch - are exactly
  /// where the term has the least room to act. The switches therefore have to
  /// be taken out where they are made, which is the repair passes below.
  late final int familyPenalty = () {
    var largest = 1;
    for (final d in config.doctors) {
      if (d.targetShifts > largest) largest = d.targetShifts;
    }
    final below = (55 ~/ largest) - 1;
    return below > 0 ? below : 0;
  }();
  int totalRestDays = 0;
  int totalNightShifts = 0;

  bool _isRestDay(DateTime d) =>
      config.weekendDays.contains(d.weekday) ||
      config.holidays.contains(dateKey(d));

  void _countPlacement(String key, String doctorId, String code) {
    final date = dateByKey[key];
    if (date != null && _isRestDay(date)) {
      restDays[doctorId] = (restDays[doctorId] ?? 0) + 1;
      totalRestDays++;
    }
    if (config.isNightShift(code)) {
      nightShifts[doctorId] = (nightShifts[doctorId] ?? 0) + 1;
      totalNightShifts++;
    }
  }
  final Map<String, Map<String, String>> worked = {}; // date -> doctor -> code
  final Map<String, int> need = {};

  /// Rule 35: how far above his own number each doctor may go, from the card.
  final Map<String, int> overtimeExtra;

  /// The card's days in this month. Empty when the card names numbers instead.
  final Set<String> overtimeDays;
  final List<ReportNote> notes = [];

  _Attempt(this.config, this.dates, this.rng,
      {MonthSchedule? previousMonth,
      int surplus = 0,
      this.order = 0,
      this.blockBias = 0,
      MonthSchedule? existing,
      DateTime? frozenUntil,
      this.absences = const [],
      this.startDates = const {},
      this.overtimeExtra = const {},
      this.overtimeDays = const {},
      this.traceScores = false,
      this.traceGather = false,
      this.searchDeadline,
      required this.monthBreaches}) {
    // Rule 33 stage 0, his confirmation of 28 December 2026: «الخريطة المفروض
    // أولوية، دي اللي التطبيق قايم عليها». The month's posts are read off the
    // drawing rather than built beside it: the map is made first, from the
    // department's own cover, and every post in the day table is one of its
    // posts. A post that is not in the map has no way into the month.
    map = MonthMap.draft(config: config, monthStart: dates.first);
    for (final d in dates) {
      final key = dateKey(d);
      // The day's posts are the cover's own list, in the cover's own order, and
      // each one is linked to the map post that decided it. The map groups its
      // posts by code; the grid keeps the order the department wrote. Both are
      // the same posts - the placement reads the map's, the sheet keeps the
      // cover's - and a cover that lists a code twice with another code between
      // (A, B, A) keeps its shape.
      days[key] = [for (final code in config.postsFor(d)) Slot(code: code)];
      worked[key] = {};
      final unlinked = <String, List<MapPost>>{};
      for (final cell in map.cells) {
        if (cell.dateKey != key) continue;
        unlinked.putIfAbsent(cell.code, () => []).addAll(cell.posts);
      }
      for (final slot in days[key]!) {
        final list = unlinked[slot.code];
        if (list == null || list.isEmpty) continue;
        list.removeAt(0).slot = slot;
      }
    }
    for (final d in config.doctors) {
      // Rule 35: the card's allowance is capacity, so the need starts above the
      // number rather than the number being raised anywhere else.
      need[d.id] = d.targetShifts + (overtimeExtra[d.id] ?? 0);
      history[d.id] = _readTail(previousMonth, d.id);
    }
    // The worked days are copied in first, so the extra cover goes where it can
    // still be worked: a day already behind today cannot take a new post, and a
    // surplus added there would be counted and then wiped.
    if (existing != null && frozenUntil != null) {
      _freezeWorkedDays(existing, frozenUntil);
    }
    // Rule 32 as the department reads it: the cover is closed first and the
    // posts above it are added after that, so the surplus can never land on a
    // day whose cover still has a hole. [_addSurplus] runs from [run].
    _surplusToPlace = surplus;
  }

  /// The posts the doctors' numbers paid for above the cover. Placed only after
  /// the cover is closed.
  int _surplusToPlace = 0;

  /// Rule 33 stage 0: the drawing this month is built from. Every post in
  /// [days] came from one of its cells.
  late final MonthMap map;

  /// Rule 27: the days that have already been worked are copied in as they
  /// stand and never moved. The rest of the month is built around them.
  void _freezeWorkedDays(MonthSchedule existing, DateTime frozenUntil) {
    for (final date in dates) {
      if (!date.isBefore(DateTime(frozenUntil.year, frozenUntil.month, frozenUntil.day))) {
        continue;
      }
      final key = dateKey(date);
      final standing = existing.days[key];
      if (standing == null) continue;
      days[key] = [for (final slot in standing) Slot(
        code: slot.code,
        doctorId: slot.doctorId,
        pinned: true,
      )];
      for (final slot in days[key]!) {
        final id = slot.doctorId;
        if (id == null) continue;
        // Rule 25 comes before the freeze: a day a doctor is now on leave is not
        // his to work, so the copied month gives him up there and the post goes
        // back into the fill. Rule 27 freezes the days that have been worked;
        // it does not freeze a placement the department has since said cannot
        // happen, and a month rebuilt for a leave must not keep the shift the
        // leave was recorded to remove.
        final doctor = config.doctorById(id);
        final onLeave = doctor != null &&
            (doctor.unavailableDates.contains(key) ||
                _away(id, key) ||
                _beforeStart(id, key));
        if (onLeave) {
          slot.doctorId = null;
          notes.add(ReportNote('frozenDayDropped', {
            'doctor': id,
            'date': key,
            'code': slot.code,
            'reason': 'the day is not his to work (rule 25)',
          }));
          continue;
        }
        worked[key]![id] = slot.code;
        need[id] = (need[id] ?? 0) - 1;
      }
    }
  }

  /// Rule 33 as the department amended it: ONE ranked list of shift-and-day
  /// pairs decides who takes the surplus FIRST. The list orders priority; it
  /// does not exclude - the pairs on it take the surplus in order, and whatever
  /// is left goes to the rest of the month after them. So a day left off the
  /// list is not banned: it sits at the bottom and takes nothing unless the
  /// surplus is bigger than the list can absorb. There is no per-day maximum.
  ///
  /// Whatever cannot be placed is not a note about arithmetic: the doctors'
  /// numbers paid for those posts, so it is the numbers the month cannot carry
  /// and it is reported as that shortfall.
  void _addExtras(int surplus) {
    var placed = 0;
    final surplusOnDay = <String, int>{};
    final surplusOnCode = <String, int>{};
    final frozen = <String>{
      for (final entry in days.entries)
        if (entry.value.any((slot) => slot.pinned)) entry.key,
    };

    void put(String key, String code) {
      days[key]!.add(Slot(code: code));
      surplusOnDay[key] = (surplusOnDay[key] ?? 0) + 1;
      surplusOnCode[code] = (surplusOnCode[code] ?? 0) + 1;
      placed++;
    }

    final order = config.rules.surplusOrder;
    if (order.isEmpty) {
      // The fallback: thinnest first, earliest first when they tie.
      var moved = true;
      while (placed < surplus && moved) {
        moved = false;
        final ordered = dates.toList()
          ..sort((a, b) {
            final byPosts =
                days[dateKey(a)]!.length.compareTo(days[dateKey(b)]!.length);
            if (byPosts != 0) return byPosts;
            return a.compareTo(b);
          });
        for (final date in ordered) {
          if (placed >= surplus) break;
          final key = dateKey(date);
          if (frozen.contains(key)) continue;
          final slots = days[key]!;
          if (slots.isEmpty) continue;
          // Only a code the department marked as taking a surplus may carry
          // one, list or no list: the flag is the department's word on it.
          final code = slots.first.code;
          if (!config.shiftCodes
              .any((c) => c.code == code && c.distributable)) {
            continue;
          }
          put(key, code);
          moved = true;
        }
      }
    } else {
      // The ranked list, in its own order. Within a row, the days it names are
      // taken earliest first, one surplus post each, until the surplus is used.
      final named = <String>{};
      for (final row in order) {
        if (placed >= surplus) break;
        final code = row.code;
        final distributable = config.shiftCodes
            .any((c) => c.code == code && c.distributable);
        if (!distributable) continue;
        for (final date in dates) {
          if (placed >= surplus) break;
          if (date.weekday != row.weekday) continue;
          final key = dateKey(date);
          if (frozen.contains(key)) continue;
          if (days[key]!.isEmpty) continue;
          named.add('$key|$code');
          put(key, code);
        }
      }

      // Then the rest of the month, after the list: the pairs it did not name
      // take what is left, thinnest day first, in that day's own distributable
      // code. The list ordered them last; it did not shut them out.
      var moved = true;
      while (placed < surplus && moved) {
        moved = false;
        final ordered = dates.toList()
          ..sort((a, b) {
            final byPosts =
                days[dateKey(a)]!.length.compareTo(days[dateKey(b)]!.length);
            if (byPosts != 0) return byPosts;
            return a.compareTo(b);
          });
        for (final date in ordered) {
          if (placed >= surplus) break;
          final key = dateKey(date);
          if (frozen.contains(key)) continue;
          final slots = days[key]!;
          if (slots.isEmpty) continue;
          final code = slots.first.code;
          if (!config.shiftCodes
              .any((c) => c.code == code && c.distributable)) {
            continue;
          }
          if (named.contains('$key|$code')) continue;
          put(key, code);
          named.add('$key|$code');
          moved = true;
        }
      }
    }

    if (placed < surplus) {
      notes.add(ReportNote('shortOfNumbers', {'value': surplus - placed}));
    }

    // Rule 33's fairness check runs AFTER distribution and is measured on the
    // surplus itself, never on a day's total: a day with a higher base cover
    // legitimately holds more doctors, so comparing totals would call a fair
    // month unfair. A gap above one is reported with the reason.
    if (placed > 0) {
      final dayCounts = surplusOnDay.values.toList();
      final dayGap = dayCounts.isEmpty
          ? 0
          : dayCounts.reduce((a, b) => a > b ? a : b) -
              dayCounts.reduce((a, b) => a < b ? a : b);
      final codeCounts = surplusOnCode.values.toList();
      final codeGap = codeCounts.isEmpty
          ? 0
          : codeCounts.reduce((a, b) => a > b ? a : b) -
              codeCounts.reduce((a, b) => a < b ? a : b);
      if (dayGap > 1 || codeGap > 1) {
        notes.add(ReportNote('surplusFairness', {
          'days': dayGap,
          'shifts': codeGap,
        }));
      }
    }
  }

  /// The last `lookBackDays` days of the previous month, oldest first. An empty
  /// list means there was nothing to read and the month starts clean.
  List<String?> _readTail(MonthSchedule? previous, String doctorId) {
    final depth = config.rules.lookBackDays;
    if (previous == null || depth <= 0) return const [];
    final out = <String?>[];
    for (var back = depth; back >= 1; back--) {
      final day = dates.first.subtract(Duration(days: back));
      final key = dateKey(day);
      if (day.month != previous.month || day.year != previous.year) {
        out.add(null);
        continue;
      }
      final slots = previous.days[key];
      if (slots == null) {
        out.add(null);
        continue;
      }
      String? code;
      for (final slot in slots) {
        if (slot.doctorId == doctorId) code = slot.code;
      }
      out.add(code);
    }
    return out;
  }

  int get unfilledCount =>
      days.values.expand((s) => s).where((s) => s.doctorId == null).length;

  /// The distribution, in one order and one pass: the day's cover first, then
  /// the posts above it on the days whose cover is whole, then the audit that
  /// reads the table and says what is missing. Nothing moves a doctor after he
  /// is placed - a pass that re-places him is a second opinion on a decision
  /// already made, and every one of them undid something the order had got
  /// right.
  void run() {
    _placePins();
    _fillCover();
    switchTrace['afterCover'] = _switchCount();
    // Rule 33 makes a whole cover the precondition for a surplus post, and the
    // department's ranked list is read against that precondition. A cover post
    // the fill could not close on the spot is closed first - the move pass below
    // is the same one the month runs at the end - so the list is not refused
    // because a hole the engine can still close was open when the list was read.
    _closeCoverByMoving();
    switchTrace['afterCoverMove'] = _switchCount();
    _addSurplus(_surplusToPlace);
    switchTrace['afterSurplus'] = _switchCount();
    _fillSurplus();
    // The same pass carries on: it does not stop while a doctor still has
    // capacity and a post he may take is open. Nothing already placed moves.
    _fillRest();
    switchTrace['afterSurplusFill'] = _switchCount();
    // Rule 36: the totals are one clause of fairness and the codes are another.
    // The pass reads the finished month, and the trace records what it did to
    // the switch count, so a month can never report a count no pass counted.
    _handoverForOpenPosts();
    _balanceSpread();
    _balanceTotals();
    _balanceWeekendAndHolidayDays();
    switchTrace['afterSpread'] = _switchCount();
    // Rule 44, and rule 12's order: gathering comes after fairness, so it is
    // handed the month the spread pass left - a month whose codes are already
    // inside the window - and may not take it back outside. Rule 43's previous
    // month is read inside the pass, so this is also what makes the month
    // before change the month.
    // Rule 17: the counts come out equal, and the selection alone is not a
    // guarantee of it. The pass below is the one that pulls a doctor back onto
    // his number by exchanging two posts across two days - the edge case is a
    // month that arrives with somebody above his number already (a manual edit,
    // a frozen day, a pin carried in), and it is the path that puts him back.
    _balanceTargets();
    // The count the gather pass is measured against: the month the balancing
    // passes left. It is the same number as `afterSpread` when nothing was out
    // of line, and it is the one rule 44 is judged on.
    switchTrace['afterBalance'] = _switchCount();
    _gather();
    switchTrace['afterGather'] = _switchCount();
    // A post the earlier passes could not place may be placeable once they have
    // moved the doctors they were allowed to move - a surplus post nobody could
    // take when it was added is capacity the month paid for and left empty.
    _fillRest();
    // The repair the old pipeline ran: an open post - above the cover as well as
    // on it - is closed by handing a colleague's post on the same day to a
    // doctor who still owes a shift. It runs on every open post, not only the
    // cover's, because an empty extra is capacity the month paid for.
    _repair();
    // Rule 39: the days off gather into blocks, and the cap is reported.
    _spreadDaysOff();
    // Fairness is stage 1 and gathering stage 3, so the window is enforced on
    // the month the later passes left, not only on the one they were handed.
    _balanceSpread();
    _balanceTotals();
    _balanceWeekendAndHolidayDays();
    // Rule 45: the cover comes before everything else, and before the surplus.
    // A cover post left open because one of a doctor's other posts would push
    // his run one day over the cap is closed by handing that other post to a
    // colleague who can take it - nothing is left open by the move, because the
    // post he gives up is taken, not dropped.
    _closeCoverByMoving();
    // The last point at which a pass can change the count, recorded so the
    // report's number and the trace's number can be compared at the end rather
    // than at whichever pass the reader guessed was last.
    switchTrace['afterFinal'] = _switchCount();
    // The numbers are the first clause of fairness, and the passes after
    // [_balanceTargets] can put a doctor back over his own: a repair or a fill
    // takes the doctor who can take the post, and "can take it" is not "is owed
    // it". Measured on his department's shape on 27 December, two doctors on
    // eight shifts came out on ten and nine. So the same pass runs last, on the
    // month that is about to be handed over, and a post it cannot give to a
    // doctor who is still owed one stays open rather than sitting on somebody
    // above his number.
    _balanceTargets();
    _audit();
  }

  /// Puts the best doctor on one open post by the engine's one criterion: what
  /// the month says (terms), then what the placement costs him in family
  /// switches, then the draw. Every hard rule was already applied when the
  /// candidates were worked out, so this is a choice among men who may take it.
  void _place(DateTime date, String key, Slot slot, List<String> candidates) {
    final isCover = (_coverSlots[key] ?? const <Slot>{}).contains(slot);
    // Rule 68 item 3: on a cover post a joiner takes it before anyone else,
    // within his own number. Above the cover he takes his turn with everyone
    // else, because the surplus is not what he came for.
    final joiners =
        isCover ? candidates.where(_isJoiner).toList() : const <String>[];
    final pool = joiners.isNotEmpty ? joiners : candidates;
    String? bestId;
    var bestTerms = double.negativeInfinity;
    var bestSwitch = 1 << 30;
    var bestDraw = double.negativeInfinity;
    for (final id in pool) {
      final parts = _scoreParts(date, id, slot.code);
      final switchCost = _switchDelta(id, key, slot.code);
      var better = false;
      if (bestId == null || parts.terms > bestTerms) {
        better = true;
      } else if (parts.terms == bestTerms) {
        if (switchCost < bestSwitch) {
          better = true;
        } else if (switchCost == bestSwitch && parts.draw > bestDraw) {
          better = true;
        }
      }
      if (better) {
        bestTerms = parts.terms;
        bestSwitch = switchCost;
        bestDraw = parts.draw;
        bestId = id;
      }
    }
    if (bestId != null) _assign(key, bestId, slot);
  }

  /// The cover, in one pass: every cover post in the month, the post fewest
  /// doctors can take first, and the earlier day first when two are equally
  /// hard. A cover post nobody can take is left open here and reported by
  /// [_audit] - it is never covered by moving someone later.
  void _fillCover() {
    _syncNeed();
    // Scarcest post first: the one two doctors can take waits for nothing, and
    // the one nine can take waits behind it. Then the day with the smallest
    // pool, so a thin day is closed before a rich one takes another doctor.
    final hard = <String, int>{};
    final poolOf = <String, int>{};
    for (final date in dates) {
      final key = dateKey(date);
      var pool = 0;
      for (final cell in map.cells) {
        if (cell.dateKey != key) continue;
        final count = _candidates(date, cell.code).length;
        hard['$key|${cell.code}'] = count;
        pool += count * cell.postsCount;
      }
      poolOf[key] = pool;
    }
    // The department's ranked list is the surplus order; here it only breaks a
    // tie between two posts the first two keys cannot separate.
    final rank = <String, int>{};
    for (var i = 0; i < config.rules.surplusOrder.length; i++) {
      final row = config.rules.surplusOrder[i];
      rank['${row.weekday}|${row.code}'] = i;
    }
    // The posts the placement works on are the map's posts: rule 33 stage 0,
    // «الخريطة المفروض أولوية، دي اللي التطبيق قايم عليها». A post the map does
    // not carry is not offered to a doctor at all, so the grid cannot grow a
    // post the drawing never decided.
    final posts = <_Post>[
      for (final entry in map.postsInOrder)
        if (entry.$2.slot != null && dateByKey.containsKey(entry.$1))
          _Post(dateByKey[entry.$1]!, entry.$1, entry.$2.slot!),
    ]..sort((a, b) {
        final ca = hard['${a.key}|${a.slot.code}'] ?? 0;
        final cb = hard['${b.key}|${b.slot.code}'] ?? 0;
        if (ca != cb) return ca.compareTo(cb);
        final pa = poolOf[a.key] ?? 0;
        final pb = poolOf[b.key] ?? 0;
        if (pa != pb) return pa.compareTo(pb);
        // Setting S39 `empty_post_priority`: the order in which posts are left
        // empty when the shortfall survives the ladder. A post the order names
        // early is filled last, so the ones it names late are the ones the month
        // keeps. The default - no list - is the document's own: nights are the
        // last thing left empty, so they are filled first.
        final ea = _abandonRank(a.slot.code);
        final eb = _abandonRank(b.slot.code);
        if (ea != eb) return eb.compareTo(ea);
        final ra = rank['${a.date.weekday}|${a.slot.code}'] ?? 1 << 20;
        final rb = rank['${b.date.weekday}|${b.slot.code}'] ?? 1 << 20;
        if (ra != rb) return ra.compareTo(rb);
        return a.date.compareTo(b.date);
      });
    for (final post in posts) {
      if (post.slot.doctorId != null) continue;
      final candidates = _candidates(post.date, post.slot.code);
      if (candidates.isNotEmpty) {
        _place(post.date, post.key, post.slot, candidates);
      }
      // A cover post nobody free can take is not abandoned while a doctor
      // already working that day could take it and hand his own post to
      // someone else. The chain runs inside this pass, before the month is
      // finished - it is the same walk reaching further, not a repair after it.
      if (post.slot.doctorId == null) {
        _fillByChain(post.date, post.slot, 0, <String>{});
      }
      // Rule 45 puts the cover first among the things the month fills, and rule
      // 35 says what happens when the numbers cannot reach it: a shift above a
      // doctor's number is overtime, and overtime is his to approve, never the
      // engine's to place (rule 67 item 6). So a cover post that survives every
      // doctor who still owes a shift stays open and is reported with its
      // reason - the month is short by its numbers, not quietly over them.
    }
  }

  /// Setting S39 `empty_post_priority`, as a rank: 0 is left empty first. With
  /// no list the document's default applies - nights are the last thing left
  /// empty, so they rank above the rest.
  int _abandonRank(String code) {
    final list = config.rules.emptyPostPriority;
    if (list.isNotEmpty) {
      final i = list.indexOf(code);
      return i < 0 ? list.length : i;
    }
    return config.isNightShift(code) ? 1 : 0;
  }

  /// A day's cover is whole when every cover post on it holds a doctor.
  bool _coverWhole(String key) {
    final cover = _coverSlots[key] ?? const <Slot>{};
    return !cover.any((slot) => slot.doctorId == null);
  }

  /// Fills the posts added above the cover, by the same criterion. Only days
  /// whose cover is whole carry one, so a month can never show a doctor on the
  /// extra while the sheet shows an empty cover code beside him.
  void _fillSurplus() {
    _syncNeed();
    final cover = <Slot>{};
    for (final key in days.keys) {
      cover.addAll(_coverSlots[key] ?? const <Slot>{});
    }
    final posts = <_Post>[
      for (final date in dates)
        for (final slot in days[dateKey(date)]!)
          if (!cover.contains(slot)) _Post(date, dateKey(date), slot),
    ];
    for (final post in posts) {
      if (post.slot.doctorId != null) continue;
      if (!_coverWhole(post.key)) continue;
      final candidates = _candidates(post.date, post.slot.code);
      if (candidates.isEmpty) continue;
      _place(post.date, post.key, post.slot, candidates);
    }
  }

  /// Rule 33 as the department amended it: ONE ranked list of shift-and-day
  /// pairs decides who takes the surplus FIRST, and the days it does not name
  /// take what is left, thinnest day first. A post is only added to a day whose
  /// cover is whole - that is the whole point of closing the cover first.
  void _addSurplus(int surplus) {
    if (surplus <= 0) return;
    var placed = 0;
    final surplusOnDay = <String, int>{};
    final frozen = <String>{
      for (final entry in days.entries)
        if (entry.value.any((slot) => slot.pinned)) entry.key,
    };

    // Rule 33 item 5: the difference between the day with the most surplus and
    // the day with the least may not exceed `fairness_tolerance` - the same
    // setting, S41. Rule 45 puts fairness after the cover and the numbers and
    // before the ranked list, so the tolerance gates the list rather than the
    // other way round.
    // The least any day that CAN carry a surplus is holding. A day whose cover
    // is not whole is not in the comparison: it never takes one (rule 33: the
    // cover is a precondition), so counting it would hold the minimum at zero
    // for ever and cap every day at one post - which is a per-day maximum, the
    // thing item 4 says does not exist.
    int leastSurplus() {
      var least = 1 << 30;
      for (final date in dates) {
        final key = dateKey(date);
        if (!_coverWhole(key)) continue;
        final count = surplusOnDay[key] ?? 0;
        if (count < least) least = count;
      }
      return least == 1 << 30 ? 0 : least;
    }

    bool canCarry(String key, String code, {bool needsTaker = true}) {
      if (frozen.contains(key)) return false;
      if (!_coverWhole(key)) return false;
      if (days[key]!.isEmpty) return false;
      if ((surplusOnDay[key] ?? 0) >=
          leastSurplus() + config.rules.fairnessTolerance) {
        return false;
      }
      if (!config.shiftCodes.any((c) => c.code == code && c.distributable)) {
        return false;
      }
      // A post above the cover that nobody left can take is not capacity: it
      // would sit empty while a doctor stays a shift short of his number. The
      // surplus goes where the doctors who still owe a shift can work it.
      // Rule 33 item 2: the ranked list is the department's own decision and
      // takes the surplus before the least-covered pass, so a listed day is not
      // refused because the doctor who owes a shift cannot work that code - the
      // list already said where the extra goes. The fallback days are the ones
      // that have to be workable.
      if (!needsTaker) return true;
      final date = dateByKey[key];
      if (date == null) return true;
      return config.doctors.any((doctor) =>
          (need[doctor.id] ?? 0) > 0 &&
          !(worked[key]?.containsKey(doctor.id) ?? false) &&
          _mayTake(doctor, date, code));
    }

    /// Who could take this day and code at the moment the pass reaches it:
    /// the same predicate [put] uses, counted instead of taken. Rule 33 stage 0
    /// asks the map for "the posts and the eligible" per day and code, and an
    /// eligibility read after the month is finished says zero everywhere -
    /// every doctor is on his number by then. So the drawing records it as it
    /// goes, once per cell, the first time it looks.
    int takers(String key, String code) {
      final date = dateByKey[key];
      if (date == null) return 0;
      var n = 0;
      for (final doctor in config.doctors) {
        if ((need[doctor.id] ?? 0) <= 0) continue;
        if (worked[key]?.containsKey(doctor.id) ?? false) continue;
        if (!doctor.allows(code)) continue;
        if (!_mayTake(doctor, date, code)) continue;
        n++;
      }
      return n;
    }

    void noteEligible(String key, String code) {
      surplusEligibleAtDraw.putIfAbsent('$key|$code', () => takers(key, code));
    }

    // The extras per code, so the fallback can spread them over the codes as
    // rule 33 item 5 asks, not pile them on the day's first code.
    final surplusOnCode = <String, int>{};

    /// A surplus post is a post AND the doctor who works it, in the same step.
    /// A post added where nobody can hold it is an empty cell: it makes the
    /// month's `filled` lower than its `required` for no stated reason, and it
    /// let the report say "surplus placed 4" over a sheet holding three. No
    /// taker, no post - the pass moves to the next day.
    bool put(String key, String code) {
      final date = dateByKey[key];
      if (date == null) return false;
      Doctor? taker;
      for (final doctor in config.doctors) {
        if ((need[doctor.id] ?? 0) <= 0) continue;
        if (worked[key]?.containsKey(doctor.id) ?? false) continue;
        if (!doctor.allows(code)) continue;
        if (!_mayTake(doctor, date, code)) continue;
        taker = doctor;
        break;
      }
      if (taker == null) return false;
      final slot = Slot(code: code);
      days[key]!.add(slot);
      map.recordPost(key, code, layer: MapLayer.surplus, slot: slot);
      _assign(key, taker.id, slot);
      surplusOnDay[key] = (surplusOnDay[key] ?? 0) + 1;
      surplusOnCode[code] = (surplusOnCode[code] ?? 0) + 1;
      placed++;
      return true;
    }

    final named = <String>{};
    var rowIndex = -1;
    for (final row in config.rules.surplusOrder) {
      rowIndex++;
      if (placed >= surplus) break;
      for (final date in dates) {
        if (placed >= surplus) break;
        if (date.weekday != row.weekday) continue;
        final key = dateKey(date);
        noteEligible(key, row.code);
        if (!canCarry(key, row.code)) continue;
        if (!put(key, row.code)) continue;
        while (surplusRowPlacedPosts.length <= rowIndex) {
          surplusRowPlacedPosts.add(0);
        }
        surplusRowPlacedPosts[rowIndex]++;
        named.add('$key|${row.code}');
      }
    }

    var moved = true;
    while (placed < surplus && moved) {
      moved = false;
      final ordered = dates.toList()
        ..sort((a, b) {
          final byPosts =
              days[dateKey(a)]!.length.compareTo(days[dateKey(b)]!.length);
          return byPosts != 0 ? byPosts : a.compareTo(b);
        });
      for (final date in ordered) {
        if (placed >= surplus) break;
        final key = dateKey(date);
        if (days[key]!.isEmpty) continue;
        // Rule 33 item 5 reads the fairness of the surplus "بين الشيفتات" as
        // well as between days: the extra posts are spread over the codes, not
        // piled on whichever code the day happens to list first. Taking the
        // day's first code put every extra on that one code - measured at twelve
        // doctors, A ended 12-14 against C at 1-4 on the same month - and the
        // per-code window could not hold for a reason that was the pass's, not
        // the month's.
        String? code;
        for (final candidate in days[key]!) {
          if (!config.shiftCodes
              .any((c) => c.code == candidate.code && c.distributable)) {
            continue;
          }
          noteEligible(key, candidate.code);
          if (!canCarry(key, candidate.code)) continue;
          if (code == null ||
              (surplusOnCode[candidate.code] ?? 0) < (surplusOnCode[code] ?? 0)) {
            code = candidate.code;
          }
        }
        if (code == null) continue;
        // Rule 33 item 4: there is no per-day maximum on the surplus posts, only
        // the fairness tolerance in item 5. This loop used to remember the pair
        // it had just used and skip it for ever, which made one extra per day a
        // cap nobody wrote: a month with capacity for 51 extras stopped at 31
        // (one per day) and left every doctor under his number, then reported
        // the rest of the surplus as unplaced beside a complete cover. The
        // tolerance inside [canCarry] is what stops the pass, not a memory of
        // what it already did.
        put(key, code);
        surplusFallbackPosts++;
        moved = true;
      }
    }
    surplusPlacedPosts = placed;
  }

  /// The posts above the cover this attempt actually added, and where they came
  /// from: the ranked list or the least-covered fallback.
  int surplusPlacedPosts = 0;

  /// Rule 33 item 2: how many posts each row of the department's ranked list
  /// placed, in the list's own order. A row that placed nothing says where the
  /// pass stopped, and the screen reads the first zero to name it.
  final List<int> surplusRowPlacedPosts = [];

  /// Rule 33 item 3: the posts the least-covered fallback placed after the
  /// listed rows ran out.
  int surplusFallbackPosts = 0;

  /// Rule 33 stage 0: for each day and code the surplus pass looked at, how
  /// many doctors could take it when it looked. Keyed `dateKey|code`.
  final Map<String, int> surplusEligibleAtDraw = {};

  /// Every cover post the month could not fill, with the doctors who could have
  /// taken it. Written by [_audit], read by the report - nothing acts on it.
  final List<OpenCoverPost> auditOpen = [];

  /// Every doctor who ended the pass with capacity left, and the open posts he
  /// could have taken. Written by [_audit], read by the report.
  final List<UnspentCapacity> auditUnspent = [];

  /// The pass carried on to its end: while a doctor has capacity left and a post
  /// he may take is open, the post is filled. The cover comes first, then the
  /// posts above it on days whose cover is whole, and the scarcest post first
  /// inside each group. Nothing already placed is moved - this is the same walk
  /// finishing, not a repair after it.
  void _fillRest() {
    _syncNeed();
    var placed = true;
    while (placed) {
      placed = false;
      final posts = <_Post>[];
      for (final date in dates) {
        final key = dateKey(date);
        final cover = _coverSlots[key] ?? const <Slot>{};
        for (final slot in days[key]!) {
          if (slot.doctorId != null) continue;
          if (!cover.contains(slot) && !_coverWhole(key)) continue;
          posts.add(_Post(date, key, slot));
        }
      }
      posts.sort((a, b) {
        final ca = (_coverSlots[a.key]?.contains(a.slot) ?? false) ? 0 : 1;
        final cb = (_coverSlots[b.key]?.contains(b.slot) ?? false) ? 0 : 1;
        if (ca != cb) return ca.compareTo(cb);
        final na = _candidates(a.date, a.slot.code).length;
        final nb = _candidates(b.date, b.slot.code).length;
        if (na != nb) return na.compareTo(nb);
        return a.date.compareTo(b.date);
      });
      for (final post in posts) {
        final candidates = _candidates(post.date, post.slot.code)
            .where((id) => (need[id] ?? 0) > 0)
            .toList();
        if (candidates.isNotEmpty) {
          _place(post.date, post.key, post.slot, candidates);
        }
        if (post.slot.doctorId == null) {
          _fillByChain(post.date, post.slot, 0, <String>{});
        }
        if (post.slot.doctorId != null) {
          placed = true;
          break;
        }
      }
    }
  }

  /// Rule 45, across the days: a cover post that is open only because the
  /// doctor who could take it is one day over the consecutive-run cap is closed
  /// by moving one of his own posts to a colleague. Bounded, and it never
  /// leaves a post open: the shift he gives up is taken by the colleague.
  void _closeCoverByMoving() {
    for (var pass = 0; pass < 3; pass++) {
      var changed = false;
      for (final date in dates) {
        final key = dateKey(date);
        final cover = _coverSlots[key] ?? const <Slot>{};
        for (final slot in days[key]!) {
          if (slot.doctorId != null) continue;
          // Rule 45 puts the cover first, and it is tried first here: a cover
          // post is closed before an extra is. An extra is closed too, because a
          // doctor one shift short of his number and an empty post he could hold
          // is the same defect on the other side of the cover.
          if (_closeOne(date, key, slot)) changed = true;
        }
      }
      if (!changed) break;
    }
  }

  bool _closeOne(DateTime date, String key, Slot open) {
    final index = dateIndex[key] ?? -1;
    if (index < 0) return false;
    for (final doctor in config.doctors) {
      if ((need[doctor.id] ?? 0) <= 0) continue;
      if (worked[key]!.containsKey(doctor.id)) continue;
      if (!doctor.allows(open.code)) continue;
      // Rules 67, 68 and the weekend: a post he is not there for is not a post
      // a move can hand him. The cover is answered by whoever may work the day;
      // when nobody may, the post stays open and the audit names it.
      if (!_mayTakeDay(doctor, date)) continue;
      final blocked = _restBlock(doctor, date, open.code);
      // The block that a move can answer: a run one day too long, a backward
      // shift, or a rest gap with a post the move can take away. A boundary
      // with the month before is not a block a move inside this month answers,
      // and it is left to the audit to name.
      if (blocked != 'rule38:consecutiveRun' &&
          blocked != 'rule41:backwardShift' &&
          blocked != 'rule41:restGap') {
        continue;
      }
      // Rule 45 puts the cover above everything else, and a run that blocks a
      // doctor is not one day long: a doctor refused because placing him would
      // make six days in a row gives up any post inside that run, not only the
      // one next door. The reach is the cap itself - a run longer than the cap
      // is not a run the rule is about - and the near days are tried first so
      // the smallest move wins.
      final offsets = <int>[
        for (var step = 1; step <= config.rules.maxConsecutiveShifts; step++)
          ...[step, -step],
      ];
      for (final offset in offsets) {
        final j = index + offset;
        if (j < 0 || j >= dates.length) continue;
        final otherKey = dateKey(dates[j]);
        Slot? other;
        for (final candidate in days[otherKey]!) {
          if (candidate.doctorId == doctor.id && !candidate.pinned) {
            other = candidate;
            break;
          }
        }
        if (other == null) continue;
        final given = other.code;
        // Before hunting a taker: a post above the cover in the run that blocks
        // him is dropped rather than moved. Rule 45 puts the cover above the
        // surplus, so giving up an extra to close a cover post is the order the
        // document asks for, and nothing is left open by it - a surplus post
        // carries no cover.
        final coverOfDay = _coverSlots[otherKey] ?? const <Slot>{};
        if (!coverOfDay.contains(other)) {
          other.doctorId = null;
          worked[otherKey]!.remove(doctor.id);
          need[doctor.id] = (need[doctor.id] ?? 0) + 1;
          _uncountPlacement(otherKey, doctor.id, given);
          if (_restBlock(doctor, date, open.code) == null) {
            _assign(key, doctor.id, open);
            return true;
          }
          other.doctorId = doctor.id;
          worked[otherKey]![doctor.id] = given;
          need[doctor.id] = (need[doctor.id] ?? 0) - 1;
          _countPlacement(otherKey, doctor.id, given);
        }
        for (final taker in config.doctors) {
          if (taker.id == doctor.id) continue;
          if (worked[otherKey]!.containsKey(taker.id)) continue;
          if (!_mayTake(taker, dates[j], given)) continue;
          // The exchange, done with the same two primitives the rest of the
          // engine uses, so the counters move with the placements.
          other.doctorId = null;
          worked[otherKey]!.remove(doctor.id);
          need[doctor.id] = (need[doctor.id] ?? 0) + 1;
          _uncountPlacement(otherKey, doctor.id, given);
          _assign(otherKey, taker.id, other);
          if (_restBlock(doctor, date, open.code) == null) {
            _assign(key, doctor.id, open);
            return true;
          }
          // Undo, in the same order.
          other.doctorId = null;
          worked[otherKey]!.remove(taker.id);
          need[taker.id] = (need[taker.id] ?? 0) + 1;
          _uncountPlacement(otherKey, taker.id, given);
          other.doctorId = doctor.id;
          worked[otherKey]![doctor.id] = given;
          need[doctor.id] = (need[doctor.id] ?? 0) - 1;
          _countPlacement(otherKey, doctor.id, given);
        }
      }
    }
    return false;
  }

  /// The doctors' numbers, recomputed from the table the month actually holds.
  ///
  /// `need` is kept up to date as posts are placed, but it is a cache: one pass
  /// that moves a post without moving the counter leaves a doctor "full" while
  /// the table shows him short, and every later decision that reads the cache
  /// refuses him - the post stays open, `_blockReason` finds nothing wrong with
  /// him, and the audit's two lines disagree about the same month. That is the
  /// shape rules_39 caught: three cover posts open, both doctors short, and no
  /// doctor blocked. So the number every pass reads is read off the table.
  void _syncNeed() {
    final counts = <String, int>{};
    for (final slots in days.values) {
      for (final slot in slots) {
        final id = slot.doctorId;
        if (id == null) continue;
        counts[id] = (counts[id] ?? 0) + 1;
      }
    }
    for (final doctor in config.doctors) {
      // Rule 35: the card's allowance is part of the ceiling every time the
      // need is recomputed, not only at construction - the cover pass resets it
      // here, and a ceiling that forgets the card closes no post.
      need[doctor.id] = doctor.targetShifts +
          (overtimeExtra[doctor.id] ?? 0) -
          (counts[doctor.id] ?? 0);
    }
  }

  /// Why a doctor with a shift still owed cannot take this post, by the rule
  /// that refused him. Null when nothing refuses him - which, on a post the
  /// audit calls open, would itself be the finding.
  String? _blockReason(Doctor doctor, DateTime date, String code) {
    final key = dateKey(date);
    // The number is named here too: a post the fill skipped because the doctor
    // was already at his number is not a post "nobody was available" for.
    if ((need[doctor.id] ?? 0) <= 0) return 'numberMet';
    if (!doctor.allows(code)) return 'allowedCodes';
    if (doctor.unavailableDates.contains(key)) return 'unavailableDates';
    if (_away(doctor.id, key)) return 'leave';
    if (_beforeStart(doctor.id, key)) return 'startDate';
    if (!doctor.worksOn(date.weekday, config.weekendDays)) {
      return doctor.blockedByWeekend(date.weekday, config.weekendDays)
          ? 'worksWeekends'
          : 'allowedWeekdays';
    }
    if (worked[key]?.containsKey(doctor.id) ?? false) return 'alreadyWorking';
    final rest = _restBlock(doctor, date, code);
    if (rest != null) return rest;
    return null;
  }

  /// A post nobody holds while a doctor is short of his number is capacity the
  /// month paid for and left empty (rule 33: the surplus is placed until the
  /// doctors' capacity is used up). The single move in [_closeOne] answers a
  /// doctor who is blocked; this answers the other shape - the only doctors who
  /// could take the post are already at their number, so one of them takes it
  /// and hands his own post to the doctor who is short. Two moves, no total
  /// moved, no cover post opened.
  void _handoverForOpenPosts() {
    _syncNeed();
    for (var pass = 0; pass < 3; pass++) {
      var changed = false;
      for (final date in dates) {
        final key = dateKey(date);
        final cover = _coverSlots[key] ?? const <Slot>{};
        final open = [
          for (final slot in days[key]!)
            if (slot.doctorId == null) slot,
        ]..sort((a, b) {
            final ca = cover.contains(a) ? 0 : 1;
            final cb = cover.contains(b) ? 0 : 1;
            return ca.compareTo(cb);
          });
        for (final slot in open) {
          if (_handoverOne(date, key, slot)) changed = true;
        }
      }
      if (!changed) break;
    }
  }

  bool _handoverOne(DateTime date, String key, Slot open) {
    final owed = [
      for (final doctor in config.doctors)
        if ((need[doctor.id] ?? 0) > 0) doctor
    ];
    if (owed.isEmpty) return false;
    for (final taker in config.doctors) {
      if ((need[taker.id] ?? 0) > 0) continue;
      if (worked[key]!.containsKey(taker.id)) continue;
      if (!_mayTake(taker, date, open.code)) continue;
      for (final other in dates) {
        final otherKey = dateKey(other);
        if (otherKey == key) continue;
        final given = worked[otherKey]?[taker.id];
        if (given == null) continue;
        final slot = _slotFor(otherKey, given, taker.id);
        if (slot == null) continue;
        for (final doctor in owed) {
          if (worked[otherKey]!.containsKey(doctor.id)) continue;
          if (!_mayTake(doctor, other, given)) continue;
          // The taker takes the open post and the doctor who was short takes
          // the one he gave up.
          final keepGiven = given;
          slot.doctorId = null;
          worked[otherKey]!.remove(taker.id);
          need[taker.id] = (need[taker.id] ?? 0) + 1;
          _uncountPlacement(otherKey, taker.id, keepGiven);
          _assign(key, taker.id, open);
          _assign(otherKey, doctor.id, slot);
          final okOpen = _restAllows(taker, date, open.code);
          final okGiven = _restAllows(doctor, other, keepGiven);
          if (okOpen && okGiven) return true;
          // Undo, in the same order.
          slot.doctorId = null;
          worked[otherKey]!.remove(doctor.id);
          need[doctor.id] = (need[doctor.id] ?? 0) + 1;
          _uncountPlacement(otherKey, doctor.id, keepGiven);
          open.doctorId = null;
          worked[key]!.remove(taker.id);
          need[taker.id] = (need[taker.id] ?? 0) + 1;
          _uncountPlacement(key, taker.id, open.code);
          _assign(otherKey, taker.id, slot);
        }
      }
    }
    return false;
  }

  /// Rule 39: days off gather into blocks rather than falling as single days,
  /// and the days off in a row are capped. The cap is reported, never enforced -
  /// the month is not refused for it - but a month that leaves one doctor with a
  /// twelve-day hole while another works through it has not gathered anything.
  ///
  /// The pass reads the finished month and moves one of a doctor's own posts
  /// into the middle of his longest hole, handing the post he gave up to the
  /// colleague who was working there. Two moves, no total moved, no post opened,
  /// and nothing pinned touched. It keeps a move only when the longest run of
  /// days off gets shorter.
  void _spreadDaysOff() {
    final cap = config.rules.maxDaysOffInRow;
    if (cap <= 0 || config.doctors.length < 2) return;
    int longestRun(String doctorId) {
      var run = 0;
      var worst = 0;
      for (final date in dates) {
        final key = dateKey(date);
        final off = !(worked[key]?.containsKey(doctorId) ?? false);
        run = off ? run + 1 : 0;
        if (run > worst) worst = run;
      }
      return worst;
    }

    int worstOfAll() =>
        config.doctors.map((d) => longestRun(d.id)).reduce(math.max);
    final before = worstOfAll();
    var changed = false;
    for (var pass = 0; pass < 8; pass++) {
      var moved = false;
      for (final doctor in config.doctors) {
        if (longestRun(doctor.id) <= cap) continue;
        // The hole to fill: the run of days he does not work, longest first.
        var start = -1;
        var bestStart = -1;
        var bestLength = 0;
        for (var i = 0; i <= dates.length; i++) {
          final off = i < dates.length &&
              !(worked[dateKey(dates[i])]?.containsKey(doctor.id) ?? false);
          if (off && start < 0) start = i;
          if (!off && start >= 0) {
            if (i - start > bestLength) {
              bestLength = i - start;
              bestStart = start;
            }
            start = -1;
          }
        }
        if (bestStart < 0 || bestLength <= cap) continue;
        for (var i = bestStart; i < bestStart + bestLength && !moved; i++) {
          final date = dates[i];
          final key = dateKey(date);
          if (worked[key]!.containsKey(doctor.id)) continue;
          if (!_mayTakeDay(doctor, date)) continue;
          for (final slot in days[key]!) {
            final holder = slot.doctorId;
            if (holder == null || holder == doctor.id || slot.pinned) continue;
            if (!doctor.allows(slot.code)) continue;
            if (!_restAllows(doctor, date, slot.code)) continue;
            final taker = config.doctorById(holder);
            if (taker == null) continue;
            // The post he gives up: one of his own, on a day the taker is free.
            for (final hisDate in dates) {
              final hisKey = dateKey(hisDate);
              final hisCode = worked[hisKey]?[doctor.id];
              if (hisCode == null) continue;
              final hisSlot = _slotFor(hisKey, hisCode, doctor.id);
              if (hisSlot == null) continue;
              if (worked[hisKey]!.containsKey(holder)) continue;
              if (!_mayTake(taker, hisDate, hisCode)) continue;
              if (!_mayTakeDay(doctor, date)) continue;
              // The exchange.
              hisSlot.doctorId = null;
              worked[hisKey]!.remove(doctor.id);
              need[doctor.id] = (need[doctor.id] ?? 0) + 1;
              _uncountPlacement(hisKey, doctor.id, hisCode);
              _assign(hisKey, holder, hisSlot);
              slot.doctorId = null;
              worked[key]!.remove(holder);
              need[holder] = (need[holder] ?? 0) + 1;
              _uncountPlacement(key, holder, slot.code);
              _assign(key, doctor.id, slot);
              final okHere = _restAllows(doctor, date, slot.code);
              final okThere = _restAllows(taker, hisDate, hisCode);
              if (okHere && okThere && longestRun(doctor.id) < bestLength) {
                moved = true;
                break;
              }
              // Undo, in the same order.
              slot.doctorId = null;
              worked[key]!.remove(doctor.id);
              need[doctor.id] = (need[doctor.id] ?? 0) + 1;
              _uncountPlacement(key, doctor.id, slot.code);
              _assign(key, holder, slot);
              hisSlot.doctorId = null;
              worked[hisKey]!.remove(holder);
              need[holder] = (need[holder] ?? 0) + 1;
              _uncountPlacement(hisKey, holder, hisCode);
              _assign(hisKey, doctor.id, hisSlot);
            }
            if (moved) break;
          }
        }
      }
      if (!moved) break;
      changed = true;
    }
    final after = worstOfAll();
    if (changed) {
      notes.add(ReportNote('daysOffSpread', {'before': before, 'after': after}));
    }
  }

  /// Rule 36: "the counts of each code are balanced across doctors within the
  /// window the panel sets", and the weekend days within the same window.
  ///
  /// The fill places a post at a time, and a doctor's share of one code is not
  /// something a day-at-a-time pass can see: two doctors can end level on their
  /// totals and four apart on one code, which is the shape rule 36's second
  /// clause is about. This pass reads the finished table and exchanges two posts
  /// between two doctors on two days - so no total moves and no cover post
  /// opens - and keeps an exchange only when the month's widest spread gets
  /// closer to the window. It is bounded, it is deterministic, and it never
  /// trades one measure's spread for another's beyond the window.
  void _balanceSpread() {
    _syncNeed();
    final tolerance = config.rules.fairnessTolerance;
    // Rule 36's second clause is a different number from its third: "the counts
    // of each code are balanced across doctors within the window the panel
    // sets" is the per-code window, and the weekend/holiday clause is the
    // tolerance. The window was stored, shown and read by nothing; the per-code
    // gates below used the tolerance, so the panel's window changed no build.
    final codeWindow = config.rules.fairnessWindow;
    if (config.doctors.length < 2) return;
    final keys = [for (final date in dates) dateKey(date)];
    final ids = [for (final doctor in config.doctors) doctor.id];
    // A doctor who does not work weekends holds no rest day by rule, so the
    // rest measure is compared over the doctors it applies to - the same set the
    // validator compares.
    final restIds = [
      for (final doctor in config.doctors)
        if (doctor.worksWeekends) doctor.id
    ];

    Map<String, Map<String, int>> counts() {
      final out = <String, Map<String, int>>{
        for (final id in ids) id: <String, int>{},
      };
      for (final key in keys) {
        final onDay = worked[key];
        if (onDay == null) continue;
        final date = dateByKey[key];
        final rest = date != null && _isRestDay(date);
        for (final entry in onDay.entries) {
          final per = out[entry.key];
          if (per == null) continue;
          per[entry.value] = (per[entry.value] ?? 0) + 1;
          if (config.isNightShift(entry.value)) {
            per['#night'] = (per['#night'] ?? 0) + 1;
          }
          if (rest) per['#rest'] = (per['#rest'] ?? 0) + 1;
        }
      }
      return out;
    }

    int spread(Map<String, Map<String, int>> c, String measure, List<String> over) {
      if (over.isEmpty) return 0;
      var high = -1;
      var low = 1 << 30;
      for (final id in over) {
        final value = c[id]?[measure] ?? 0;
        if (value > high) high = value;
        if (value < low) low = value;
      }
      return high < low ? 0 : high - low;
    }

    // Rule 36, as he defined it on 26 December at 15:54: «لكل كود، العدالة
    // تتحسب على الدكاترة المسموح لهم بالكود ده بس» - for each code, fairness is
    // measured over the doctors allowed that code, and over nobody else. A code
    // two of eight doctors may hold can never balance across all eight: the six
    // who may not hold it sit at zero for ever, and the spread is their six.
    // That is the reading that made the rule impossible by design.
    List<String> allowedFor(String code) => [
          for (final doctor in config.doctors)
            if (doctor.allowedCodes.isEmpty || doctor.allowedCodes.contains(code))
              doctor.id,
        ];

    // The share reading, 27 December: what is compared is not a doctor's count
    // of a code but how far that count sits from the share his own number earns
    // him. A doctor on eight shifts cannot hold as many A's as one on eighteen;
    // measured in posts the rule is impossible on a department that has both,
    // and measured against the share it is the same rule applied to the roster
    // he actually has. The tolerance is untouched: it is still one, and it is
    // still a number of posts.
    double shareDeviation(Map<String, Map<String, int>> c, String code,
        List<String> over) {
      if (over.length < 2) return 0;
      final posts = over.fold<int>(0, (a, id) => a + (c[id]?[code] ?? 0));
      final numbers = over.fold<int>(0, (a, id) {
        final doctor = config.doctorById(id);
        return a + (doctor?.targetShifts ?? 0);
      });
      if (numbers == 0) return 0;
      var worst = 0.0;
      for (final id in over) {
        final doctor = config.doctorById(id);
        final expected = posts * ((doctor?.targetShifts ?? 0) / numbers);
        final actual = (c[id]?[code] ?? 0).toDouble();
        final off = (actual - expected).abs();
        if (off > worst) worst = off;
      }
      return worst;
    }

    // The five codes and the two night measures, each as its own number. The
    // pass is not allowed to buy one of them with another: measured on his
    // department's shape, a pass that only minimised the total moved A down to
    // 3.01 and pushed A* up to 3.07 - an improvement in one code paid for by a
    // worse one, which is not fairness. So the pass keeps the whole vector and
    // refuses any exchange that makes any entry worse.
    Map<String, double> codeOffsets(Map<String, Map<String, int>> c) {
      final out = <String, double>{};
      // The free doctors, each code, against the share that doctor's own number
      // earns him over the free doctors who may take that code. His decision of
      // 27 December: the free are compared with the free.
      final free = [
        for (final id in ids)
          if (config.doctorById(id)?.allowedCodes.isEmpty ?? false) id
      ];
      for (final code in config.shiftCodes) {
        final eligible = [
          for (final id in free)
            if (config.doctorById(id)!.allows(code.code)) id
        ];
        out[code.code] =
            eligible.length < 2 ? 0 : shareDeviation(c, code.code, eligible);
      }
      // A restricted doctor is compared with himself: the split of his own
      // shifts over the codes he may take, against the posts available to him.
      for (final id in ids) {
        final doctor = config.doctorById(id);
        if (doctor == null || doctor.allowedCodes.isEmpty) continue;
        final own = [
          for (final code in config.shiftCodes)
            if (doctor.allows(code.code)) code.code
        ];
        if (own.length < 2) continue;
        final ownPosts =
            own.fold<int>(0, (a, code) => a + allowedFor(code)
                .fold<int>(0, (b, other) => b + (c[other]?[code] ?? 0)));
        if (ownPosts == 0) continue;
        final got = own.fold<int>(0, (a, code) => a + (c[id]?[code] ?? 0));
        var worst = 0.0;
        for (final code in own) {
          final posts = allowedFor(code)
              .fold<int>(0, (b, other) => b + (c[other]?[code] ?? 0));
          final expected = got * (posts / ownPosts);
          final actual = (c[id]?[code] ?? 0).toDouble();
          final off = (actual - expected).abs();
          if (off > worst) worst = off;
        }
        out['own:$id'] = worst;
      }
      out['#night'] = spread(c, '#night', ids).toDouble();
      out['#rest'] = spread(c, '#rest', restIds).toDouble();
      return out;
    }

    int violation(Map<String, Map<String, int>> c) {
      var out = 0;
      for (final entry in codeOffsets(c).entries) {
        if (entry.key.startsWith('#')) continue;
        if (entry.value > codeWindow) {
          out += ((entry.value - codeWindow) * 10).ceil();
        }
      }
      final nights = spread(c, '#night', ids) - tolerance;
      if (nights > 0) out += nights;
      final rest = spread(c, '#rest', restIds) - tolerance;
      if (rest > 0) out += rest;
      return out;
    }

    /// The table as it stands, so a walk that is allowed to get worse for a
    /// while can hand over the best table it saw rather than the last one.
    Map<String, List<String?>> snapshotTable() => {
          for (final key in keys)
            key: [for (final slot in days[key]!) slot.doctorId],
        };

    void restoreTable(Map<String, List<String?>> snapshot) {
      for (final key in keys) {
        final slots = days[key]!;
        final want = snapshot[key]!;
        for (var i = 0; i < slots.length; i++) {
          final slot = slots[i];
          if (slot.doctorId == want[i]) continue;
          final leaving = slot.doctorId;
          if (leaving != null) {
            slot.doctorId = null;
            worked[key]!.remove(leaving);
            need[leaving] = (need[leaving] ?? 0) + 1;
            _uncountPlacement(key, leaving, slot.code);
          }
          final entering = want[i];
          if (entering != null) _assign(key, entering, slot);
        }
      }
    }

    /// One exchange of two doctors on two days, through the same primitives the
    /// rest of the engine uses so the counters move with the placements.
    bool applyExchange(String x, String y, String high, String low, String code,
        String other) {
      final slotX = _slotFor(x, code, high);
      final slotY = _slotFor(y, other, low);
      if (slotX == null || slotY == null) return false;
      slotX.doctorId = null;
      worked[x]!.remove(high);
      need[high] = (need[high] ?? 0) + 1;
      _uncountPlacement(x, high, code);
      _assign(x, low, slotX);
      slotY.doctorId = null;
      worked[y]!.remove(low);
      need[low] = (need[low] ?? 0) + 1;
      _uncountPlacement(y, low, other);
      _assign(y, high, slotY);
      final dateX = dateByKey[x];
      final dateY = dateByKey[y];
      final okX =
          dateX != null && _restAllows(config.doctorById(low)!, dateX, code);
      final okY =
          dateY != null && _restAllows(config.doctorById(high)!, dateY, other);
      if (!okX || !okY) {
        slotX.doctorId = null;
        worked[x]!.remove(low);
        need[low] = (need[low] ?? 0) + 1;
        _uncountPlacement(x, low, code);
        _assign(x, high, slotX);
        slotY.doctorId = null;
        worked[y]!.remove(high);
        need[high] = (need[high] ?? 0) + 1;
        _uncountPlacement(y, high, other);
        _assign(y, low, slotY);
        return false;
      }
      return true;
    }

    /// Two doctors on the same day exchange codes. Each keeps one shift and
    /// the day keeps both posts, so no total and no number moves; only which
    /// code a doctor holds changes. The counters move the way [applyExchange]
    /// moves them, because a code can be a night and the other may not be.
    bool applySwapOnOneDay(
        String day, String high, String low, String code, String other) {
      final slotX = _slotFor(day, code, high);
      final slotY = _slotFor(day, other, low);
      if (slotX == null || slotY == null) return false;
      final date = dateByKey[day];
      final highDoctor = config.doctorById(high);
      final lowDoctor = config.doctorById(low);
      if (date == null || highDoctor == null || lowDoctor == null) return false;
      if (!_mayTake(lowDoctor, date, code)) return false;
      if (!_mayTake(highDoctor, date, other)) return false;
      slotX.doctorId = null;
      worked[day]!.remove(high);
      need[high] = (need[high] ?? 0) + 1;
      _uncountPlacement(day, high, code);
      slotY.doctorId = null;
      worked[day]!.remove(low);
      need[low] = (need[low] ?? 0) + 1;
      _uncountPlacement(day, low, other);
      _assign(day, low, slotX);
      _assign(day, high, slotY);
      return true;
    }

    /// The number the rule is judged on is the worst of the five codes, so the
    /// objective is read over the codes only. Night and rest stay in the map as
    /// ceilings - an exchange may not leave them worse than the month arrived
    /// with them - but their raw spread is a count, not a share, and folding it
    /// into the objective would have made the pass optimise the wrong number.
    double codeWorst(Map<String, double> offsets) {
      var worst = 0.0;
      for (final entry in offsets.entries) {
        if (entry.key.startsWith('#')) continue;
        if (entry.value > worst) worst = entry.value;
      }
      return worst;
    }

    double codeSumSq(Map<String, double> offsets) {
      var sum = 0.0;
      for (final entry in offsets.entries) {
        if (entry.key.startsWith('#')) continue;
        sum += entry.value * entry.value;
      }
      return sum;
    }

    /// Lexicographic on (worst deviation, sum of squares): the number the rule
    /// is judged on first, the shape of the rest second.
    bool better(Map<String, double> a, Map<String, double> b) {
      final aMax = codeWorst(a);
      final bMax = codeWorst(b);
      if (aMax < bMax - 1e-9) return true;
      if (aMax > bMax + 1e-9) return false;
      final aSum = codeSumSq(a);
      final bSum = codeSumSq(b);
      return aSum < bSum - 1e-9;
    }

    for (var pass = 0; pass < 200; pass++) {
      final before = counts();
      final floor = violation(before);
      if (floor == 0) return;
      String? bestX;
      String? bestY;
      String? bestHigh;
      String? bestLow;
      var bestCode = '';
      var bestOther = '';
      final nowOffsets = codeOffsets(before);
      // The ceiling for each code is the number the month arrived with. No
      // exchange may leave any code worse than that, so the pass cannot buy one
      // code with another; and the number it drives down is the worst of them,
      // because that is the number the rule is judged on.
      final startOffsets = {...nowOffsets};
      final startWorst = codeWorst(startOffsets);
      var bestMax = codeWorst(nowOffsets);
      var bestSumSq = codeSumSq(nowOffsets);
      for (final shift in config.shiftCodes) {
        final code = shift.code;
        // The search follows the same reading as the verdict: a doctor's count
        // against the share his own number earns him, over the doctors allowed
        // that code. The old search looked for the widest absolute spread over
        // every doctor, which is why changing only the verdict moved nothing -
        // the pass never considered the swap the share reading wants.
        final allowed = allowedFor(code);
        if (allowed.length < 2) continue;
        final posts = allowed.fold<int>(0, (a, id) => a + (before[id]?[code] ?? 0));
        final numbers = allowed.fold<int>(0, (a, id) {
          final doctor = config.doctorById(id);
          return a + (doctor?.targetShifts ?? 0);
        });
        if (numbers == 0) continue;
        double deviation(String id) {
          final doctor = config.doctorById(id);
          final expected = posts * ((doctor?.targetShifts ?? 0) / numbers);
          return (before[id]?[code] ?? 0) - expected;
        }

        final devs = {for (final id in allowed) id: deviation(id)};
        final worst = devs.values.fold<double>(0, (a, b) => math.max(a, b.abs()));
        if (worst <= codeWindow) continue;
        // The three furthest each way, not only the single extreme: on a code
        // whose worst doctor is pinned by his own allowed set, the exchange
        // that helps is the second or third one out, and a pass that only ever
        // looked at the extremes could not reach it.
        final byDev = [...allowed]
          ..sort((a, b) => devs[b]!.compareTo(devs[a]!));
        final highs = byDev.take(math.min(3, byDev.length)).toList();
        final lows = byDev.reversed.take(math.min(3, byDev.length)).toList();
        for (final high in highs) {
          for (final low in lows) {
            if (high == low) continue;
            for (final x in keys) {
              if (worked[x]?[high] != code) continue;
              final slotX = _slotFor(x, code, high);
              if (slotX == null) continue;
              for (final y in keys) {
                final other = worked[y]?[low];
                if (other == null || other == code) continue;
                final slotY = _slotFor(y, other, low);
                if (slotY == null) continue;
                // A same-day exchange: both doctors are already on this day
                // and only swap codes. The two guards below are about a doctor
                // being booked twice, which a same-day swap cannot cause, so
                // they used to refuse the one move that fixes a code share
                // without moving a single total. Measured on the twelve-doctor
                // department: the A/B swap between the two doctors furthest
                // apart had 1139 same-day candidates and every one of them died
                // on `worked[x].containsKey(low)`, which is what left rule 36 at
                // 1.08 against a window of 1.
                if (x != y) {
                  if (worked[x]!.containsKey(low)) continue;
                  if (worked[y]!.containsKey(high)) continue;
                }
                final highDoctor = config.doctorById(high);
                final lowDoctor = config.doctorById(low);
                final dateX = dateByKey[x];
                final dateY = dateByKey[y];
                if (highDoctor == null || lowDoctor == null) continue;
                if (dateX == null || dateY == null) continue;
                if (!_mayTake(lowDoctor, dateX, code)) continue;
                if (!_mayTake(highDoctor, dateY, other)) continue;
                final trial = <String, Map<String, int>>{
                  for (final id in ids) id: {...before[id]!},
                };
                void move(String id, String measure, int by) {
                  trial[id]![measure] = (trial[id]![measure] ?? 0) + by;
                }
                move(high, code, -1);
                move(high, other, 1);
                move(low, code, 1);
                move(low, other, -1);
                if (config.isNightShift(code)) {
                  move(high, '#night', -1);
                  move(low, '#night', 1);
                }
                if (config.isNightShift(other)) {
                  move(high, '#night', 1);
                  move(low, '#night', -1);
                }
                if (_isRestDay(dateX)) {
                  move(high, '#rest', -1);
                  move(low, '#rest', 1);
                }
                if (_isRestDay(dateY)) {
                  move(high, '#rest', 1);
                  move(low, '#rest', -1);
                }
                final trialOffsets = codeOffsets(trial);
                // His ceiling, 27 December: the worst deviation in the state
                // handed over may not be above the worst the month arrived
                // with. A single code may go over its own starting line when
                // the worst comes down - that is minimax, and the stricter
                // reading (no code worse than its own start) is what stalled
                // every move at 1.26.
                if (codeWorst(trialOffsets) > startWorst + 1e-9) continue;
                final trialMax = codeWorst(trialOffsets);
                final trialSumSq = codeSumSq(trialOffsets);
                if (trialMax < bestMax - 1e-9 ||
                    (trialMax <= bestMax + 1e-9 &&
                        trialSumSq < bestSumSq - 1e-9)) {
                  bestMax = trialMax;
                  bestSumSq = trialSumSq;
                  bestX = x;
                  bestY = y;
                  bestHigh = high;
                  bestLow = low;
                  bestCode = code;
                  bestOther = other;
                }
              }
            }
          }
        }
      }
      if (bestX == null ||
          bestY == null ||
          bestHigh == null ||
          bestLow == null) {
        // A rotation of three, 27 December. A pair exchange needs two doctors
        // who are each allowed what the other holds, and on his department that
        // is where it stops: the doctor on eight shifts is on A and A* only, so
        // the A he is over on can only leave him for another A or A*, and the
        // doctor on B, B*, C cannot take it at all. Three doctors break that:
        // one gives the over-held code down the line, the next passes on a code
        // the first cannot hold, and the last hands back a code the first can.
        // Nothing here relaxes the rule: the same ceiling and the same minimax
        // objective decide whether the rotation is taken.
        String? rotX;
        String? rotY;
        String? rotZ;
        String? rotH;
        String? rotL;
        String? rotM;
        var rotCode = '';
        var rotO1 = '';
        var rotO2 = '';
        for (final shift in config.shiftCodes) {
          if (rotX != null) break;
          final code = shift.code;
          final allowed = allowedFor(code);
          if (allowed.length < 2) continue;
          final posts =
              allowed.fold<int>(0, (a, id) => a + (before[id]?[code] ?? 0));
          final numbers = allowed.fold<int>(0, (a, id) {
            final doctor = config.doctorById(id);
            return a + (doctor?.targetShifts ?? 0);
          });
          if (numbers == 0) continue;
          double dev(String id) {
            final doctor = config.doctorById(id);
            final expected = posts * ((doctor?.targetShifts ?? 0) / numbers);
            return (before[id]?[code] ?? 0) - expected;
          }

          final order = [...allowed]..sort((a, b) => dev(b).compareTo(dev(a)));
          final worst = dev(order.first).abs();
          if (worst <= codeWindow) continue;
          final highs = order.take(math.min(2, order.length)).toList();
          for (final high in highs) {
            if (rotX != null) break;
            final highShifts = [
              for (final x in keys)
                if (worked[x]?[high] == code) x
            ];
            if (highShifts.isEmpty) continue;
            for (final low in allowed) {
              if (rotX != null) break;
              if (low == high) continue;
              if (dev(low) >= dev(high) - 1e-9) continue;
              for (final mid in ids) {
                if (rotX != null) break;
                if (mid == high || mid == low) continue;
                for (final y in keys) {
                  if (rotX != null) break;
                  final o1 = worked[y]?[low];
                  if (o1 == null || o1 == code) continue;
                  if (!_mayTake(config.doctorById(mid)!, dateByKey[y]!, o1)) {
                    continue;
                  }
                  if (worked[y]!.containsKey(mid)) continue;
                  for (final z in keys) {
                    if (rotX != null) break;
                    final o2 = worked[z]?[mid];
                    if (o2 == null || o2 == o1 || o2 == code) continue;
                    if (!_mayTake(config.doctorById(high)!, dateByKey[z]!, o2)) {
                      continue;
                    }
                    if (worked[z]!.containsKey(high)) continue;
                    for (final x in highShifts) {
                      if (x == y || x == z || y == z) continue;
                      if (!_mayTake(
                          config.doctorById(low)!, dateByKey[x]!, code)) {
                        continue;
                      }
                      if (worked[x]!.containsKey(low)) continue;
                      final trial = <String, Map<String, int>>{
                        for (final id in ids) id: {...before[id]!},
                      };
                      void move(String id, String measure, int by) {
                        trial[id]![measure] = (trial[id]![measure] ?? 0) + by;
                      }

                      void relocate(String id, String from, String to,
                          String fromKey, String toKey) {
                        move(id, from, -1);
                        move(id, to, 1);
                        if (config.isNightShift(from)) move(id, '#night', -1);
                        if (config.isNightShift(to)) move(id, '#night', 1);
                        final fromDate = dateByKey[fromKey];
                        final toDate = dateByKey[toKey];
                        if (fromDate != null && _isRestDay(fromDate)) {
                          move(id, '#rest', -1);
                        }
                        if (toDate != null && _isRestDay(toDate)) {
                          move(id, '#rest', 1);
                        }
                      }

                      // high gives the over-held code away and takes o2;
                      // low takes it and passes o1 on; mid takes o1 and
                      // hands o2 back. Each of the three gives one shift and
                      // takes one, so the counts stay where they were.
                      relocate(high, code, o2, x, z);
                      relocate(low, o1, code, y, x);
                      relocate(mid, o2, o1, z, y);
                      final trialOffsets = codeOffsets(trial);
                      if (codeWorst(trialOffsets) > startWorst + 1e-9) continue;
                      final trialMax = codeWorst(trialOffsets);
                      final trialSumSq = codeSumSq(trialOffsets);
                      if (trialMax < bestMax - 1e-9 ||
                          (trialMax <= bestMax + 1e-9 &&
                              trialSumSq < bestSumSq - 1e-9)) {
                        bestMax = trialMax;
                        bestSumSq = trialSumSq;
                        rotX = x;
                        rotY = y;
                        rotZ = z;
                        rotH = high;
                        rotL = low;
                        rotM = mid;
                        rotCode = code;
                        rotO1 = o1;
                        rotO2 = o2;
                      }
                    }
                  }
                }
              }
            }
          }
        }
        if (rotX == null ||
            rotY == null ||
            rotZ == null ||
            rotH == null ||
            rotL == null ||
            rotM == null) {
          // The tabu walk, 27 December. Both the strict pass and the rotation
          // stop at the first point where no single move lowers the worst
          // deviation. His ceiling is on the state handed over, not on every
          // step, so the walk is allowed to accept a move that is worse for a
          // while: it remembers the best table it has seen and hands that one
          // over, and it refuses to move the same two doctors again for a few
          // steps so it does not walk in a circle. The budget is his: sixty
          // steps and five seconds, and the step count is reported.
          final walk = Stopwatch()..start();
          var bestTable = snapshotTable();
          var bestSeenMax = bestMax;
          var bestSeenSumSq = bestSumSq;
          var steps = 0;
          var admissible = 0;
          final tabuUntil = <String, int>{};
          // The deadline the search gave this attempt, and never more than the
          // walk's own ceiling.
          final capMs = innerWalkCapMs(searchDeadline);
          if (capMs <= 0) break;
          for (var step = 0; step < 300; step++) {
            if (walk.elapsedMilliseconds > capMs) break;
            final now = counts();
            Map<String, double>? pickOffsets;
            String? px;
            String? py;
            String? ph;
            String? pl;
            var pcode = '';
            var pother = '';
            for (final shift in config.shiftCodes) {
              final code = shift.code;
              final allowed = allowedFor(code);
              if (allowed.length < 2) continue;
              final posts =
                  allowed.fold<int>(0, (a, id) => a + (now[id]?[code] ?? 0));
              final numbers = allowed.fold<int>(0, (a, id) {
                final doctor = config.doctorById(id);
                return a + (doctor?.targetShifts ?? 0);
              });
              if (numbers == 0) continue;
              double dev(String id) {
                final doctor = config.doctorById(id);
                final expected = posts * ((doctor?.targetShifts ?? 0) / numbers);
                return (now[id]?[code] ?? 0) - expected;
              }

              final worstNow = allowed.fold<double>(
                  0, (a, id) => math.max(a, dev(id).abs()));
              if (worstNow <= codeWindow) continue;
              final order = [...allowed]
                ..sort((a, b) => dev(b).compareTo(dev(a)));
              final highs = order.take(math.min(2, order.length)).toList();
              final lows =
                  order.reversed.take(math.min(2, order.length)).toList();
              for (final high in highs) {
                for (final low in lows) {
                  if (high == low) continue;
                  if ((tabuUntil[high] ?? -1) > step) continue;
                  if ((tabuUntil[low] ?? -1) > step) continue;
                  for (final x in keys) {
                    if (worked[x]?[high] != code) continue;
                    if (_slotFor(x, code, high) == null) continue;
                    for (final y in keys) {
                      final other = worked[y]?[low];
                      if (other == null || other == code) continue;
                      if (_slotFor(y, other, low) == null) continue;
                      if (worked[x]!.containsKey(low)) continue;
                      if (worked[y]!.containsKey(high)) continue;
                      if (!_mayTake(
                          config.doctorById(low)!, dateByKey[x]!, code)) {
                        continue;
                      }
                      if (!_mayTake(
                          config.doctorById(high)!, dateByKey[y]!, other)) {
                        continue;
                      }
                      final trial = <String, Map<String, int>>{
                        for (final id in ids) id: {...now[id]!},
                      };
                      void move(String id, String measure, int by) {
                        trial[id]![measure] = (trial[id]![measure] ?? 0) + by;
                      }

                      move(high, code, -1);
                      move(high, other, 1);
                      move(low, code, 1);
                      move(low, other, -1);
                      if (config.isNightShift(code)) {
                        move(high, '#night', -1);
                        move(low, '#night', 1);
                      }
                      if (config.isNightShift(other)) {
                        move(high, '#night', 1);
                        move(low, '#night', -1);
                      }
                      final restX = dateByKey[x];
                      final restY = dateByKey[y];
                      if (restX != null && _isRestDay(restX)) {
                        move(high, '#rest', -1);
                        move(low, '#rest', 1);
                      }
                      if (restY != null && _isRestDay(restY)) {
                        move(high, '#rest', 1);
                        move(low, '#rest', -1);
                      }
                      final trialOffsets = codeOffsets(trial);
                      if (codeWorst(trialOffsets) > startWorst + 1e-9) continue;
                      admissible++;
                      if (pickOffsets != null &&
                          !better(trialOffsets, pickOffsets)) {
                        continue;
                      }
                      pickOffsets = trialOffsets;
                      px = x;
                      py = y;
                      ph = high;
                      pl = low;
                      pcode = code;
                      pother = other;
                    }
                  }
                }
              }
            }
            if (pickOffsets == null) break;
            if (!applyExchange(px!, py!, ph!, pl!, pcode, pother)) break;
            steps++;
            tabuUntil[ph!] = step + 7;
            tabuUntil[pl!] = step + 7;
            final after = codeOffsets(counts());
            final afterMax = codeWorst(after);
            final afterSumSq = codeSumSq(after);
            if (afterMax < bestSeenMax - 1e-9 ||
                (afterMax <= bestSeenMax + 1e-9 &&
                    afterSumSq < bestSeenSumSq - 1e-9)) {
              bestSeenMax = afterMax;
              bestSeenSumSq = afterSumSq;
              bestTable = snapshotTable();
            }
          }
          restoreTable(bestTable);
          if (traceSearch) {
            // ignore: avoid_print
            print('TABU steps=$steps admissible=$admissible '
                'worst=${bestSeenMax.toStringAsFixed(2)}');
          }
          return;
        }
        final slotX = _slotFor(rotX, rotCode, rotH);
        final slotY = _slotFor(rotY, rotO1, rotL);
        final slotZ = _slotFor(rotZ, rotO2, rotM);
        if (slotX == null || slotY == null || slotZ == null) return;
        // Clear all three before placing any, so no doctor is booked twice
        // while the rotation is half done.
        void release(String key, String doctor, String code) {
          final slot = _slotFor(key, code, doctor);
          slot?.doctorId = null;
          worked[key]!.remove(doctor);
          need[doctor] = (need[doctor] ?? 0) + 1;
          _uncountPlacement(key, doctor, code);
        }

        release(rotX, rotH, rotCode);
        release(rotY, rotL, rotO1);
        release(rotZ, rotM, rotO2);
        _assign(rotX, rotL, slotX);
        _assign(rotY, rotM, slotY);
        _assign(rotZ, rotH, slotZ);
        final okX =
            _restAllows(config.doctorById(rotL)!, dateByKey[rotX]!, rotCode);
        final okY =
            _restAllows(config.doctorById(rotM)!, dateByKey[rotY]!, rotO1);
        final okZ =
            _restAllows(config.doctorById(rotH)!, dateByKey[rotZ]!, rotO2);
        if (!okX || !okY || !okZ) {
          // Undo, back the way it came.
          release(rotX, rotL, rotCode);
          release(rotY, rotM, rotO1);
          release(rotZ, rotH, rotO2);
          _assign(rotX, rotH, slotX);
          _assign(rotY, rotL, slotY);
          _assign(rotZ, rotM, slotZ);
          return;
        }
        continue;
      }
      final swapped = bestX == bestY
          ? applySwapOnOneDay(
              bestX!, bestHigh!, bestLow!, bestCode, bestOther)
          : applyExchange(
              bestX!, bestY!, bestHigh!, bestLow!, bestCode, bestOther);
      if (!swapped) return;
    }

    // One last look, on the finished table: every same-day exchange of two
    // codes between two doctors, tried once, best one taken if it lowers the
    // worst. Measured on March 2027 before this block existed: the pass reported
    // "no improving move" over its 3x3 shortlist, and a single swap it never
    // tried - d6 A<->C d2 on 2027-03-03 - takes the month from 1.92 to 1.08.
    // The shortlist is why; this is the sweep that does not depend on it. It
    // runs once and does not repeat, so it cannot grow into a search.
    _sweepOneSwap();
  }

  /// Every single same-day swap, once. The cheapest complete look at the
  /// finished month: an exchange of two doctors' codes on one day moves two
  /// counts each way, so it can lower the worst code without touching a number.
  ///
  /// It is NOT a proof of optimality and nothing may claim it is: a month can
  /// need two swaps that only help together, and this looks one deep.
  void _sweepOneSwap() {
    final ids = [for (final doctor in config.doctors) doctor.id];
    if (ids.length < 2) return;
    final before = <String, Map<String, int>>{for (final id in ids) id: {}};
    for (final entry in days.entries) {
      for (final slot in entry.value) {
        final who = slot.doctorId;
        if (who == null) continue;
        before[who]![slot.code] = (before[who]![slot.code] ?? 0) + 1;
      }
    }
    double worstOf(Map<String, Map<String, int>> counts) {
      var worst = 0.0;
      for (final shift in config.shiftCodes) {
        final code = shift.code;
        final over = [
          for (final doctor in config.doctors)
            if (doctor.allowedCodes.isEmpty || doctor.allowedCodes.contains(code))
              doctor.id
        ];
        if (over.length < 2) continue;
        final deviation = _shareDeviationOf(counts, code, over);
        if (deviation > worst) worst = deviation;
      }
      return worst;
    }

    final start = worstOf(before);
    var bestWorst = start;
    String? bestKey;
    var bestA = '';
    var bestB = '';
    for (final entry in days.entries) {
      final slots = entry.value;
      for (var i = 0; i < slots.length; i++) {
        for (var j = i + 1; j < slots.length; j++) {
          final first = slots[i];
          final second = slots[j];
          final x = first.doctorId;
          final y = second.doctorId;
          if (x == null || y == null || x == y || first.code == second.code) {
            continue;
          }
          final date = dateByKey[entry.key];
          if (date == null) continue;
          if (!_mayTake(config.doctorById(y)!, date, first.code)) continue;
          if (!_mayTake(config.doctorById(x)!, date, second.code)) continue;
          final trial = <String, Map<String, int>>{
            for (final id in ids) id: {...before[id]!},
          };
          trial[x]![first.code] = trial[x]![first.code]! - 1;
          trial[x]![second.code] = (trial[x]![second.code] ?? 0) + 1;
          trial[y]![second.code] = trial[y]![second.code]! - 1;
          trial[y]![first.code] = (trial[y]![first.code] ?? 0) + 1;
          final worst = worstOf(trial);
          if (worst < bestWorst - 1e-9) {
            bestWorst = worst;
            bestKey = entry.key;
            bestA = x;
            bestB = y;
          }
        }
      }
    }
    if (bestKey == null) return;
    final slots = days[bestKey]!;
    final first = slots.firstWhere((slot) => slot.doctorId == bestA);
    final second = slots.firstWhere((slot) => slot.doctorId == bestB);
    // The counters move with the codes: a night or a rest day changes hands.
    _uncountPlacement(bestKey, bestA, first.code);
    _uncountPlacement(bestKey, bestB, second.code);
    first.doctorId = bestB;
    second.doctorId = bestA;
    worked[bestKey]![bestB] = first.code;
    worked[bestKey]![bestA] = second.code;
    _countPlacement(bestKey, bestB, first.code);
    _countPlacement(bestKey, bestA, second.code);
  }

  /// The share reading of one code, the same arithmetic the fairness pass uses:
  /// what a doctor's own number earns him against what he holds.
  double _shareDeviationOf(
      Map<String, Map<String, int>> counts, String code, List<String> over) {
    final posts = over.fold<int>(0, (a, id) => a + (counts[id]?[code] ?? 0));
    final numbers = over.fold<int>(0, (a, id) {
      final doctor = config.doctorById(id);
      return a + (doctor?.targetShifts ?? 0);
    });
    if (numbers == 0) return 0;
    var worst = 0.0;
    for (final id in over) {
      final doctor = config.doctorById(id);
      final expected = posts * ((doctor?.targetShifts ?? 0) / numbers);
      final off = ((counts[id]?[code] ?? 0) - expected).abs();
      if (off > worst) worst = off;
    }
    return worst;
  }

  /// Rule 36's third clause in his words of 24 November and 19 December:
  /// "weekend and holiday days are spread so that no doctor is more than
  /// fairness_tolerance ahead of another". The count is the days a doctor
  /// WORKS that are a weekend day or a holiday - not the rest days he holds,
  /// which is what [_balanceSpread] balances. On the test fixture the two
  /// disagree: every rest count came out level while one doctor held two
  /// weekend days against five, a spread of three against a tolerance of one,
  /// and the pass above had no measure that could see it.
  ///
  /// The move is the plain one: a weekend day the over-held doctor works and a
  /// weekday the under-held doctor works are exchanged, which moves one weekend
  /// day from one to the other and leaves every total where it was. Both posts
  /// are released before either is placed, so no doctor is booked twice while
  /// the exchange is half done, and the rest rule is asked before it is kept.
  /// Rule 36's first clause when the cover cannot carry the numbers.
  ///
  /// The doctors' numbers can ask for more shifts than the cover has posts - six
  /// doctors owed 18 against a cover of 62 - and the fill then fills some to
  /// their number and leaves others short. Nothing used to look at that: the
  /// month came out 12, 11, 9, 12, 9, 9, a spread of three, while 62 posts over
  /// six doctors is ten or eleven each - a spread of one. The per-code pass and
  /// the weekend pass each balance their own measure and neither balances the
  /// count of shifts a doctor actually works.
  ///
  /// This pass moves a shift from the doctor with the most to the doctor with
  /// the least, on a day the second is free, may take that code, and where the
  /// rest rules allow it. The post does not move: the cover is untouched. When
  /// no such move exists it stops, and the month reports the spread it has -
  /// the constraint that stopped it is what rule 51's sentence is for.
  void _balanceTotals() {
    final tolerance = config.rules.fairnessTolerance;
    final ids = [for (final doctor in config.doctors) doctor.id];
    if (ids.length < 2) return;
    final keys = [for (final date in dates) dateKey(date)];

    int held(String id) {
      var n = 0;
      for (final key in keys) {
        if (worked[key]?[id] != null) n++;
      }
      return n;
    }

    for (var step = 0; step < 400; step++) {
      final counts = <String, int>{for (final id in ids) id: held(id)};
      final order = [...ids]..sort((a, b) => counts[b]!.compareTo(counts[a]!));
      final high = order.first;
      final low = order.last;
      if (counts[high]! - counts[low]! <= tolerance) return;
      final lowDoctor = config.doctorById(low);
      if (lowDoctor == null) return;
      var moved = false;
      for (final key in keys) {
        if (moved) break;
        final code = worked[key]?[high];
        if (code == null) continue;
        if (!lowDoctor.allows(code)) continue;
        if (worked[key]?[low] != null) continue;
        final date = dateByKey[key];
        if (date == null) continue;
        // The day is not his to work: fairness never moves a post onto a day
        // he is away, before his start, or a weekend he does not work.
        if (!_mayTakeDay(lowDoctor, date)) continue;
        final slot = _slotFor(key, code, high);
        if (slot == null) continue;
        if (_restBlock(lowDoctor, date, code) != null) continue;
        slot.doctorId = low;
        worked[key]![low] = code;
        worked[key]!.remove(high);
        moved = true;
      }
      if (!moved) return;
    }
  }

  void _balanceWeekendAndHolidayDays() {
    final tolerance = config.rules.fairnessTolerance;
    final ids = [for (final doctor in config.doctors) doctor.id];
    if (ids.length < 2) return;
    final keys = [for (final date in dates) dateKey(date)];

    bool offDay(String key) {
      final date = dateByKey[key];
      if (date == null) return false;
      return config.weekendDays.contains(date.weekday) ||
          config.holidays.contains(key);
    }

    int held(String id) {
      var n = 0;
      for (final key in keys) {
        if (!offDay(key)) continue;
        if (worked[key]?[id] != null) n++;
      }
      return n;
    }

    for (var step = 0; step < 400; step++) {
      final counts = <String, int>{for (final id in ids) id: held(id)};
      final order = [...ids]..sort((a, b) => counts[b]!.compareTo(counts[a]!));
      final high = order.first;
      final low = order.last;
      if (counts[high]! - counts[low]! <= tolerance) return;
      var moved = false;
      for (final x in keys) {
        if (moved) break;
        if (!offDay(x)) continue;
        final code = worked[x]?[high];
        if (code == null) continue;
        final slotX = _slotFor(x, code, high);
        if (slotX == null) continue;
        for (final y in keys) {
          if (offDay(y)) continue;
          final other = worked[y]?[low];
          if (other == null) continue;
          final slotY = _slotFor(y, other, low);
          if (slotY == null) continue;
          if (worked[x]!.containsKey(low)) continue;
          if (worked[y]!.containsKey(high)) continue;
          final highDoctor = config.doctorById(high);
          final lowDoctor = config.doctorById(low);
          final dateX = dateByKey[x];
          final dateY = dateByKey[y];
          if (highDoctor == null || lowDoctor == null) continue;
          if (dateX == null || dateY == null) continue;
          if (!_mayTake(lowDoctor, dateX, code)) continue;
          if (!_mayTake(highDoctor, dateY, other)) continue;

          void release(String key, String doctor, String held, Slot slot) {
            slot.doctorId = null;
            worked[key]!.remove(doctor);
            need[doctor] = (need[doctor] ?? 0) + 1;
            _uncountPlacement(key, doctor, held);
          }

          release(x, high, code, slotX);
          release(y, low, other, slotY);
          _assign(x, low, slotX);
          _assign(y, high, slotY);
          if (!_restAllows(lowDoctor, dateX, code) ||
              !_restAllows(highDoctor, dateY, other)) {
            // Back the way it came: a weekend balance is not worth a rest rule.
            release(x, low, code, slotX);
            release(y, high, other, slotY);
            _assign(x, high, slotX);
            _assign(y, low, slotY);
            continue;
          }
          moved = true;
          break;
        }
      }
      if (!moved) return;
    }
  }

  /// The slot on a day holding [code] for [doctorId], when it is his and not
  /// pinned: the one unit the spread pass is allowed to move.
  Slot? _slotFor(String key, String code, String doctorId) {
    for (final slot in days[key] ?? const <Slot>[]) {
      if (slot.code != code) continue;
      if (slot.doctorId != doctorId) continue;
      if (slot.pinned) return null;
      return slot;
    }
    return null;
  }

  /// Reads the table it just built and says what is missing, by name: the day,
  /// the code, and the doctors who could have taken it. It changes nothing.
  void _audit() {
    _syncNeed();
    for (final date in dates) {
      final key = dateKey(date);
      final cover = _coverSlots[key] ?? const <Slot>{};
      for (final slot in cover) {
        if (slot.doctorId != null) continue;
        final could = _candidates(date, slot.code);
        // Rule 45 and 58: a number that does not close has to say what stopped
        // it, and by which rule - not just that nobody was available. Every
        // doctor who still owes a shift is asked here, and the first rule that
        // refused him is recorded with his name.
        final blocked = <String, String>{};
        for (final doctor in config.doctors) {
          if ((need[doctor.id] ?? 0) <= 0) continue;
          final reason = _blockReason(doctor, date, slot.code);
          if (reason != null) blocked[doctor.id] = reason;
        }
        auditOpen.add(OpenCoverPost(
          date: key,
          code: slot.code,
          couldTake: could,
          blocked: blocked,
        ));
      }
    }
    // The other half of the same truth: a doctor with capacity left, and the
    // posts he could have taken and did not. Reported, never acted on.
    for (final doctor in config.doctors) {
      final left = need[doctor.id] ?? 0;
      if (left <= 0) continue;
      final could = <String>[];
      for (final date in dates) {
        final key = dateKey(date);
        final cover = _coverSlots[key] ?? const <Slot>{};
        if (worked[key]?.containsKey(doctor.id) ?? false) continue;
        for (final slot in days[key]!) {
          if (slot.doctorId != null) continue;
          if (!cover.contains(slot) && !_coverWhole(key)) continue;
          if (!_mayTake(doctor, date, slot.code)) continue;
          could.add('$key|${slot.code}');
        }
      }
      auditUnspent.add(UnspentCapacity(
        doctorId: doctor.id,
        left: left,
        couldTake: could,
      ));
    }
  }

  /// Rules 43 and 44: the family switches in the month as it stands, counted
  /// the way `stageValues` counts them. Recorded after each pass so a switch
  /// can be attributed to the pass that made it - a test that counts a switch
  /// must be able to say where the switch came from, and until now nothing
  /// could.
  int _switchCount() {
    var switches = 0;
    for (final doctor in config.doctors) {
      String? last;
      for (final date in dates) {
        final code = worked[dateKey(date)]?[doctor.id];
        if (code == null) continue;
        final family = familyOf(config, code);
        if (last != null && family != null) {
          final lastFamily = familyOf(config, last);
          if (lastFamily != null && lastFamily != family) switches++;
        }
        last = code;
      }
    }
    return switches;
  }

  /// Rule 44: switches after each pass, in the order the passes run.
  final Map<String, int> switchTrace = {};

  /// Rule 44 diagnosis: why the gathering pass refused the candidates it
  /// looked at, one count per clause, plus how many it considered and how many
  /// it accepted.
  ///
  /// It exists because a pass that accepts nothing is indistinguishable, from
  /// the outside, from a pass with nothing to accept - and those are different
  /// findings with different fixes. Every key is seeded at zero so the line
  /// prints in full whether or not anything was refused: a tally that only
  /// appears when something fails cannot tell "no candidates" from "no
  /// rejections". Nothing reads it but the probe, and it changes no behaviour.
  final Map<String, int> gatherTrace = {
    'considered': 0,
    'accepted': 0,
    'sameCode': 0,
    'partnerBusy': 0,
    'notAllowed': 0,
    'preference': 0,
    'dayNotHis': 0,
    'rest': 0,
    'rises': 0,
    'opening': 0,
    'vector': 0,
    'breach': 0,
    'blockUnpaired': 0,
    'blockAccepted': 0,
  };

  /// One refusal, attributed to the clause that made it.
  void _refused(String clause) {
    gatherTrace[clause] = (gatherTrace[clause] ?? 0) + 1;
  }

  /// Rule 44 diagnosis: every candidate score's components, recorded when
  /// [RosterEngine.traceScores] is on. Nothing reads it but the probe.
  final List<String> scoreTrace = [];
  final bool traceScores;

  /// See [RosterEngine.traceGather]. Nothing reads it but the probe.
  final bool traceGather;

  /// One line per block candidate, in the order they were tried.
  final List<String> gatherBlockTrace = [];

  /// The month-level hard-rule check, handed in by [RosterEngine] because
  /// `validate` is a method of the engine and this class is the month being
  /// built. Required, not optional, on purpose: gathering refuses a swap that
  /// would add a breach, so an attempt built without the check would gather
  /// with that gate silently missing - a skip with no invariant, which is the
  /// defect this pass exists to fix elsewhere in the engine.
  final List<String> Function(_Attempt month) monthBreaches;

  void _placePins() {
    for (final doctor in config.doctors) {
      for (final pin in doctor.pins) {
        final slots = days[pin.date];
        if (slots == null) continue;
        if (worked[pin.date]!.containsKey(doctor.id)) continue;
        // Rule 25: a doctor on leave does not work, and a pin does not outrank
        // leave. The pin is dropped and named in the report rather than placed
        // and found later - rule 45 puts leave above the rest of the hard set,
        // and above anything the department pinned by hand.
        final pinDate = dateByKey[pin.date];
        final onLeave = doctor.unavailableDates.contains(pin.date) ||
            _away(doctor.id, pin.date) ||
            _beforeStart(doctor.id, pin.date) ||
            (pinDate != null &&
                !doctor.worksOn(pinDate.weekday, config.weekendDays));
        if (onLeave) {
          notes.add(ReportNote('pinDropped', {
            'doctor': doctor.id,
            'date': pin.date,
            'code': pin.code,
            'reason': 'the day is not his to work (rule 25)',
          }));
          continue;
        }
        final open = slots.where((s) => s.code == pin.code && s.doctorId == null);
        if (open.isNotEmpty) {
          // The slot is REPLACED with a pinned one, not filled: `Slot.pinned`
          // is final, and a pin that left the flag false was a post every later
          // pass was free to move. Measured 28 December 2026: doc-a pinned to
          // 2, 3 and 4 February against a number of one worked three shifts, and
          // 4 February ended up held by doc-b - the pin was moved by a later
          // pass and nothing said so.
          open.first
            ..doctorId = doctor.id
            ..pinned = true;
          worked[pin.date]![doctor.id] = pin.code;
          _countPlacement(pin.date, doctor.id, pin.code);
        } else {
          // Two doctors pinned to the same day and code, where the cover asks
          // for one post: the second pin is a real shift for that doctor and is
          // added, and the collision is stated with both names so the head
          // decides it - one pin may not quietly take the other's place.
          final clash = slots
              .where((s) => s.code == pin.code && s.pinned && s.doctorId != null)
              .map((s) => s.doctorId!)
              .toList();
          if (clash.isNotEmpty) {
            notes.add(ReportNote('pinConflict', {
              'date': pin.date,
              'code': pin.code,
              'doctors': [...clash, doctor.id],
              'reason': 'two pins on one post; the head decides',
            }));
          }
          // The department pinned a shift the weekday does not ask for. It is
          // still a real shift for that doctor, so it is added, not dropped.
          final added =
              Slot(code: pin.code, doctorId: doctor.id, pinned: true);
          slots.add(added);
          map.recordPost(pin.date, pin.code,
              layer: MapLayer.pinned, slot: added);
          worked[pin.date]![doctor.id] = pin.code;
          _countPlacement(pin.date, doctor.id, pin.code);
        }
        need[doctor.id] = (need[doctor.id] ?? 0) - 1;
      }
    }
    // Rule 33 stage 0: a pin is the doctor's commitment, not a capacity number,
    // so it is placed whatever his number says - and a pin that takes him above
    // it is stated in his name, with the day, the code and the difference. It
    // is not overtime: overtime is capacity the department offered, and this is
    // the head's own hand putting him on the post.
    for (final doctor in config.doctors) {
      final pinned = [
        for (final date in dates)
          for (final slot in days[dateKey(date)]!)
            if (slot.pinned && slot.doctorId == doctor.id)
              [dateKey(date), slot.code]
      ];
      if (pinned.length <= doctor.targetShifts) continue;
      for (var i = doctor.targetShifts; i < pinned.length; i++) {
        notes.add(ReportNote('pinAboveNumber', {
          'doctor': doctor.id,
          'date': pinned[i][0],
          'code': pinned[i][1],
          'over': i + 1 - doctor.targetShifts,
          'target': doctor.targetShifts,
          'carriedBy': 'the head',
        }));
      }
    }
  }

  void _fillDays() {
    final walk = switch (order) {
      1 => dates.reversed.toList(),
      2 => dates.toList()
        ..sort((a, b) {
          final byPosts =
              days[dateKey(a)]!.length.compareTo(days[dateKey(b)]!.length);
          return byPosts != 0 ? byPosts : a.compareTo(b);
        }),
      _ => dates.toList(),
    };
    for (final date in walk) {
      final key = dateKey(date);
      final slots = days[key]!;
      // The candidates are worked out once per code for this day: asking again
      // for every post of the same code was the other half of the cost.
      final byCode = <String, List<String>>{};
      List<String> candidatesFor(String code) =>
          byCode[code] ??= _candidates(date, code);
      // Hardest posts first: the ones fewest doctors can take.
      final open = slots.where((s) => s.doctorId == null).toList()
        ..sort((a, b) => candidatesFor(a.code)
            .length
            .compareTo(candidatesFor(b.code).length));
      for (final slot in open) {
        final candidates = candidatesFor(slot.code);
        if (candidates.isEmpty) continue;
        // Rule 68 item 3: on a cover post a joiner takes it before anyone else,
        // within his own number. On a surplus post he takes his turn with
        // everyone else, because the surplus is not what he came for.
        final isCover = _coverSlots[key]?.contains(slot) ?? false;
        final joiners =
            isCover ? candidates.where(_isJoiner).toList() : const <String>[];
        final pool = joiners.isNotEmpty ? joiners : candidates;
        // Rule 44 diagnosis: the pool the post was decided from, before any
        // score ran. A doctor missing here was never offered the post, and no
        // weight can fix that - it is a filter, not a preference.
        if (traceScores && (dateIndex[key] ?? -1) <= 1) {
          scoreTrace.add('CAND d$key ${slot.code} cover=$isCover '
              'all=${candidates.join(",")} pool=${pool.join(",")}');
        }
        // The choice, in three keys and in this order: what the month says
        // (terms), then what the placement costs this doctor in family switches
        // (rule 44's gathering, inside the choice and not as a repair after it),
        // and only then the draw. Two candidates the terms cannot separate are
        // separated by whether the placement creates a switch - the previous day
        // is the one thing the draw could never see. This is the line that made
        // a month meet every number and still scatter: the draw used to be part
        // of the score, so it decided family, and no repair pass could undo it
        // because the switch was already in the month.
        String? bestId;
        var bestTerms = double.negativeInfinity;
        var bestSwitch = 1 << 30;
        var bestDraw = double.negativeInfinity;
        for (final id in pool) {
          final parts = _scoreParts(date, id, slot.code);
          final switchCost = _switchDelta(id, key, slot.code);
          var better = false;
          if (bestId == null || parts.terms > bestTerms) {
            better = true;
          } else if (parts.terms == bestTerms) {
            if (switchCost < bestSwitch) {
              better = true;
            } else if (switchCost == bestSwitch && parts.draw > bestDraw) {
              better = true;
            }
          }
          if (better) {
            bestTerms = parts.terms;
            bestSwitch = switchCost;
            bestDraw = parts.draw;
            bestId = id;
          }
        }
        if (bestId != null) {
          _assign(key, bestId, slot);
          // The day changed under the cache: a doctor who just took a post may
          // not take another the same day, so the candidates are asked again.
          byCode.clear();
        }
      }
    }
  }

  /// Rule 68 item 3: a doctor whose contract starts inside this month. He covers
  /// the open shifts first, within his own number, because that is what a joiner
  /// arriving mid-month is for.
  bool _isJoiner(String doctorId) {
    final start = startDates[doctorId];
    if (start == null || start.isEmpty) return false;
    if (dates.isEmpty) return false;
    return start.compareTo(dateKey(dates.first)) > 0 &&
        start.compareTo(dateKey(dates.last)) <= 0;
  }

  /// Each day's slots that are the department's cover, as opposed to the surplus
  /// above it. A surplus post and a pinned post are appended after the cover, so
  /// a day's cover is its first posts of each code the day asks for.
  late final Map<String, Set<Slot>> _coverSlots = () {
    final out = <String, Set<Slot>>{};
    for (final date in dates) {
      final key = dateKey(date);
      final demand = <String, int>{};
      for (final code in config.postsFor(date)) {
        demand[code] = (demand[code] ?? 0) + 1;
      }
      final set = <Slot>{};
      for (final slot in days[key] ?? const <Slot>[]) {
        final left = demand[slot.code] ?? 0;
        if (left <= 0) continue;
        set.add(slot);
        demand[slot.code] = left - 1;
      }
      out[key] = set;
    }
    return out;
  }();

  /// Rule 67: he is away from his absence's first day to its last, or to the end
  /// of the month when it names no last day.
  bool _away(String doctorId, String key) {
    for (final absence in absences) {
      if (absence.doctorId == doctorId && absence.covers(key)) return true;
    }
    return false;
  }

  /// Rule 68 item 5: the days before his contract starts are untouched, and he
  /// is not placed on them.
  bool _beforeStart(String doctorId, String key) {
    final start = startDates[doctorId];
    if (start == null || start.isEmpty) return false;
    return key.compareTo(start) < 0;
  }

  /// Doctors who may take [code] on [date] under every hard rule.
  List<String> _candidates(DateTime date, String code) {
    final key = dateKey(date);
    final out = <String>[];
    for (final doctor in config.doctors) {
      if ((need[doctor.id] ?? 0) <= 0) continue;
      // Rule 35: a days card is days, not a licence to add the extra anywhere.
      // Once the doctor holds his own number, he may only take the extra on a
      // day the card set aside.
      if (overtimeDays.isNotEmpty &&
          (need[doctor.id] ?? 0) <= (overtimeExtra[doctor.id] ?? 0) &&
          !overtimeDays.contains(key)) {
        continue;
      }
      if (worked[key]!.containsKey(doctor.id)) continue;
      if (!doctor.allows(code)) continue;
      if (doctor.unavailableDates.contains(key)) continue;
      // Rule 67: the days he is away are not his to work.
      if (_away(doctor.id, key)) continue;
      // Rule 68: nor are the days before his contract starts.
      if (_beforeStart(doctor.id, key)) continue;
      if (!doctor.worksOn(date.weekday, config.weekendDays)) {
        continue;
      }
      if (!_restAllows(doctor, date, code)) continue;
      out.add(doctor.id);
    }
    // Rule 45 puts fairness last in the hard set: the cover, the numbers, leave
    // and allowed codes, rest and run limits, and only then fairness. So on a
    // rest day a doctor already further ahead than the department's tolerance
    // steps aside - but only while someone else can take the post, because a
    // month is never left short for a spread (rule 45: a month that cannot
    // satisfy the hard set is reported short, never relaxed).
    //
    // The tolerance is setting S41 `fairness_tolerance`, which the document
    // makes a setting in AR16 and this code did not read at all: the engine
    // scored the spread and the test asserted the number one.
    if (_isRestDay(date) && out.length > 1) {
      final tolerance = config.rules.fairnessTolerance;
      final counts = {for (final id in out) id: restDays[id] ?? 0};
      final lowest = counts.values.reduce(math.min);
      final within = [
        for (final id in out)
          if ((counts[id] ?? 0) <= lowest + tolerance) id
      ];
      if (within.isNotEmpty && within.length < out.length) return within;
    }
    return out;
  }

  /// Whether [doctor] may take [code] on [date] under the hard rules that look
  /// at the days either side of it: the consecutive runs, the night run and the
  /// rest between two shifts.
  ///
  /// Both sides, and that is the whole point of the function. The days of a
  /// month are not filled in order - `_fillDays` walks them backwards under
  /// order 1 - and a swap can move a shift into a day whose neighbours are
  /// already there. A check that reads only yesterday passes every placement in
  /// a reversed walk, because yesterday is empty when the day is decided, and
  /// it never looks at the day the shift actually precedes, which is already
  /// placed. `validate` walks the month in day order and checks the pair
  /// (yesterday, today), so with a one-sided check the rule held only for the
  /// order the days happened to be filled in and a month could be built that
  /// validate refuses.
  bool _restAllows(Doctor doctor, DateTime date, String code) =>
      _restBlock(doctor, date, code) == null;

  /// Rule 51: an open post carries the reason it is open, and the reason names
  /// the rule. This used to answer yes or no and the audit printed one label -
  /// `restOrRun` - over four different rules (16, 38 twice, 41), so a head
  /// reading a hole could not tell which of them refused the doctor. It answers
  /// with the rule's name now, and [_restAllows] is the same question as before.
  String? _restBlock(Doctor doctor, DateTime date, String code) {
    final shift = config.shiftByCode(code);
    if (shift == null) return null;
    final key = dateKey(date);
    final index = dateIndex[key] ?? -1;
    if (index < 0) return null;
    // Rule 16: the first day is read against the tail of the month before. It is
    // one more neighbour, not an answer - the days after it are checked below.
    if (index == 0 && !_edgeAllows(doctor, shift)) return 'rule16:monthBoundary';

    // Consecutive working days: back to the first day off, and forward to the
    // next one.
    var run = 0;
    var i = index - 1;
    while (i >= 0) {
      final c = worked[dateKey(dates[i])]?[doctor.id];
      if (c == null) break;
      run++;
      i--;
    }
    var after = 0;
    var n = index + 1;
    while (n < dates.length) {
      final c = worked[dateKey(dates[n])]?[doctor.id];
      if (c == null) break;
      after++;
      n++;
    }
    if (run + 1 + after > config.rules.maxConsecutiveShifts) {
      return 'rule38:consecutiveRun';
    }

    // Consecutive nights matter only when the new shift is a night, and the run
    // is counted on both sides for the same reason as the days.
    if (config.isNightShift(code)) {
      var nights = 0;
      var j = index - 1;
      while (j >= 0) {
        final c = worked[dateKey(dates[j])]?[doctor.id];
        if (c == null) break;
        final s = config.shiftByCode(c);
        if (s == null || !config.isNightShift(c)) break;
        nights++;
        j--;
      }
      var nightsAfter = 0;
      var m = index + 1;
      while (m < dates.length) {
        final c = worked[dateKey(dates[m])]?[doctor.id];
        if (c == null) break;
        final s = config.shiftByCode(c);
        if (s == null || !config.isNightShift(c)) break;
        nightsAfter++;
        m++;
      }
      if (nights + 1 + nightsAfter > config.rules.maxConsecutiveNights) {
        return 'rule38:nightRun';
      }
    }

    final prevCode =
        index > 0 ? (worked[dateKey(dates[index - 1])]?[doctor.id]) : null;
    if (prevCode != null) {
      final prevShift = config.shiftByCode(prevCode);
      if (prevShift != null) {
        final prevEnd = prevShift.startMin + prevShift.durationMinutes;
        final rest = 1440 + shift.startMin - prevEnd;
        if (rest < config.rules.minRestHours * 60) return 'rule41:restGap';
        if (config.rules.noBackwardShiftWithoutDayOff &&
            shift.startMin < prevShift.startMin) {
          return 'rule41:backwardShift';
        }
      }
    }

    // The same pair read the other way. A placement that leaves tomorrow without
    // its rest is not legal because today is fine, and the rest tomorrow owes is
    // owed after THIS shift - which is the one being placed, so nothing else
    // will check it.
    final nextCode = index + 1 < dates.length
        ? (worked[dateKey(dates[index + 1])]?[doctor.id])
        : null;
    if (nextCode != null) {
      final nextShift = config.shiftByCode(nextCode);
      if (nextShift != null) {
        final rest = 1440 +
            nextShift.startMin -
            (shift.startMin + shift.durationMinutes);
        if (rest < config.rules.minRestHours * 60) return 'rule41:restGap';
        if (config.rules.noBackwardShiftWithoutDayOff &&
            nextShift.startMin < shift.startMin) {
          return 'rule41:backwardShift';
        }
      }
    }
    return null;
  }

  /// Rule 16: the first day of the month is checked against the tail of the
  /// month before, so a night on the 31st does not become a morning on the 1st.
  bool _edgeAllows(Doctor doctor, ShiftCode shift) {
    final tail = history[doctor.id] ?? const <String?>[];
    if (tail.isEmpty) return true;
    var run = 0;
    var nights = 0;
    String? prevCode;
    for (var i = tail.length - 1; i >= 0; i--) {
      final code = tail[i];
      if (code == null) break;
      if (prevCode == null) prevCode = code;
      run++;
      if (config.isNightShift(code)) {
        nights++;
      } else {
        break;
      }
    }
    if (run + 1 > config.rules.maxConsecutiveShifts) return false;
    if (config.isNightShift(shift.code) &&
        nights + 1 > config.rules.maxConsecutiveNights) {
      return false;
    }
    if (prevCode != null) {
      final prevShift = config.shiftByCode(prevCode);
      if (prevShift != null) {
        final prevEnd = prevShift.startMin + prevShift.durationMinutes;
        final rest = 1440 + shift.startMin - prevEnd;
        if (rest < config.rules.minRestHours * 60) return false;
        if (config.rules.noBackwardShiftWithoutDayOff &&
            shift.startMin < prevShift.startMin) {
          return false;
        }
      }
    }
    return true;
  }

  /// Rule 51: before a post is left open, the search walks a path of doctors and
  /// posts up to three deep. A doctor already working the day takes the open
  /// post and gives up their own, which becomes the next open post; the walk
  /// stops when a doctor who is free can take it, and every step is checked
  /// against the hard rules. Depth two is the plain swap in [_repair]; the case
  /// it cannot reach is the one where the doctor who could take the post is
  /// already working that day.
  void _chainRepair() {
    for (final date in dates) {
      final key = dateKey(date);
      for (final slot in days[key]!) {
        if (slot.doctorId != null) continue;
        _fillByChain(date, slot, 0, <String>{});
      }
    }
  }

  bool _fillByChain(DateTime date, Slot open, int depth, Set<String> used) {
    final key = dateKey(date);
    if (open.doctorId != null) return true;

    // A doctor who is free that day and legal for the post: done.
    for (final doctor in config.doctors) {
      if (used.contains(doctor.id)) continue;
      if ((need[doctor.id] ?? 0) <= 0) continue;
      if (worked[key]!.containsKey(doctor.id)) continue;
      if (!_mayTake(doctor, date, open.code)) continue;
      open.doctorId = doctor.id;
      worked[key]![doctor.id] = open.code;
      need[doctor.id] = (need[doctor.id] ?? 0) - 1;
      return true;
    }

    if (depth >= 6) return false;

    // Otherwise: a doctor already working takes the open post and hands over
    // theirs, and the walk continues from the post they gave up.
    for (final other in days[key]!) {
      if (identical(other, open)) continue;
      if (other.doctorId == null || other.pinned) continue;
      final holderId = other.doctorId!;
      if (used.contains(holderId)) continue;
      final holder = config.doctorById(holderId);
      if (holder == null) continue;
      if (!_mayTake(holder, date, open.code)) continue;

      final givenUp = other.code;
      // Tentatively: the holder takes the open post, theirs becomes open.
      worked[key]![holderId] = open.code;
      open.doctorId = holderId;
      other.doctorId = null;

      if (_fillByChain(date, other, depth + 1, {...used, holderId})) {
        return true;
      }

      // Undo and try the next holder.
      other.doctorId = holderId;
      worked[key]![holderId] = givenUp;
      open.doctorId = null;
    }
    return false;
  }

  /// Every hard rule for a doctor taking [code] on [date], ignoring whether the
  /// doctor is already working that day (the chain decides that separately).
  bool _mayTake(Doctor doctor, DateTime date, String code) {
    final key = dateKey(date);
    if (!doctor.allows(code)) return false;
    if (doctor.unavailableDates.contains(key)) return false;
    if (_away(doctor.id, key)) return false;
    if (_beforeStart(doctor.id, key)) return false;
    if (!doctor.worksOn(date.weekday, config.weekendDays)) {
      return false;
    }
    return _restAllows(doctor, date, code);
  }

  /// Pulls the month back onto the department's numbers: a doctor under their
  /// number takes a post from a colleague over theirs, first by a straight
  /// move, then by exchanging two posts across two days.
  void _balanceTargets() {
    _syncNeed();
    for (var pass = 0; pass < 4; pass++) {
      var changed = false;
      for (final under in config.doctors) {
        if ((need[under.id] ?? 0) <= 0) continue;

        for (final date in dates) {
          if ((need[under.id] ?? 0) <= 0) break;
          final key = dateKey(date);
          if (worked[key]!.containsKey(under.id)) continue;
          // Rules 43 and 44, stage 3: when more than one over-target colleague
          // could give this shift up, take the one whose loss costs the fewest
          // family switches. This PREFERS and never refuses - the doctors'
          // numbers are stage 0 and gathering is stage 3, so a move that is
          // needed for a number is made whatever it costs in switches, and the
          // only thing fairness may decide is which of two equally needed moves
          // is taken. Rule 45 forbids paying one with the other in either
          // direction.
          Slot? bestSlot;
          String? bestHolder;
          var bestDelta = 1 << 30;
          for (final slot in days[key]!) {
            final holder = slot.doctorId;
            if (holder == null || slot.pinned || holder == under.id) continue;
            if ((need[holder] ?? 0) >= 0) continue;
            if (!under.allows(slot.code)) continue;
            if (under.unavailableDates.contains(key)) continue;
            if (!under.worksOn(date.weekday, config.weekendDays)) {
              continue;
            }
            if (!_restAllows(under, date, slot.code)) continue;
            final delta =
                _switchDelta(under.id, key, slot.code) - _switchDelta(holder, key, null);
            if (delta < bestDelta) {
              bestDelta = delta;
              bestSlot = slot;
              bestHolder = holder;
            }
          }
          if (bestSlot != null) {
            worked[key]!.remove(bestHolder!);
            bestSlot.doctorId = under.id;
            worked[key]![under.id] = bestSlot.code;
            need[under.id] = (need[under.id] ?? 0) - 1;
            need[bestHolder] = (need[bestHolder] ?? 0) + 1;
            changed = true;
          }
        }

        if ((need[under.id] ?? 0) <= 0) continue;
        // Exchange: give one of my posts to an over-target colleague and take
        // one of theirs on a day I am free.
        var swapped = false;
        for (final d1 in dates) {
          if (swapped) break;
          final k1 = dateKey(d1);
          final mine = days[k1]!
              .where((s) => s.doctorId == under.id && !s.pinned)
              .toList();
          for (final mySlot in mine) {
            if (swapped) break;
            for (final d2 in dates) {
              if (swapped) break;
              final k2 = dateKey(d2);
              if (k1 == k2) continue;
              if (worked[k2]!.containsKey(under.id)) continue;
              for (final theirSlot in days[k2]!) {
                final other = theirSlot.doctorId;
                if (other == null || theirSlot.pinned || other == under.id) continue;
                if ((need[other] ?? 0) >= 0) continue;
                if (worked[k1]!.containsKey(other)) continue;
                final otherDoctor = config.doctorById(other)!;
                if (!under.allows(theirSlot.code)) continue;
                if (!otherDoctor.allows(mySlot.code)) continue;

                worked[k1]!.remove(under.id);
                worked[k2]!.remove(other);
                final ok = _restAllows(under, d2, theirSlot.code) &&
                    _restAllows(otherDoctor, d1, mySlot.code);
                if (!ok) {
                  worked[k1]![under.id] = mySlot.code;
                  worked[k2]![other] = theirSlot.code;
                  continue;
                }
                mySlot.doctorId = other;
                theirSlot.doctorId = under.id;
                worked[k1]![other] = mySlot.code;
                worked[k2]![under.id] = theirSlot.code;
                need[under.id] = (need[under.id] ?? 0) - 1;
                need[other] = (need[other] ?? 0) + 1;
                swapped = true;
                changed = true;
                break;
              }
            }
          }
        }
      }
      if (!changed) break;
    }
  }

  /// Rule 44, stage 3: how many passes the gathering sweep may take. Fixed on
  /// purpose; the reason is in [_gather].
  static const int _gatherPassLimit = 8;

  /// Rule 44, stage 3: gathering, as a pass of its own.
  ///
  /// Why it exists. `_balanceTargets` carries a family term, but it opens with
  /// `if ((need[under.id] ?? 0) <= 0) continue;`, so it only runs for a doctor
  /// under his number, and in a month whose posts exactly meet the numbers
  /// every need is zero once the fill is done: the whole block never executes,
  /// its exchange path included, and that exchange path has no family check in
  /// it anyway. Measured by the score trace on the rules_44 fixture, the switch
  /// count was 7 after the fill, 7 after the repair, 7 after the chain and 7
  /// after the balance, with one doctor on 3 and one on 2. The check rule 44
  /// needs was not a check that failed. It was a check that did not exist.
  /// Gathering is its own objective, so it is its own pass, and it is not gated
  /// on load imbalance.
  ///
  /// Why the check is handed in rather than called. `validate` is a method of
  /// [RosterEngine], and this pass lives on [_Attempt], so the first cut of it
  /// called `validate(days, dates)` as if the two were siblings and did not
  /// compile - the patch applied at offset 0 with no rejects and the tree was
  /// not a program. Moving the pass up to the engine would have been the wrong
  /// fix: the pass mutates the month being built, and every helper it needs is
  /// on the attempt. The engine hands the check down instead, and hands it down
  /// REQUIRED, so no attempt can exist that gathers with the gate missing.
  ///
  /// What a move is. A swap between two doctors across two days: A takes B's
  /// post on a day A does not work, B takes A's post on a day B does not work.
  /// A swap moves no number - each doctor keeps his count - so the cover, the
  /// numbers and the department total are untouched by construction. That is
  /// what lets this run after the month has been decided instead of inside the
  /// fill: it can gather without touching a single number.
  ///
  /// What it accepts. The quantity is the one rule 44 is measured on - the
  /// `familySwitches` `analyse` reports for a doctor and the rules_44 probe
  /// asserts - not a score term and not a proxy. A swap is accepted only when
  /// no doctor's count rises, so no doctor is ever pushed over the ceiling of
  /// one, and the month improves in this order: the worst doctor's count falls,
  /// or, when two doctors share the worst count and one swap cannot reach both,
  /// the worst stays and the next worst falls. The second clause is the same
  /// test applied to the next man down. It is there because a tie at the top is
  /// otherwise a freeze: with two doctors on 3 a swap can lower only one of
  /// them, the worst stays 3, and a pass that insisted on the max alone would
  /// refuse the move that fixes him.
  ///
  /// What it will not do. A swap that trades one man's six for another man's
  /// five is refused by the no-rise condition before the improvement is even
  /// asked about. It never touches a pinned post, never adds a breach `validate`
  /// reports, never changes a doctor's opening family (rule 44's turn: the month
  /// opens on the family he ended the previous month on) and never costs a
  /// doctor a shift on a code he prefers. Gathering is stage 3 and preference is
  /// stage 4, so rule 45's order would allow paying a preference for a
  /// gathering; this pass runs after the month is chosen and cannot see what the
  /// payment would cost, so it does not make it.
  ///
  /// Deterministic: doctors in the department's order, days in the month's
  /// order, and the posts of a day in doctor id order, so the same month always
  /// gives the same swaps.
  ///
  /// Bounded by [_gatherPassLimit]. Each pass accepts at most one swap per
  /// doctor, and every accepted swap strictly lowers the count vector above and
  /// raises nothing, so the vector only walks downhill and the sweep would stop
  /// on its own; the fixed cap is there so that a mistake in the acceptance test
  /// cannot spin, which is exactly what an unbounded "until nothing changes"
  /// loop would do.
  void _gather() {
    _syncNeed();
    final baseline = monthBreaches(this).toSet();
    // Rule 36 balances each code across the doctors, and this pass hands days
    // and nights between them. The bound is on the month the pass produces, not
    // on each step: measured per move, a guard would refuse the very step that
    // reaches a better month, which on rule 44 is self-defeating. So the pass
    // may cross a worse nights position and may not END worse than it started.
    final nightBaseline = _nightDistance();
    for (var pass = 0; pass < _gatherPassLimit; pass++) {
      var changed = false;
      for (final doctor in config.doctors) {
        if (_familySwitchesOf(doctor.id) <= 1) {
          // The trace names the doctor the pass had nothing to do for as well
          // as the ones it moved: an empty trace reads as a pass that was never
          // reached, which is a different finding from a month already gathered.
          if (traceGather) {
            gatherBlockTrace
                .add('BLOCK ${doctor.id} none -> one stretch already');
          }
          continue;
        }
        if (_gatherFor(doctor, baseline, nightBaseline)) {
          if (traceGather) {
            gatherBlockTrace.add('SWAP ${doctor.id} -> accepted');
          }
          changed = true;
        } else if (_gatherBlockFor(doctor, baseline, nightBaseline)) {
          changed = true;
        }
      }
      if (!changed) break;
    }
  }

  /// One accepted swap for [doctor], or none. The scan is in a fixed order and
  /// the first candidate that satisfies every condition wins.
  bool _gatherFor(Doctor doctor, Set<String> baseline, int nightBaseline) {
    final before = <String, int>{};
    final opening = <String, String?>{};
    for (final other in config.doctors) {
      before[other.id] = _familySwitchesOf(other.id);
      opening[other.id] = _openingFamilyOf(other.id);
    }
    final orderBefore = _switchVector(before);

    for (final d1 in dates) {
      final k1 = dateKey(d1);
      for (final mySlot in days[k1]!) {
        if (mySlot.doctorId != doctor.id) continue;
        if (mySlot.pinned) continue;
        final ca = mySlot.code;
        for (final d2 in dates) {
          final k2 = dateKey(d2);
          if (k1 == k2) continue;
          if (worked[k2]!.containsKey(doctor.id)) continue;
          final posts = days[k2]!
              .where((s) => s.doctorId != null && !s.pinned)
              .toList()
            ..sort((a, b) {
              final byId = a.doctorId!.compareTo(b.doctorId!);
              return byId != 0 ? byId : a.code.compareTo(b.code);
            });
          for (final theirSlot in posts) {
            final otherId = theirSlot.doctorId!;
            if (otherId == doctor.id) continue;
            final cb = theirSlot.code;
            _refused('considered');
            if (cb == ca) {
              _refused('sameCode');
              continue;
            }
            if (worked[k1]!.containsKey(otherId)) {
              _refused('partnerBusy');
              continue;
            }
            final otherDoctor = config.doctorById(otherId);
            if (otherDoctor == null) continue;
            if (!doctor.allows(cb) || !otherDoctor.allows(ca)) {
              _refused('notAllowed');
              continue;
            }
            if (!_keepsPreference(doctor, ca)) {
              _refused('preference');
              continue;
            }
            if (!_keepsPreference(doctor, cb)) {
              _refused('preference');
              continue;
            }
            if (!_keepsPreference(otherDoctor, cb)) {
              _refused('preference');
              continue;
            }
            if (!_keepsPreference(otherDoctor, ca)) {
              _refused('preference');
              continue;
            }
            if (!_mayTakeDay(doctor, d2)) {
              _refused('dayNotHis');
              continue;
            }
            if (!_mayTakeDay(otherDoctor, d1)) {
              _refused('dayNotHis');
              continue;
            }

            // `_restAllows` reads the month as it stands, so the rest check has
            // to see the swap it is checking: apply, ask, and undo if refused.
            //
            // And it has to be the month the swap MAKES, not the month plus the
            // swap. Leaving the two old entries in the map left the doctor
            // standing on the day he had just given up, so the check priced a
            // neighbour that was not his - which was merely conservative while
            // the check read only yesterday, and became fatal when it was made
            // two-sided: the forward term then read the partner's stale code as
            // the doctor's next shift and refused swaps that are legal. The pass
            // accepted nothing at all on the rules_44 fixture (afterFill 14,
            // afterGather 14) for exactly that reason. `_balanceTargets` and
            // `_tryBlock` both remove before they set; this is the one swap that
            // did not.
            mySlot.doctorId = otherId;
            theirSlot.doctorId = doctor.id;
            worked[k1]!.remove(doctor.id);
            worked[k1]![otherId] = ca;
            worked[k2]!.remove(otherId);
            worked[k2]![doctor.id] = cb;
            var ok = _restAllows(doctor, d2, cb) &&
                _restAllows(otherDoctor, d1, ca);
            if (!ok) _refused('rest');
            var aAfter = 0;
            var bAfter = 0;
            if (ok) {
              aAfter = _familySwitchesOf(doctor.id);
              bAfter = _familySwitchesOf(otherId);
              if (aAfter > before[doctor.id]! || bAfter > before[otherId]!) {
                _refused('rises');
                ok = false;
              }
            }
            if (ok) {
              if (_openingFamilyOf(doctor.id) != opening[doctor.id] ||
                  _openingFamilyOf(otherId) != opening[otherId]) {
                _refused('opening');
                ok = false;
              }
            }
            if (ok) {
              // The same bound the block exchange is held to, measured on the
              // step: a single swap hands a night over just as a block does, and
              // a guard that only watched the block would be five guards out of
              // six. What the swap changes is the two doctors' night counts, so
              // that is what is priced.
              final nightDelta = <String, int>{};
              if (config.isNightShift(ca)) {
                nightDelta[doctor.id] = (nightDelta[doctor.id] ?? 0) - 1;
                nightDelta[otherId] = (nightDelta[otherId] ?? 0) + 1;
              }
              if (config.isNightShift(cb)) {
                nightDelta[doctor.id] = (nightDelta[doctor.id] ?? 0) + 1;
                nightDelta[otherId] = (nightDelta[otherId] ?? 0) - 1;
              }
              if (_nightStepWorse(nightDelta)) {
                _refused('nights');
                ok = false;
              }
            }
            if (ok) {
              final after = <String, int>{};
              for (final d in config.doctors) {
                after[d.id] = before[d.id]!;
              }
              after[doctor.id] = aAfter;
              after[otherId] = bAfter;
              // A move that leaves the worst doctor where he is can still be
              // the step that reaches a better month. The pass is a hill climb
              // and the arrangement rule 44 asks for is often two moves away,
              // with the first of them level on the worst doctor and lower
              // everywhere else - which the old strict test refused, so the
              // sweep stopped with four swaps accepted and every remaining
              // candidate refused. The test is now: strictly better, or level
              // with a strictly smaller total. The pair (worst-first vector,
              // total) then decreases on every accepted move, which is what
              // makes the sweep terminate without a visited-set.
              final afterVector = _switchVector(after);
              final order = _compareSwitchVectors(afterVector, orderBefore);
              if (order > 0 ||
                  (order == 0 &&
                      _switchTotal(afterVector) >= _switchTotal(orderBefore))) {
                _refused('vector');
                ok = false;
              }
            }
            if (ok) {
              // The month may already carry breaches of its own - a short month
              // reports its numbers - and this pass may not add one.
              for (final breach in monthBreaches(this)) {
                if (!baseline.contains(breach)) {
                  _refused('breach');
                  ok = false;
                  break;
                }
              }
            }
            if (!ok) {
              mySlot.doctorId = doctor.id;
              theirSlot.doctorId = otherId;
              worked[k1]!.remove(otherId);
              worked[k1]![doctor.id] = ca;
              worked[k2]!.remove(doctor.id);
              worked[k2]![otherId] = cb;
              continue;
            }
            // The report's own counters have to move with the post: a swap
            // changes which doctor holds a night, and nothing else keeps those
            // two numbers true.
            _uncountPlacement(k1, doctor.id, ca);
            _uncountPlacement(k2, otherId, cb);
            _countPlacement(k1, otherId, ca);
            _countPlacement(k2, doctor.id, cb);
            _refused('accepted');
            return true;
          }
        }
      }
    }
    return false;
  }

  /// Rule 44, stage 3: the island exchange.
  ///
  /// Why a single-day swap is not enough, measured rather than argued. On the
  /// two fixtures rule 44 is asserted on, every doctor is exactly on his number
  /// and carries two to six switches where one is allowed, and the tally says
  /// why the one-day swap cannot repair it: of 2482 candidates it considers, 497
  /// are refused because the partner already works the day and 473 because the
  /// exchange breaks the rest between two shifts. On a month that is half nights
  /// almost every single-day exchange breaks somebody's rest, so the pass
  /// accepts four swaps and stops.
  ///
  /// What the move is now. One doctor's ISLAND - a stretch of consecutive days
  /// of one family with the other family on both sides - exchanged with a
  /// partner's island of the OTHER family, of the same number of days. The giver
  /// loses the two switches his island cost him and takes a stretch of the
  /// family he is already in; the partner is in the mirror position and gains
  /// exactly what he gives up. Neither man's number moves, because each gives as
  /// many days as he takes, and the cover cannot break because every post keeps
  /// its code and only its holder changes.
  ///
  /// Both sides must be islands, and that is the filter rather than the no-rise
  /// guard: a partner whose stretch were the same family as the giver's island
  /// would leave the count where it was, and one whose stretch were a third
  /// family would raise it. Neither is offered.
  ///
  /// What holds the fairness of the exchange. A block of days for a block of
  /// nights hands one doctor more nights and the other more days, which is rule
  /// 36's subject and was not measured by this pass before. The bound is on the
  /// month the pass produces, against the month it started from - not on each
  /// move, because a step bound refuses the step that reaches a better month.
  ///
  /// Bounded and deterministic: islands in date order, partners in the
  /// department's order, the partner's islands in date order. At most one block
  /// per doctor per pass, and the pass bound is [_gatherPassLimit].
  bool _gatherBlockFor(
      Doctor doctor, Set<String> baseline, int nightBaseline) {
    // The move is an island for an island: this doctor's stretch of one family,
    // exchanged with a partner's stretch of the OTHER family, of the same
    // length. Both sides being islands is what makes the move do something -
    // the giver loses the two switches his island costs him and takes a stretch
    // of the family he is already in, and the partner is in the mirror position
    // and gains exactly as much as he gives up. A partner whose stretch were the
    // same family as the giver's island would leave the giver's count where it
    // was, and one whose stretch were a third family would raise it; neither is
    // offered, so the no-rise guard is a backstop rather than the filter.
    final mine = _islandsOf(doctor.id);
    if (mine.isEmpty) {
      // Rule 51: the trace says why the branch did nothing as well as what it
      // did. A month whose doctors already hold one stretch of each family has
      // no island to exchange, and an empty trace would read as a pass that was
      // never reached rather than a pass with nothing to do.
      if (traceGather) {
        gatherBlockTrace.add('BLOCK ${doctor.id} none -> no island to exchange');
      }
      return false;
    }
    for (final island in mine) {
      for (final partner in config.doctors) {
        if (partner.id == doctor.id) continue;
        for (final theirs in _islandsOf(partner.id)) {
          if (theirs.family != island.other) continue;
          if (theirs.other != island.family) continue;
          if (theirs.days.length != island.days.length) continue;
          final seen = Map<String, int>.from(gatherTrace);
          final accepted = _tryBlock(doctor, partner, island.days, theirs.days,
              baseline, nightBaseline);
          if (traceGather) {
            final verdict = accepted ? 'accepted' : _refusalSince(seen);
            gatherBlockTrace.add('BLOCK ${doctor.id} '
                '${island.family}@${island.days.first}..${island.days.last} '
                'with ${partner.id} ${theirs.family}'
                '@${theirs.days.first}..${theirs.days.last} -> $verdict');
          }
          if (accepted) return true;
        }
      }
    }
    return false;
  }

  /// Which clause refused the candidate just tried: the tally key whose count
  /// rose. Read back from the tally rather than threaded out of `_tryBlock`, so
  /// the reason cannot drift from the counters it is quoting.
  String _refusalSince(Map<String, int> seen) {
    var worst = 'none';
    var best = 0;
    for (final entry in gatherTrace.entries) {
      final delta = entry.value - (seen[entry.key] ?? 0);
      if (delta > best) {
        best = delta;
        worst = entry.key;
      }
    }
    return worst;
  }

  /// The stretches of one family in a doctor's month that are surrounded by the
  /// other family: the units rule 44 is about.
  ///
  /// Each entry is `days` - the calendar keys of the stretch, in date order -
  /// `family` - the family the stretch is - and `other` - the family on both
  /// sides of it. A stretch at either end of the month has one neighbour instead
  /// of two, so it contributes one switch rather than two and is still an
  /// island: `before` or `after` is simply absent, and `other` is whichever one
  /// exists. A stretch with no neighbour at all - a doctor who works one family
  /// all month - is NOT an island: there is nothing to move it against, and
  /// offering it would hand the caller a move that cannot improve anything.
  ///
  /// A day the doctor does not work is skipped, not treated as a break: rule 44
  /// counts a stretch over the days a doctor works, so an island is a run of his
  /// own worked days and not a run of calendar days.
  List<({List<String> days, String family, String other})> _islandsOf(
      String doctorId) {
    final out = <({List<String> days, String family, String other})>[];
    final keys = <String>[];
    for (final date in dates) {
      final key = dateKey(date);
      if (worked[key]?[doctorId] == null) continue;
      keys.add(key);
    }
    String? familyAt(String key) {
      final code = worked[key]?[doctorId];
      return code == null ? null : familyOf(config, code);
    }

    var i = 0;
    while (i < keys.length) {
      final family = familyAt(keys[i]);
      if (family == null) {
        i++;
        continue;
      }
      final run = <String>[];
      var j = i;
      while (j < keys.length && familyAt(keys[j]) == family) {
        run.add(keys[j]);
        j++;
      }
      final before = i > 0 ? familyAt(keys[i - 1]) : null;
      final after = j < keys.length ? familyAt(keys[j]) : null;
      final surround = before ?? after;
      final enclosed = (before == null || before != family) &&
          (after == null || after != family) &&
          (before == null || after == null || before == after);
      if (surround != null && surround != family && enclosed) {
        out.add((days: run, family: family, other: surround));
      }
      i = j;
    }
    return out;
  }

  /// One block, if every day can be paired and the result is accepted.
  bool _tryBlock(Doctor doctor, Doctor partner, List<String> give,
      List<String> take, Set<String> baseline, int nightBaseline) {
    final pairs = <List<String>>[];
    final used = <String>{};
    for (final g in give) {
      final giveCode = worked[g]![doctor.id]!;
      String? chosen;
      for (final t in take) {
        if (used.contains(t)) continue;
        if (worked[g]!.containsKey(partner.id)) continue;
        if (worked[t]!.containsKey(doctor.id)) continue;
        final takeCode = worked[t]![partner.id]!;
        if (!partner.allows(giveCode) || !doctor.allows(takeCode)) continue;
        if (!_mayTakeDay(partner, dateByKey[g]!)) continue;
        if (!_mayTakeDay(doctor, dateByKey[t]!)) continue;
        if (!_keepsPreference(partner, giveCode)) continue;
        if (!_keepsPreference(partner, takeCode)) continue;
        if (!_keepsPreference(doctor, giveCode)) continue;
        if (!_keepsPreference(doctor, takeCode)) continue;
        chosen = t;
        break;
      }
      if (chosen == null) break;
      used.add(chosen);
      pairs.add([g, chosen]);
    }
    // Two days at least: one day for one day is the other pass's move, and a
    // block of one is not a block.
    if (pairs.length < 2) {
      _refused('blockUnpaired');
      return false;
    }

    final giveSlots = <Slot>[];
    final takeSlots = <Slot>[];
    final giveCodes = <String>[];
    final takeCodes = <String>[];
    for (final pair in pairs) {
      final gs = _slotOf(pair[0], doctor.id);
      final ts = _slotOf(pair[1], partner.id);
      if (gs == null || ts == null) return false;
      giveSlots.add(gs);
      takeSlots.add(ts);
      giveCodes.add(gs.code);
      takeCodes.add(ts.code);
    }

    // The counts and the opening families BEFORE the block, because they are
    // what the result is judged against. Taking them after the swap would
    // compare the month with itself: the vector would never improve and every
    // block would be refused by the very clause that is supposed to accept it.
    final before = <String, int>{};
    final opening = <String, String?>{};
    for (final other in config.doctors) {
      before[other.id] = _familySwitchesOf(other.id);
      opening[other.id] = _openingFamilyOf(other.id);
    }

    for (var i = 0; i < pairs.length; i++) {
      final g = pairs[i][0];
      final t = pairs[i][1];
      giveSlots[i].doctorId = partner.id;
      takeSlots[i].doctorId = doctor.id;
      worked[g]!.remove(doctor.id);
      worked[g]![partner.id] = giveCodes[i];
      worked[t]!.remove(partner.id);
      worked[t]![doctor.id] = takeCodes[i];
    }

    var ok = true;
    for (var i = 0; i < pairs.length && ok; i++) {
      if (!_restAllows(partner, dateByKey[pairs[i][0]]!, giveCodes[i]) ||
          !_restAllows(doctor, dateByKey[pairs[i][1]]!, takeCodes[i])) {
        _refused('rest');
        ok = false;
      }
    }
    if (ok) {
      final aNow = _familySwitchesOf(doctor.id);
      final bNow = _familySwitchesOf(partner.id);
      if (aNow > before[doctor.id]! || bNow > before[partner.id]!) {
        _refused('rises');
        ok = false;
      }
    }
    if (ok) {
      // Rule 36 on the step the block exchange makes. `validate` never counts a
      // doctor's codes, so nothing else in the engine would catch a repair that
      // bought gathering with nights - and pricing the step is what lets the
      // guard refuse at all, rather than only after the pass has already gone
      // past a worse month.
      var mineNights = 0;
      for (final key in give) {
        final code = worked[key]?[doctor.id];
        if (code != null && config.isNightShift(code)) mineNights++;
      }
      var theirsNights = 0;
      for (final key in take) {
        final code = worked[key]?[partner.id];
        if (code != null && config.isNightShift(code)) theirsNights++;
      }
      final nightDelta = <String, int>{
        doctor.id: theirsNights - mineNights,
        partner.id: mineNights - theirsNights,
      };
      if (_nightStepWorse(nightDelta)) {
        _refused('nights');
        ok = false;
      }
    }
    if (ok) {
      if (_openingFamilyOf(doctor.id) != opening[doctor.id] ||
          _openingFamilyOf(partner.id) != opening[partner.id]) {
        _refused('opening');
        ok = false;
      }
    }
    if (ok) {
      final beforeVector = _switchVector(before);
      final after = <String, int>{};
      for (final other in config.doctors) {
        after[other.id] = before[other.id]!;
      }
      after[doctor.id] = _familySwitchesOf(doctor.id);
      after[partner.id] = _familySwitchesOf(partner.id);
      if (_compareSwitchVectors(_switchVector(after), beforeVector) >= 0) {
        _refused('vector');
        ok = false;
      }
    }
    if (ok) {
      for (final breach in monthBreaches(this)) {
        if (!baseline.contains(breach)) {
          _refused('breach');
          ok = false;
          break;
        }
      }
    }

    if (!ok) {
      for (var i = 0; i < pairs.length; i++) {
        final g = pairs[i][0];
        final t = pairs[i][1];
        giveSlots[i].doctorId = doctor.id;
        takeSlots[i].doctorId = partner.id;
        worked[g]!.remove(partner.id);
        worked[g]![doctor.id] = giveCodes[i];
        worked[t]!.remove(doctor.id);
        worked[t]![partner.id] = takeCodes[i];
      }
      return false;
    }

    for (var i = 0; i < pairs.length; i++) {
      final g = pairs[i][0];
      final t = pairs[i][1];
      _uncountPlacement(g, doctor.id, giveCodes[i]);
      _uncountPlacement(t, partner.id, takeCodes[i]);
      _countPlacement(g, partner.id, giveCodes[i]);
      _countPlacement(t, doctor.id, takeCodes[i]);
    }
    _refused('accepted');
    _refused('blockAccepted');
    return true;
  }

  /// The post a doctor holds on [key], or null when he holds none.
  Slot? _slotOf(String key, String doctorId) {
    for (final slot in days[key]!) {
      if (slot.doctorId == doctorId) return slot;
    }
    return null;
  }

  /// Every doctor's family switch count, worst first. This is the vector
  /// [_gather] walks downhill: compared from the front it compares the worst
  /// doctor first and then the next worst when the worst is tied, which is the
  /// only way a swap can make progress in a month where two doctors share the
  /// worst count.
  /// The worst nights distance in the month as it stands: the furthest any
  /// doctor sits from the department's mean. Rule 36 balances each code across
  /// the doctors, and the gathering pass moves nights between them.
  /// Rule 36's nights bound, measured on the STEP rather than on the month's
  /// end state.
  ///
  /// A guard that reads the end state only refuses once the pass has already
  /// crossed a worse position - protection that arrives after the damage - and
  /// on a month that never crosses one it never refuses at all, so nothing can
  /// prove it is in the path. This asks the question the rule asks: after the
  /// proposed move, is any doctor further from the nights mean than he is now?
  /// [delta] is what each doctor's night count would change by.
  bool _nightStepWorse(Map<String, int> delta) => GatherGuard.nightStepWorse(
        delta: delta,
        nights: nightShifts,
        doctors: config.doctors.length,
        totalNights: totalNightShifts,
      );

  int _nightDistance() {
    final doctors = config.doctors.length;
    if (doctors == 0) return 0;
    var worst = 0;
    for (final d in config.doctors) {
      final gap = GatherGuard.nightDistance(
        nights: nightShifts[d.id] ?? 0,
        doctors: doctors,
        totalNights: totalNightShifts,
      );
      if (gap > worst) worst = gap;
    }
    return worst;
  }

  List<int> _switchVector(Map<String, int> counts) =>
      counts.values.toList()..sort((a, b) => b.compareTo(a));

  /// The month's switches added up. The second term of the acceptance test: a
  /// move that leaves the worst doctor where he is is still worth making when it
  /// lowers this, and it is what lets the sweep cross a level step.
  int _switchTotal(List<int> vector) =>
      vector.fold<int>(0, (sum, v) => sum + v);

  int _compareSwitchVectors(List<int> a, List<int> b) {
    final n = a.length < b.length ? a.length : b.length;
    for (var i = 0; i < n; i++) {
      if (a[i] != b[i]) return a[i] < b[i] ? -1 : 1;
    }
    return a.length.compareTo(b.length);
  }

  /// The number rule 44 is measured on for one doctor, counted exactly as
  /// `analyse` counts it: walk the month in date order, skip the days he holds
  /// no code, and count a change of family against the last family he worked. A
  /// code with no family is not a family and does not break a stretch, which is
  /// the rule `analyse` applies. Two counts of the same thing must not disagree,
  /// or the pass would optimise a number the probe does not assert.
  int _familySwitchesOf(String doctorId) {
    var switches = 0;
    // Rule 44: "the part he starts with is the family he ended the previous
    // month on". A month that opens on the other family has turned at the
    // boundary, and that turn is a switch like any other - counting it here is
    // what makes the month before change the month.
    String? lastFamily = _familyEndedOn(doctorId);
    for (final date in dates) {
      final code = worked[dateKey(date)]?[doctorId];
      if (code == null) continue;
      final family = familyOf(config, code);
      if (lastFamily != null && family != null && family != lastFamily) {
        switches++;
      }
      if (family != null) lastFamily = family;
    }
    return switches;
  }

  /// The family a doctor's month opens on, which rule 44 says is the family he
  /// ended the previous month on.
  String? _openingFamilyOf(String doctorId) {
    for (final date in dates) {
      final code = worked[dateKey(date)]?[doctorId];
      if (code == null) continue;
      final family = familyOf(config, code);
      if (family != null) return family;
    }
    return null;
  }

  /// Rule 61: a preference is a hint, and this pass does not spend one.
  bool _keepsPreference(Doctor doctor, String code) {
    if (doctor.preferredCodes.isEmpty) return true;
    return doctor.preferredCodes.contains(code);
  }

  /// Rules 67 and 68 and the weekend: the day itself is not his to work.
  bool _mayTakeDay(Doctor doctor, DateTime date) {
    final key = dateKey(date);
    if (doctor.unavailableDates.contains(key)) return false;
    if (_away(doctor.id, key)) return false;
    if (_beforeStart(doctor.id, key)) return false;
    if (!doctor.worksOn(date.weekday, config.weekendDays)) {
      return false;
    }
    return true;
  }

  /// The reverse of [_countPlacement], for a post taken away rather than given.
  void _uncountPlacement(String key, String doctorId, String code) {
    final date = dateByKey[key];
    if (date != null && _isRestDay(date)) {
      restDays[doctorId] = (restDays[doctorId] ?? 1) - 1;
      totalRestDays--;
    }
    if (config.isNightShift(code)) {
      nightShifts[doctorId] = (nightShifts[doctorId] ?? 1) - 1;
      totalNightShifts--;
    }
  }

  /// The last code this doctor worked before [index], walking back over the
  /// days he did not work - which is the pair `stageValues` counts a family
  /// switch against. It stops at the start of the month, as the stage does: the
  /// month before is the previous month's count, not this one's.
  String? _lastWorkedCodeBefore(int index, String doctorId) {
    for (var i = index - 1; i >= 0; i--) {
      final code = worked[dateKey(dates[i])]?[doctorId];
      if (code != null) return code;
    }
    return null;
  }

  /// Rule 44: the family this doctor ended the previous month on, read from the
  /// tail of the month before that the engine already keeps for the run and
  /// rest limits. Null when there is no previous month or he worked none of it.
  String? _familyEndedOn(String doctorId) {
    final tail = history[doctorId] ?? const <String?>[];
    for (var i = tail.length - 1; i >= 0; i--) {
      final code = tail[i];
      if (code == null) continue;
      return familyOf(config, code);
    }
    return null;
  }

  /// The next code this doctor works after [index], over the days he does not
  /// work - the other side of the pair `stageValues` counts a switch on.
  String? _nextWorkedCodeAfter(int index, String doctorId) {
    for (var i = index + 1; i < dates.length; i++) {
      final code = worked[dateKey(dates[i])]?[doctorId];
      if (code != null) return code;
    }
    return null;
  }

  /// How many family switches one doctor's code change on [key] adds (positive)
  /// or removes (negative). Only the two pairs either side of the day can
  /// change, so this is cheap enough to run for every candidate of every move -
  /// which is what lets a repair PREFER the move that gathers without ever
  /// refusing the move that does not.
  int _switchDelta(String doctorId, String key, String? newCode) {
    final index = dateIndex[key];
    if (index == null) return 0;
    final before = worked[key]?[doctorId];
    final prev = _lastWorkedCodeBefore(index, doctorId);
    final next = _nextWorkedCodeAfter(index, doctorId);

    int pairs(String? code) {
      if (code == null) return 0;
      final family = familyOf(config, code);
      if (family == null) return 0;
      var n = 0;
      if (prev != null) {
        final f = familyOf(config, prev);
        if (f != null && f != family) n++;
      }
      if (next != null) {
        final f = familyOf(config, next);
        if (f != null && f != family) n++;
      }
      return n;
    }

    return pairs(newCode) - pairs(before);
  }

  /// The two halves of a candidate's score, kept apart because the CHOICE
  /// compares them in that order and always should have.
  ///
  /// [terms] are the things that describe the month: the load a doctor is owed,
  /// the block he would keep, the family he would hold, a pin, a preference.
  /// [draw] is the jitter, and it is noise - its whole job is to break a tie
  /// between two candidates the terms cannot separate.
  ///
  /// They used to be added together before the comparison, and that is the
  /// defect behind a month that meets every number and still scatters: the draw
  /// is worth up to 12 and the family term is worth about 2 on a fourteen-shift
  /// department, so the noise outvoted the family and the fill never saw the
  /// previous day. Adding them back together here would restore exactly that.
  ({double terms, double draw}) _scoreParts(
      DateTime date, String doctorId, String code) {
    final doctor = config.doctorById(doctorId)!;
    var score = 0.0;
    final key = dateKey(date);
    final index = dateIndex[key] ?? -1;

    // Keep blocks: same shift as yesterday, or tomorrow's pin. Rule 51 walks
    // arrangements with a different block length, so this is the pull the
    // attempt's bias moves.
    // The last code he worked before today, over the days he did not work, is
    // needed by both family terms below - and by the boundary term on the first
    // day of the month as well, which is why it is computed out here.
    final lastWorked = _lastWorkedCodeBefore(index, doctorId);
    var blockPart = 0.0;
    var familyPart = 0.0;
    var boundaryPart = 0.0;
    var pinPart = 0.0;
    if (index > 0) {
      final yesterday = worked[dateKey(dates[index - 1])]?[doctorId];
      if (yesterday == code) {
        blockPart = (blockBias == 1 ? 200 : (blockBias == 2 ? 60 : 120))
            .toDouble();
        score += blockPart;
      }
      // Rules 43 and 44, stage 3: gathering. Until this line nothing in the
      // placement read a family at all - the engine measured family switches
      // and ceiling-checked them, and `_score` had no term for them, so a
      // gathered month could only ever be found by luck and a rule that can
      // only be met by luck fails by luck.
      //
      // The weight is derived, not fixed: one shift of the load term below is
      // `55 / number`, so the penalty is one point under that for the LARGEST
      // number in the month. That makes it less than one shift of imbalance for
      // every doctor in the department, which is what rule 45 says must never
      // happen - a fixed 3 would hold only for numbers of eighteen or fewer and
      // would buy a shift of imbalance from a doctor on twenty-two.
      //
      // A department whose largest number reaches 55 gets 0 and the term does
      // nothing; that is the honest answer, not a reason to pick a bigger
      // number by hand. It is a starting weight, not a measured one: no Dart
      // toolchain here, so `tool/family_check.dart` prints the switches and the
      // stage values for the same department, and two trees are compared by
      // running it on each.
      // The comparison is against the last code he WORKED, not yesterday's,
      // because that is what the stage counts: `stageValues` walks the month and
      // skips the days a doctor holds no code, so a switch across a day off is a
      // switch. A penalty that only looked at yesterday would miss exactly the
      // switches a rota with days off produces - the term would be aimed at the
      // wrong pair rather than too small, and raising the number would not fix
      // it.
      if (familyPenalty > 0 && lastWorked != null && lastWorked != code) {
        final mine = familyOf(config, code);
        final theirs = familyOf(config, lastWorked);
        if (mine != null && theirs != null && mine != theirs) {
          // Rule 44: one stretch of each family, not an alternation. A doctor
          // who has already turned once pays double to turn again, so the month
          // turns where he has to and not wherever a post happens to fall. The
          // weight stays below one shift of the load term, because rule 45 puts
          // the numbers above gathering.
          final turns = _turnsSoFar(doctorId, index);
          familyPart = -(familyPenalty * (turns >= 1 ? 2 : 1)).toDouble();
          score += familyPart;
        }
      }
    }

    // THIS SITS OUTSIDE `if (index > 0)`, ON PURPOSE. Patch 10's note named the
    // gate as the cause - the family term could not reach a doctor's first
    // worked day - and then added its branch inside the same gate, so on the
    // first day of the month no family term voted at all and rule 44's opening
    // family was still decided by the jitter. A note that names a cause has to
    // say where the fix sits relative to that cause, or the next reader sees a
    // note naming the gate and a diff that never goes near it.
    // Rule 44's unconditional part: "the month turns on the family he ended
    // on". This is his first worked day of the month, so the pair that
    // matters is with the previous month, and nothing in the engine read that
    // boundary at all - the term above only prices a switch inside the month,
    // so the opening day was decided by the jitter and the month opened on
    // whichever family the draw happened to pick.
    //
    // The weight is 45: above the jitter's maximum of 12 so the draw cannot
    // overturn it, and below the load term's maximum of 55 so a doctor who is
    // owed the shift more can still take it. The cover and the numbers are
    // enforced before this is ever called - `_candidates` filters them - so
    // nothing here can buy a post or a number.
    //
    // 45 MUST NEVER BE RAISED ABOVE 55. The arithmetic, so the next person does
    // not have to redo it: on a fixture where every doctor is owed the same, the
    // load term is a constant and does not discriminate, so the choice is
    // jitter (0-12) against family, and 45 has 33 points of margin. On a
    // mixed-targets month load does discriminate - a doctor with full need
    // scores 55 and one with none scores 0 - and 45 on top leaves the owed
    // doctor ahead by ten either way, which is correct: a doctor owed a shift is
    // not a tie, and family is a tiebreak. A weight above 55 turns that
    // tiebreak into a preference for family over need, which is the unfairness
    // this engine exists to prevent. If a month ever shows a doctor owed a shift
    // losing it to family, LOWER this - never raise it.
    if (lastWorked == null) {
      final ended = _familyEndedOn(doctorId);
      if (ended != null) {
        final mine = familyOf(config, code);
        if (mine != null) {
          boundaryPart = (mine == ended ? 45 : -45).toDouble();
          score += boundaryPart;
        }
      }
    }

    if (index + 1 < dates.length) {
      final tomorrowPin = doctor.pins
          .where((p) => p.date == dateKey(dates[index + 1]))
          .map((p) => p.code)
          .toList();
      if (tomorrowPin.contains(code)) {
        pinPart = 60;
        score += pinPart;
      }
    }

    // Spread the load: whoever is furthest from their number goes first.
    final target = math.max(1, doctor.targetShifts);
    final loadPart = 55 * ((need[doctorId] ?? 0) / target);
    score += loadPart;

    if (doctor.preferredCodes.contains(code)) score += 25;

    // Weekend and holiday fairness: a holiday is counted like a weekend day
    // (rule 25), so the doctor who has had fewer of them goes first.
    if (_isRestDay(date)) {
      final mine = restDays[doctorId] ?? 0;
      final avg = totalRestDays / math.max(1, config.doctors.length);
      score += (avg - mine) * 8;
    }

    // Nights cost: keep night blocks few.
    final shift = config.shiftByCode(code);
    if (shift != null && config.isNightShift(code)) {
      final mine = nightShifts[doctorId] ?? 0;
      final avg = totalNightShifts / math.max(1, config.doctors.length);
      score -= (mine - avg) * 6;
    }

    // The draw is NOT added to the terms. See [_scoreParts]: it is returned
    // beside them so the choice can use it last, and only where the terms and
    // the family cost of the placement are equal.
    final jitterPart = rng.next() * 12;
    // Rule 44 diagnosis: RECORDING ONLY. Every term above is a local that was
    // added to `score` in the same order it always was, so a tree with this on
    // produces the same month as one with it off - the probe's first assertion
    // is that the month still generates, and nothing here changes a value.
    if (traceScores) {
      final traced = index <= 1 ||
          (lastWorked != null &&
              familyOf(config, lastWorked) != familyOf(config, code));
      if (traced) {
        scoreTrace.add('SCORE d$key $code $doctorId '
            'load=${loadPart.toStringAsFixed(2)} '
            'block=${blockPart.toStringAsFixed(1)} bias=$blockBias '
            'pin=${pinPart.toStringAsFixed(0)} '
            'family=${familyPart.toStringAsFixed(1)} '
            'fired=${familyPart != 0 ? 1 : 0} '
            'boundary=${boundaryPart.toStringAsFixed(0)} '
            'jitter=${jitterPart.toStringAsFixed(2)} '
            'terms=${score.toStringAsFixed(2)} '
            'score=${(score + jitterPart).toStringAsFixed(2)}');
      }
    }
    return (terms: score, draw: jitterPart);
  }

  /// Rule 44: how many times this doctor's month has already turned between
  /// families before [before], counted off the placements made so far. A month
  /// is one stretch of one family and one of the other, so the first turn is
  /// what he has to spend; a second one is the alternation the rule refuses.
  int _turnsSoFar(String doctorId, int before) {
    String? last;
    var turns = 0;
    final limit = before < 0 ? dates.length : before;
    for (var i = 0; i < limit && i < dates.length; i++) {
      final code = worked[dateKey(dates[i])]?[doctorId];
      if (code == null) continue;
      final family = familyOf(config, code);
      if (family == null) continue;
      if (last != null && last != family) turns++;
      last = family;
    }
    return turns;
  }

  int _countOn(String doctorId, bool Function(DateTime) dayFilter,
      {bool nightsOnly = false}) {
    var n = 0;
    for (final date in dates) {
      if (!dayFilter(date)) continue;
      final code = worked[dateKey(date)]?[doctorId];
      if (code == null) continue;
      if (nightsOnly && !config.isNightShift(code)) continue;
      n++;
    }
    return n;
  }



  void _assign(String key, String doctorId, Slot slot) {
    // Every doctor lands on a post through here, so the map learns it here: a
    // post in the month that the map does not carry the doctor for is the one
    // disagreement the whole rebuild exists to make impossible.
    slot.doctorId = doctorId;
    worked[key]![doctorId] = slot.code;
    need[doctorId] = (need[doctorId] ?? 0) - 1;
    _countPlacement(key, doctorId, slot.code);
  }

  /// After the greedy pass: fill what is left by moving a post off a doctor who
  /// is already working that day onto a free, eligible colleague.
  void _repair() {
    _syncNeed();
    for (var pass = 0; pass < 3; pass++) {
      var changed = false;
      for (final date in dates) {
        final key = dateKey(date);
        final slots = days[key]!;
        for (final slot in slots) {
          if (slot.doctorId != null) continue;
          for (final other in slots) {
            if (other.doctorId == null || other.pinned) continue;
            final holder = other.doctorId!;
            for (final doctor in config.doctors) {
              if (doctor.id == holder) continue;
              if ((need[doctor.id] ?? 0) <= 0) continue;
              if (worked[key]!.containsKey(doctor.id)) continue;
              if (!doctor.allows(other.code)) continue;
              if (doctor.unavailableDates.contains(key)) continue;
              if (!doctor.worksOn(date.weekday, config.weekendDays)) {
                continue;
              }
              if (!_restAllows(doctor, date, other.code)) continue;
              // Give the holder the open post if they may take it.
              if (!config.doctorById(holder)!.allows(slot.code)) continue;
              if (!_restAllows(config.doctorById(holder)!, date, slot.code)) continue;
              final code = other.code;
              other.doctorId = doctor.id;
              worked[key]![doctor.id] = code;
              need[doctor.id] = (need[doctor.id] ?? 0) - 1;
              need[holder] = (need[holder] ?? 0) + 1;
              slot.doctorId = holder;
              worked[key]![holder] = slot.code;
              need[holder] = (need[holder] ?? 0) - 1;
              changed = true;
              break;
            }
            if (slot.doctorId != null) break;
          }
        }
      }
      if (!changed) break;
    }
    _trimSurplus();
  }

  /// A doctor over their number gives a post back if a colleague under their
  /// number can take it on the same day. This is what pulls the month back to
  /// the department's numbers without breaking a rule.
  void _trimSurplus() {
    for (var pass = 0; pass < 3; pass++) {
      var changed = false;
      for (final date in dates) {
        final key = dateKey(date);
        for (final slot in days[key]!) {
          final holder = slot.doctorId;
          if (holder == null || slot.pinned) continue;
          if ((need[holder] ?? 0) >= 0) continue;
          for (final doctor in config.doctors) {
            if (doctor.id == holder) continue;
            if ((need[doctor.id] ?? 0) <= 0) continue;
            if (worked[key]!.containsKey(doctor.id)) continue;
            if (!doctor.allows(slot.code)) continue;
            if (doctor.unavailableDates.contains(key)) continue;
            if (!doctor.worksOn(date.weekday, config.weekendDays)) {
              continue;
            }
            if (!_restAllows(doctor, date, slot.code)) continue;
            worked[key]!.remove(holder);
            slot.doctorId = doctor.id;
            worked[key]![doctor.id] = slot.code;
            need[doctor.id] = (need[doctor.id] ?? 0) - 1;
            need[holder] = (need[holder] ?? 0) + 1;
            changed = true;
            break;
          }
        }
      }
      if (!changed) break;
    }
  }

  /// The four stages, measured on the month this attempt produced.
  ///
  /// Nothing here is a score: the values are handed to `selectByStages`, which
  /// applies them in order and lets no stage pay for another. The one thing the
  /// old comparison got wrong and this one cannot is what "filled" means: a
  /// post of the department's cover that nobody holds is a stage 0 loss, and a
  /// surplus post above the cover earns nothing here at all (rule 33: the
  /// surplus is not cover, and its fairness is measured on the extras
  /// themselves).
  MonthStageValues stageValues(YearLedger? ledger) {
    var numberGap = 0;
    for (final doctor in config.doctors) {
      numberGap += (_countOn(doctor.id, (x) => true) - doctor.targetShifts).abs();
    }
    final deviation = deviationOf(
      config: config,
      month: monthCounts(config, dates, worked),
      ledger: ledger,
    );
    var switches = 0;
    var misses = 0;
    for (final doctor in config.doctors) {
      // Rule 44 counts the turn at the boundary: a month that opens on the
      // other family has turned there, and the selection has to see it or the
      // month before never changes the month.
      String? last = _familyEndedOn(doctor.id);
      for (final date in dates) {
        final code = worked[dateKey(date)]?[doctor.id];
        if (code == null) continue;
        final family = familyOf(config, code);
        if (family != null) {
          if (last != null && family != last) switches++;
          last = family;
        }
        if (doctor.preferredCodes.isNotEmpty &&
            !doctor.preferredCodes.contains(code)) {
          misses++;
        }
      }
    }
    return MonthStageValues(
      coverUnfilled: coverUnfilled(),
      numberGap: numberGap,
      largestDeviation: deviation.largestScaled,
      totalDeviation: deviation.totalScaled,
      familySwitches: switches,
      preferenceMisses: misses,
    );
  }

  /// Posts of the department's cover that nobody holds, counted per code and
  /// per day. A day whose cover asks for two B and has one B open is one open
  /// cover post, whatever else the day holds: a supervision or administrative
  /// shift fills a cell and counts in the number, and covers nothing (rule 20).
  int coverUnfilled() {
    var open = 0;
    for (final date in dates) {
      final key = dateKey(date);
      final slots = days[key];
      if (slots == null) continue;
      final demanded = <String, int>{};
      for (final code in config.postsFor(date)) {
        demanded[code] = (demanded[code] ?? 0) + 1;
      }
      for (final entry in demanded.entries) {
        var held = 0;
        for (final slot in slots) {
          if (slot.code == entry.key && slot.doctorId != null) held++;
        }
        if (held < entry.value) open += entry.value - held;
      }
    }
    return open;
  }
}

/// One open post the order walks: the day, its key and the post itself.
class _Post {
  final DateTime date;
  final String key;
  final Slot slot;
  const _Post(this.date, this.key, this.slot);
}

/// A cover post nobody holds: the day, the code, and the doctors who could have
/// taken it. Read by the report; nothing is repaired from it.
class OpenCoverPost {
  final String date;
  final String code;
  final List<String> couldTake;

  /// Doctor id to the rule that refused him, for every doctor who still owed a
  /// shift on this post.
  final Map<String, String> blocked;
  const OpenCoverPost({
    required this.date,
    required this.code,
    required this.couldTake,
    this.blocked = const {},
  });
}

/// A doctor who ended the pass with capacity left: what is left of his number,
/// and the open posts he could have taken and did not.
class UnspentCapacity {
  final String doctorId;
  final int left;
  final List<String> couldTake;
  const UnspentCapacity({
    required this.doctorId,
    required this.left,
    required this.couldTake,
  });
}

/// One month's search, held between calls.
///
/// [step] runs one attempt and answers whether the search should go on;
/// [done] is how many have run; [total] is the budget the department's settings
/// allowed; [result] is the month, and only answers once [step] has said no.
class _Search {
  _Search(this.step, this.result, this.total, this.done, this.status);

  final bool Function() step;
  final MonthSchedule Function() result;
  final int total;
  final int Function() done;
  final GenerationStatus Function() status;
}
