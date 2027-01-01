import 'dart:convert';

import 'package:http/http.dart' as http;

import '../model/model.dart';
import 'generator.dart';
import 'ledger.dart';

/// Where a month comes from. The screens ask this, not a particular engine, so
/// the engine can be replaced without touching them.
abstract class MonthEngine {
  String get name;

  Future<MonthSchedule> generate(DepartmentConfig config, int year, int month,
      {int seed = 0,
      MonthSchedule? existing,
      MonthSchedule? previousMonth,
      YearLedger? ledger,
      DateTime? frozenUntil});
}

/// The offline fallback. It is a scaffold: it fills the grid greedily and
/// repairs it, and its months are marked provisional so nobody mistakes one for
/// the department's record.
class LocalGreedyEngine implements MonthEngine {
  const LocalGreedyEngine();

  @override
  String get name => solverVersion;

  @override
  Future<MonthSchedule> generate(DepartmentConfig config, int year, int month,
      {int seed = 0,
      MonthSchedule? existing,
      MonthSchedule? previousMonth,
      YearLedger? ledger,
      DateTime? frozenUntil}) async {
    final effective = seed == 0 ? year * 100 + month : seed;
    return RosterEngine(config,
            seed: effective,
            existing: existing,
            previousMonth: previousMonth,
            frozenUntil: frozenUntil,
            // Plan item 4: the fairness stages read the year's ledger when the
            // department has one, and the month alone when it does not.
            ledger: ledger)
        .generate(year, month);
  }
}

/// The real engine: CP-SAT on the server, pinned and seeded. It returns the
/// month in the app's own shape, so a month it makes is not provisional.
///
/// A solve is a job, not one long request: the client hands the month in, gets
/// an id back, and collects the answer when it is ready. A proxied zone cuts a
/// request at 125 seconds and a hard month can take minutes, so the shape of
/// the call is the difference between "slow" and "broken".
class RemoteEngine implements MonthEngine {
  final Uri endpoint;
  final Duration timeout;

  /// How often the client asks whether the solve is finished.
  final Duration pollInterval;
  final http.Client _client;

  /// Told the elapsed time on each poll, so a screen can say it is working.
  final void Function(Duration elapsed)? onProgress;

  /// How long the server may go without answering a poll before the wait ends.
  /// The whole-call budget is ten minutes, which is right for a solve that is
  /// working and far too long for one that is not: a head cannot tell the two
  /// apart on a spinner.
  final Duration silenceLimit;

  /// The whole budget for waking a sleeping host, across every 503 in one call.
  ///
  /// The loop below used to bound each wait and nothing else: five retries, each
  /// with a thirty-second POST behind it and a delay the server itself chose with
  /// no clamp at all. A host that asked for five minutes at a time bought about
  /// twenty-eight minutes in one call, and the store could then do the whole
  /// thing three times - eighty-four minutes of spinner, which is not a long
  /// wait but a hang. Every individual bound multiplied because no total one
  /// existed.
  ///
  /// The only cold start anyone has measured is 8.9 seconds, so ninety is ten
  /// times what has been seen: enough that a host which really is waking still
  /// answers, short enough that one which is not cannot hold the screen.
  final Duration wakeBudget;

  RemoteEngine(this.endpoint,
      {this.timeout = const Duration(seconds: 300),
      this.pollInterval = const Duration(milliseconds: 700),
      this.silenceLimit = const Duration(seconds: 45),
      this.wakeBudget = const Duration(seconds: 90),
      this.onProgress,
      http.Client? client})
      : _client = client ?? http.Client();

  @override
  String get name => 'server';

  /// The service's base address, with the job API's own path on the end. The
  /// owner hands in the base (`https://host`), and an address that already
  /// names /solve - as the deploy note first wrote it - still resolves here.
  Uri get _solveUri {
    final base = endpoint.toString().replaceAll(RegExp(r'/+$'), '');
    return Uri.parse(base.endsWith('/solve') ? base : '$base/solve');
  }

  /// The job lives beside the solve address: /solve/<id>.
  Uri _jobUri(String id) => Uri.parse('${_solveUri.toString()}/$id');

  /// The engine the server says it is running, or null when it cannot be asked.
  ///
  /// Never throws: an offline phone has no health to read, and a month is still
  /// allowed to be built by an engine that is proven current - which is only
  /// provable when this answers.
  Future<String?> fetchEngineDigest() async {
    final base = endpoint.toString().replaceAll(RegExp(r'/solve/?$'), '');
    try {
      final response = await _client
          .get(Uri.parse('$base/health'))
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return null;
      final body = jsonDecode(response.body);
      if (body is! Map) return null;
      final digest = body['engineDigest'] ?? body['sourceDigest'];
      return digest is String && digest.isNotEmpty ? digest : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<MonthSchedule> generate(DepartmentConfig config, int year, int month,
      {int seed = 0,
      MonthSchedule? existing,
      MonthSchedule? previousMonth,
      YearLedger? ledger,
      DateTime? frozenUntil}) async {
    final effective = seed == 0 ? year * 100 + month : seed;
    final carried = ledger == null
        ? null
        : {
            for (final doctor in config.doctors)
              doctor.id: ledger.of(doctor.id).nights,
          };
    // A fixed shift is a real thing a head sets: this doctor always takes the
    // first Friday, and the days already worked are fixed by rule 27. The
    // engine honours both as hard constraints under `fixedAssignments`, so one
    // department produces one month whichever engine ran.
    final fixed = <String, Map<String, String>>{};
    void pin(String date, String code, String doctorId) {
      fixed['$date|$code|$doctorId'] = {
        'date': date,
        'code': code,
        'doctorId': doctorId,
      };
    }

    for (final doctor in config.doctors) {
      for (final p in doctor.pins) {
        final parsed = DateTime.tryParse(p.date);
        if (parsed == null || parsed.year != year || parsed.month != month) {
          continue;
        }
        pin(dateKey(parsed), p.code, doctor.id);
      }
    }
    if (existing != null && frozenUntil != null) {
      final stop = DateTime(frozenUntil.year, frozenUntil.month, frozenUntil.day);
      for (final entry in existing.days.entries) {
        final parsed = DateTime.tryParse(entry.key);
        if (parsed == null || !parsed.isBefore(stop)) continue;
        for (final slot in entry.value) {
          final id = slot.doctorId;
          if (id == null) continue;
          pin(entry.key, slot.code, id);
        }
      }
    }

    String describeFixed() {
      if (fixed.isEmpty) return '';
      final first = fixed.values.first;
      final name = config.doctorById(first['doctorId'] ?? '')?.name ??
          first['doctorId'] ??
          '';
      return '${first['date']} · ${first['code']} · $name';
    }

    // Rule 33 as the department amended it: the flag on each code and the
    // ranked list of shift-and-day pairs travel to the engine as one object,
    // in the engine's own shape - distributable, order, weekday 1 = Monday to
    // 7 = Sunday. The app reshapes nothing.
    final distributable = [
      for (final c in config.shiftCodes)
        if (c.distributable) c.code,
    ];
    final order = [
      for (final row in config.rules.surplusOrder)
        {'code': row.code, 'weekday': row.weekday},
    ];
    final surplus = (distributable.isEmpty && order.isEmpty)
        ? null
        : {'distributable': distributable, 'order': order};

    // Rule 26, in his own shape: the card's DAYS win when they are set, and the
    // per-doctor availability applies only when the card names no days - "unless
    // the days there are already set". The two are alternatives, so when days is
    // non-empty perDoctor is not sent at all: sending both would invite a merge
    // the rule does not describe. The acceptance percentage travels unread - the
    // rules file says what it is a percentage of is not established, so neither
    // side decides its base.
    // Rule 35: the engine adds that overtime to a short month, so the ceiling
    // rises to meet the requirement while the requirement itself stays put.
    final overtimeDays = config.rules.overtimeDays;
    final overtimePerDoctor = <String, int>{
      for (final d in config.doctors)
        if (d.overtimeShifts > 0) d.id: d.overtimeShifts,
    };
    final overtime = (overtimeDays.isEmpty &&
            overtimePerDoctor.isEmpty &&
            config.rules.overtimeAcceptPercent == null)
        ? null
        : {
            if (overtimeDays.isNotEmpty)
              'days': overtimeDays
            else
              'perDoctor': overtimePerDoctor,
            if (config.rules.overtimeAcceptPercent != null)
              'acceptPercent': config.rules.overtimeAcceptPercent,
          };

    // The numbers are reduced here, once, for leave and contract dates. The
    // engine is told so, otherwise it reduces them a second time.
    final monthConfig = config
        .copyWith(doctors: [
          for (final d in config.doctors)
            d.copyWith(
              targetShifts: numberForMonth(d, existing?.terms, year, month,
                  prorate: config.prorateTarget),
            ),
        ])
        .toJson();
    monthConfig['rules'] = <String, dynamic>{
      ...(monthConfig['rules'] as Map).cast<String, dynamic>(),
      'targetsAlreadyProrated': true,
    };

    final started = DateTime.now();
    var resubmits = 0;
    Future<http.Response> postSolve() => _client
        .post(_solveUri,
            headers: const {'content-type': 'application/json'},
            body: jsonEncode({
              // Item 9: the numbers the solver is asked to hold the month to
              // are THIS month's, not the department's. A doctor whose contract
              // covers part of the month works the part, so his target is his
              // own number over the days he is here (his rule, 22 December
              // 2026 00:55:41). This path was un-pro-rated: it posted the flat
              // numbers, so the same department got one number from the server
              // and another from the offline fallback.
              //
              // Nothing in the solver model changes. It takes the number as
              // data and holds the month to it (`rota_model.js`: sum(terms) +
              // short - over == target), and rule 4 puts the numbers that
              // decide where a shift lands in the panel rather than in the
              // code. The app is the side that knows which month it is and who
              // has a contract.
              'config': monthConfig,
              'year': year,
              'month': month,
              'seed': effective,
              if (carried != null) 'carriedNights': carried,
              // Rule 16 and rule 41: the last shift each doctor worked before
              // this month, so a night run and the rest a shift owes are read
              // across the edge rather than starting from nothing on the 1st.
              'lastShift': lastShiftPayload(config, previousMonth),
              if (fixed.isNotEmpty)
                'fixedAssignments': fixed.values.toList(),
              if (surplus != null) 'surplus': surplus,
              if (overtime != null) 'overtime': overtime,
            }))
        .timeout(const Duration(seconds: 30));

    var accepted = await postSolve();
    // A host that is not ready says so: 503 with the engine's own
    // {"status":"waking"} and the interval to wait. That is the engine asking
    // to be asked again, not a failure - treating it as one dropped a cold
    // department onto the offline scaffold and saved a provisional month where
    // a real one was seconds away.
    final wakeStarted = DateTime.now();
    var waking = 0;
    while (accepted.statusCode == 503 && waking < 5) {
      final left = wakeBudget - DateTime.now().difference(wakeStarted);
      if (left <= Duration.zero) break;
      waking++;
      // What the server asks for is clamped to what is left of the budget: a
      // host asking for five minutes does not get five minutes out of a ninety
      // second allowance.
      final asked = _retryAfter(accepted) ?? const Duration(seconds: 5);
      await Future<void>.delayed(asked > left ? left : asked);
      if (DateTime.now().difference(wakeStarted) >= wakeBudget) break;
      accepted = await postSolve();
    }
    if (accepted.statusCode == 503) {
      // The budget, not the retry count, is what ends this. Retryable on
      // purpose: the store may spend one more budget, which makes the worst
      // case two of these instead of one and gives a host that really is waking
      // a second chance. The sentence claims nothing about why, because the
      // client does not know why.
      throw const EngineUnavailable(
          'the engine did not wake in time, so the month was not built',
          retryable: true,
          wakeBudgetSpent: true);
    }
    if (accepted.statusCode == 400) {
      // The reason is the whole point of a refusal: a body that is json names it
      // in `error`, and a body that is empty must say so rather than leave the
      // screen with a sentence that explains nothing.
      final said = _engineReason(accepted.body);
      final why = said.isEmpty
          ? 'the engine refused this month and sent no reason (HTTP 400, '
              '${accepted.body.length} bytes)'
          : said;
      // A 400 is the engine answering and refusing this request, not a host
      // that could not be reached: the route ends here and the head reads the
      // engine's own sentence. The fixed shift is named only when the request
      // carried one. With none, the old text claimed a fixed shift that did not
      // exist, and building that sentence threw on the empty map - so the
      // engine's reason was lost and the month was quietly built offline.
      throw EngineRefused(fixed.isEmpty
          ? why
          : 'a fixed shift cannot hold: ${describeFixed()} ($why)');
    }
    if (accepted.statusCode != 200 && accepted.statusCode != 202) {
      throw EngineUnavailable('server said ${accepted.statusCode}');
    }
    var handedIn = jsonDecode(accepted.body) as Map<String, dynamic>;
    var jobId = handedIn['jobId'] as String?;
    if (jobId == null) {
      // A server that answers the solve in one request is still accepted.
      return provenMonth(config, year, month, handedIn, existing?.terms);
    }
    var lastAnswer = DateTime.now();
    while (DateTime.now().difference(started) < timeout) {
      await Future<void>.delayed(pollInterval);
      onProgress?.call(DateTime.now().difference(started));
      final http.Response poll;
      try {
        poll = await _client
            .get(_jobUri(jobId!))
            .timeout(const Duration(seconds: 30));
        lastAnswer = DateTime.now();
      } on Object {
        // A dropped poll is not a failed solve, but a server that has stopped
        // answering altogether is not a solve either. The budget is ten
        // minutes; nobody watching a spinner can tell ten minutes of work from
        // ten minutes of nothing, so silence gets its own, much shorter,
        // bound.
        if (DateTime.now().difference(lastAnswer) > silenceLimit) {
          throw const EngineUnavailable(
              'the server stopped answering, so the month was not built',
              retryable: false);
        }
        continue;
      }
      if (poll.statusCode == 404) {
        // The container keeps jobs in memory for ten minutes and a restart
        // drops them: hand the same month in again, once, rather than calling
        // a lost job a failed solve.
        if (resubmits >= 1) {
          // The server has lost this job twice: its container was replaced
          // while the month was being built. Handing the same month in a third
          // time is another ten minutes of spinner for the same nothing.
          throw const EngineUnavailable(
              'the server no longer has this job, so nothing was built',
              retryable: false);
        }
        resubmits++;
        accepted = await _client
            .post(_solveUri,
                headers: const {'content-type': 'application/json'},
                body: jsonEncode({
                  // The same numbers as the first hand-in, never the records.
                  'config': monthConfig,
                  'year': year,
                  'month': month,
                  'seed': effective,
                  if (carried != null) 'carriedNights': carried,
                  // Rule 16 and rule 41: the last shift each doctor worked
                  // before this month, so a night run and the rest a shift owes
                  // are read across the edge rather than from nothing on the
                  // 1st.
                  'lastShift': lastShiftPayload(config, previousMonth),
                  if (fixed.isNotEmpty)
                    'fixedAssignments': fixed.values.toList(),
                  if (surplus != null) 'surplus': surplus,
                  if (overtime != null) 'overtime': overtime,
                }))
            .timeout(const Duration(seconds: 30));
        if (accepted.statusCode == 404) {
          // Handing the same month back and being told the server has no such
          // job either is the same answer as losing it: the container went, and
          // asking a third time is another wait for the same nothing.
          throw const EngineUnavailable(
              'the server no longer has this job, so nothing was built',
              retryable: false);
        }
        if (accepted.statusCode != 200 && accepted.statusCode != 202) {
          throw EngineUnavailable('server said ${accepted.statusCode} on resubmit');
        }
        handedIn = jsonDecode(accepted.body) as Map<String, dynamic>;
        jobId = handedIn['jobId'] as String?;
        if (jobId == null) {
          return provenMonth(config, year, month, handedIn, existing?.terms);
        }
        continue;
      }
      if (poll.statusCode != 200) continue;
      final body = jsonDecode(poll.body) as Map<String, dynamic>;
      final status = body['status'];
      if (status == 'running') continue;
      if (status == 'error') {
        final why = (body['error'] ?? '').toString().trim();
        // A ValueError is the engine's decision about this month (rest, run
        // length or the numbers); anything else is the host failing. The first
        // ends the route with its reason, the second moves to the next engine.
        if (why.startsWith('ValueError')) {
          throw EngineRefused(fixed.isEmpty
              ? why
              : '$why · a fixed shift was set at ${describeFixed()}');
        }
        throw EngineUnavailable(fixed.isEmpty
            ? (why.isEmpty ? 'the solve failed and said nothing' : why)
            : '$why · a fixed shift was set at ${describeFixed()}');
      }
      final result = body['result'];
      if (result is! Map) {
        // The service now keeps jobs in a database, so a job whose container
        // died comes back as a word rather than a 404. Either way it is gone,
        // and the screen is told which of the two happened instead of a status
        // code.
        final failed = status == 'failed';
        final lost = status == 'gone' || status == 'unknown' || status == 'lost';
        throw EngineUnavailable(
            failed
                ? 'the server reported this job as failed, so nothing was built'
                : lost
                    ? 'the server no longer has this job, so nothing was built'
                    : 'the server sent no month',
            retryable: !(failed || lost));
      }
      return provenMonth(config, year, month,
          result.cast<String, dynamic>(), existing?.terms);
    }
    throw const EngineUnavailable('the solve did not finish in time');
  }
}

/// The engine's own sentence from a refusal body, never empty.
///
/// The server answers a refused request with json - {"error": "..."} - and a
/// proxy in front of it can answer with nothing at all. Both used to reach the
/// screen as the same empty string, so a refusal the engine understood arrived
/// as "The month could not be built" with nothing after it.
String _engineReason(String body) {
  final raw = body.trim();
  if (raw.isEmpty) return '';
  try {
    final j = jsonDecode(raw);
    if (j is Map) {
      for (final k in const ['error', 'message', 'detail', 'reason']) {
        final v = j[k];
        if (v is String && v.trim().isNotEmpty) return v.trim();
      }
    }
  } on Object {
    // not json: the body itself is the sentence
  }
  return raw.length > 400 ? raw.substring(0, 400) : raw;
}

/// How long the engine asked to be left alone, from its Retry-After header or
/// its own {"retryAfterSeconds": n} body. Null when it said neither, and the
/// caller waits its own default.
Duration? _retryAfter(http.Response response) {
  final header = response.headers['retry-after'];
  final seconds = header == null ? null : int.tryParse(header.trim());
  if (seconds != null && seconds >= 0) return Duration(seconds: seconds);
  try {
    final body = jsonDecode(response.body);
    if (body is Map) {
      final n = body['retryAfterSeconds'];
      if (n is num && n >= 0) return Duration(seconds: n.round());
    }
  } on Object {
    // a body that is not json says nothing about when to come back
  }
  return null;
}

/// Thrown when the server cannot be reached or refuses. The caller falls back to
/// the provisional engine and says so, rather than failing the department.
class EngineUnavailable implements Exception {
  final String message;

  /// Whether asking again could plausibly answer. A host that is waking is
  /// worth asking again; a job the server has lost is not - the same request
  /// handed in again after a restart is the same wait for the same nothing,
  /// and a screen that retries it three times sits on a spinner for half an
  /// hour. The head pressed generate at 06:58 on 31 December and watched a
  /// dead button until he reloaded the page.
  final bool retryable;

  /// True when this ending spent the whole budget for waking a sleeping host.
  /// It stays retryable - a host that is genuinely waking gets one more budget -
  /// but the store caps it at that second attempt, so the worst case is two
  /// budgets rather than three.
  final bool wakeBudgetSpent;
  const EngineUnavailable(this.message,
      {this.retryable = true, this.wakeBudgetSpent = false});
  @override
  String toString() => message;
}

/// The engine answered and refused this request: the month contradicts itself,
/// so no other engine is asked to invent one. Carries the engine's own words,
/// which are what the head is shown.
class EngineRefused implements Exception {
  final String message;
  const EngineRefused(this.message);
  @override
  String toString() => message;
}

/// Builds the app's month from the server's answer: the assignments, the solver
/// version, the status and the seed travel with it.
/// Why an engine's answer is not a month, or null when it is one.
///
/// The head's decision of 30 December 2026 22:38, which replaced the proof
/// gate this function used to carry:
///
///   1. a month with `clean == true` is accepted, even when the engine calls it
///      FEASIBLE rather than OPTIMAL;
///   2. a month with `clean == false` is kept as a draft and carries what it
///      broke (the breaches and the uncovered posts), and approval is the
///      head's;
///   3. `proven` is not a condition of acceptance: when the engine sends it, it
///      travels with the month and is shown, and it never decides;
///   4. the wait is capped at 300 seconds;
///   5. the only refusal is the engine's own (a ValueError, refused where it
///      arrives).
///
/// What stays refused is the one case the gate was written for: an answer that
/// carries no month at all. A stopped solve comes back as a structurally valid
/// result with an empty assignment list, and turning that into a schedule used
/// to produce a month with every post open - saved, exported and circulated as
/// if it were the department's rota. The failure that looks like work is worse
/// than the failure that looks like a failure. A body with no `assignments` is
/// that failure; a body with assignments is a month, whatever it is called.
String? unprovenRefusal(Map<String, dynamic> result) {
  final assignments = result['assignments'];
  if (assignments is List && assignments.isNotEmpty) return null;
  final reason = (result['reason'] as String?)?.trim();
  if (reason != null && reason.isNotEmpty) return reason;
  final status = (result['status'] as String?)?.trim();
  if (status != null && status.isNotEmpty) {
    return 'the engine did not prove this month (status $status)';
  }
  return 'the engine did not prove this month';
}

/// The month a proven answer carries, or a refusal that ends the route.
///
/// Nothing is saved on the refusal: the head reads the engine's own sentence,
/// and the month he had before is the month he keeps.
MonthSchedule provenMonth(DepartmentConfig config, int year, int month,
    Map<String, dynamic> body, [MonthTerms? terms]) {
  final refusal = unprovenRefusal(body);
  if (refusal != null) throw EngineRefused(refusal);
  return scheduleFromServer(config, year, month, body, terms);
}

MonthSchedule scheduleFromServer(DepartmentConfig config, int year, int month,
    Map<String, dynamic> body, [MonthTerms? terms]) {
  final assignments =
      (body['assignments'] as List? ?? const []).cast<Map<String, dynamic>>();
  final days = <String, List<Slot>>{};
  final n = DateTime(year, month + 1, 0).day;
  for (var d = 1; d <= n; d++) {
    final key = dateKey(DateTime(year, month, d));
    final posts = config.postsFor(DateTime(year, month, d));
    days[key] = [for (final code in posts) Slot(code: code)];
  }
  for (final a in assignments) {
    final key = a['date'] as String;
    final code = a['code'] as String;
    final doctorId = a['doctorId'] as String?;
    final slots = days[key];
    if (slots == null) continue;
    var placed = false;
    for (final s in slots) {
      if (s.code == code && s.doctorId == null) {
        s.doctorId = doctorId;
        placed = true;
        break;
      }
    }
    if (!placed) slots.add(Slot(code: code, doctorId: doctorId));
  }
  final counts = <String, int>{};
  for (final d in config.doctors) {
    counts[d.id] = 0;
  }
  var filled = 0;
  var required = 0;
  for (final slots in days.values) {
    for (final s in slots) {
      required++;
      if (s.doctorId != null) {
        filled++;
        counts[s.doctorId!] = (counts[s.doctorId!] ?? 0) + 1;
      }
    }
  }
  // Item 9: the numbers this month was solved to are the month's, not the
  // department's - a doctor whose contract covers part of it is asked for the
  // part. The server is handed the same numbers by the request; this is the
  // local reading of the month it sent back.
  final targets = {
    for (final d in config.doctors)
      d.id: numberForMonth(d, terms, year, month,
          prorate: config.prorateTarget)
  };
  final capacity = config.doctors.fold<int>(
      0,
      (s, d) =>
          s +
          numberForMonth(d, terms, year, month,
              prorate: config.prorateTarget));
  final ruleCover = coverageRequirement(config, year, month);
  // The engine reports where the surplus went and how evenly; when it does, its
  // numbers are the record, because it placed the posts.
  final engineSurplus = body['surplusPerDay'];
  var placedSurplus = required > ruleCover ? required - ruleCover : 0;
  if (engineSurplus is Map) {
    var total = 0;
    for (final v in engineSurplus.values) {
      if (v is num) total += v.toInt();
    }
    placedSurplus = total;
  }
  final unplacedSurplus = (body['surplusUnplaced'] as num?)?.toInt() ?? 0;
  // Rev d: what each row of the order placed, and what the fallback placed.
  // The engine's numbers are the record; nothing here is recomputed from the
  // grid, because two calculations that disagree are worse than one missing.
  final rowPlaced = <int>[];
  final rawRows = body['surplusOrder'];
  if (rawRows is List) {
    for (final row in rawRows) {
      if (row is Map) {
        final n = row['placed'] ?? row['count'] ?? row['posts'] ?? 0;
        rowPlaced.add(n is num ? n.toInt() : 0);
      }
    }
  }
  final fallbackPlaced = (body['surplusFallback'] as num?)?.toInt() ?? 0;
  // Rules 26 and 35: what the engine did with the overtime card. Its numbers
  // are the record - the app does not recount the placements from the grid,
  // because two calculations that disagree are worse than one missing.
  final overtimeBlock = body['overtime'];
  var overtimePlaced = 0;
  var overtimeGap = 0;
  var overtimeUnfilled = 0;
  final overtimeRefusals = <String>[];
  if (overtimeBlock is Map) {
    final placed = overtimeBlock['placed'];
    if (placed is List) {
      overtimePlaced = placed.length;
    } else if (placed is num) {
      overtimePlaced = placed.toInt();
    }
    overtimeGap = (overtimeBlock['gap'] as num?)?.toInt() ?? 0;
    overtimeUnfilled = (overtimeBlock['unfilled'] as num?)?.toInt() ?? 0;
    final refused = overtimeBlock['refused'];
    if (refused is List) {
      for (final r in refused) {
        if (r is! Map) continue;
        final id = r['doctorId'] as String?;
        final name = config.doctorById(id ?? '')?.name ?? (id ?? '');
        final reason = (r['reason'] ?? r['why'] ?? 'no reason given').toString();
        overtimeRefusals.add('$name: $reason');
      }
    }
  }
  // HIS LOUDEST COMPLAINT, CHECKED RATHER THAN TRUSTED: a number he set must not
  // come back as a different number. The engine's numbers are the record for
  // what it placed, but the app does not accept them silently when they exceed
  // the doctors' own numbers - a month that over-assigns says so instead of
  // looking finished. This is a report, never a correction: nothing is trimmed.
  final overTargets = <String>[];
  for (final doctor in config.doctors) {
    final got = counts[doctor.id] ?? 0;
    // Against the month's number, the same one the month was solved to: a
    // joiner measured against the flat number is reported over his number for
    // doing the part he was asked for.
    final number = targets[doctor.id] ?? doctor.targetShifts;
    if (got > number) {
      overTargets.add('${doctor.name}: $got against $number');
    }
  }
  final engineOver = body['over'];
  var overPosts = 0;
  if (engineOver is Map) {
    for (final v in engineOver.values) {
      if (v is num) overPosts += v.toInt();
    }
  } else if (engineOver is num) {
    overPosts = engineOver.toInt();
  }
  final notes = <ReportNote>[];
  for (final line in overTargets) {
    notes.add(ReportNote('overTarget', {'detail': line}));
  }
  if (overPosts > 0) {
    notes.add(ReportNote('overPosts', {'value': overPosts}));
  }
  // Rule 26's first clause: the warning states how many shifts are missing, and
  // the number is the engine's, not a recount of the grid.
  if (overtimeGap > 0) {
    notes.add(ReportNote('overtimeGap', {'value': overtimeGap}));
  }
  if (overtimePlaced > 0) {
    notes.add(ReportNote('overtimePlaced', {'value': overtimePlaced}));
  }
  // Rule 32: what no card could cover is reported and left empty, never taken
  // out of the requirement.
  if (overtimeUnfilled > 0) {
    notes.add(ReportNote('overtimeUnfilled', {'value': overtimeUnfilled}));
  }
  // Rule 26: a doctor who cannot take one is refused with the reason, not
  // silently skipped - so every refusal the engine reports becomes a note.
  for (final refusal in overtimeRefusals) {
    notes.add(ReportNote('overtimeRefused', {'detail': refusal}));
  }
  final gap = body['surplusFairnessGap'];
  if (gap is Map) {
    final days = (gap['days'] as num?)?.toInt() ?? 0;
    final shifts = (gap['shifts'] as num?)?.toInt() ?? 0;
    if (days > 1 || shifts > 1) {
      notes.add(ReportNote('surplusFairness', {'days': days, 'shifts': shifts}));
    }
  }
  if (unplacedSurplus > 0) {
    notes.add(ReportNote('shortOfNumbers', {'value': unplacedSurplus}));
  }
  // The head's decision of 30 December 2026 22:38, point 2: a month the engine
  // did not call clean is kept as a draft and carries what it broke. The
  // breaches are the engine's own words, and the uncovered count is the
  // engine's number - nothing here is recounted from the grid.
  // The engine sends each breach as a map. Read it as a sentence, so the screen
  // names the doctor and the day instead of printing the map.
  final engineBreaches = [
    for (final b in (body['breaches'] as List? ?? const []))
      if (b is Map)
        [
          if (b['date'] != null) '${b['date']}',
          if (b['doctorId'] != null)
            config.doctorById('${b['doctorId']}')?.name ?? '${b['doctorId']}',
          '${b['detail'] ?? ''}',
          if (b['rule'] != null) '(rule ${b['rule']})',
        ].join(' · ')
      else
        '$b',
  ];
  final uncoveredCount = (body['uncoveredCount'] as num?)?.toInt() ??
      ((body['uncovered'] as List?)?.length ?? 0);
  if (body['clean'] == false) {
    notes.add(ReportNote('draftBrokeRules', {
      'breaches': engineBreaches.length,
      'uncovered': uncoveredCount,
    }));
  }
  return MonthSchedule(
    year: year,
    month: month,
    days: days,
    report: GenerationReport(
      required: required,
      filled: filled,
      perDoctor: counts,
      targets: targets,
      capacity: capacity,
      baseRequirement: ruleCover,
      requirement: ruleCover,
      notes: notes,
      surplusPlaced: placedSurplus,
      surplus: capacity > ruleCover ? capacity - ruleCover : 0,
      surplusUnplaced: unplacedSurplus,
      surplusRowPlaced: rowPlaced,
      surplusFallback: fallbackPlaced,
      shortfall: ruleCover > capacity ? ruleCover - capacity : 0,
      breaches: engineBreaches,
    ),
    seed: (body['seed'] as num?)?.toInt() ?? 0,
    solverVersion: (body['solverVersion'] as String?) ?? 'server',
    provisional: false,
    // Rules 18, 8 and 66 travel with a server-built month exactly as they do
    // with a local one: the numbers it was given, the settings it was solved
    // against, and the version those settings were.
    terms: MonthTerms(
      numbers: {
        for (final d in config.doctors)
          d.id: numberForMonth(d, terms, year, month,
              prorate: config.prorateTarget)
      },
      // Rule 73 item 4: the numbers above are already prorated for joining and
      // absence, so they cannot also be the base a leave prorates - the base
      // is the department's own number.
      baseNumbers: {
        for (final d in config.doctors) d.id: d.targetShifts
      },
      settings: config.toJson(),
      settingsVersion: config.settingsVersion,
      takenAt: DateTime.now().toIso8601String(),
    ),
  );
}

/// Rule 16 and rule 41: what each doctor last worked in the month before this
/// one - the date, the code, the moment that shift ended, and how long the run
/// he ended the month on is.
///
/// The source is the previous month's saved roster, never a guess. Four states
/// are kept apart instead of collapsed into one:
///
///  * no previous month is saved, so the whole map is null and the request says
///    it does not know;
///  * the previous month is saved and this doctor worked nothing in it, so his
///    entry is null - he carries no shift into this month;
///  * the previous month is saved and he worked, so his entry is the last of
///    those shifts with the end time a rest check needs, plus the length of the
///    run of working days and of nights that ended the month;
///  * that run reaches the saved month's own first day, so its length is only a
///    lower bound - the run may have begun before the month we hold. The entry
///    says so rather than reporting a minimum as the count.
///
/// A code the department no longer defines keeps its date and its code and
/// carries no end: the shift happened, and its hours are not knowable here.
Map<String, dynamic>? lastShiftPayload(
    DepartmentConfig config, MonthSchedule? previousMonth) {
  if (previousMonth == null) return null;
  final byCode = {for (final code in config.shiftCodes) code.code: code};
  final rules = config.rules;
  // Rule 19: a code is a night by the department's own window, not by a flag.
  bool isNight(String code) {
    final info = byCode[code];
    if (info == null) return false;
    // R-44 and G-25: a night is decided by the start time alone. There is no
    // window with an end, so a code that starts before the night start is not a
    // night however far into the small hours it runs.
    return info.startMin >= rules.nightStartMin;
  }

  final dates = previousMonth.days.keys.toList()..sort();
  final out = <String, dynamic>{};
  for (final doctor in config.doctors) {
    List<Slot> slotsOn(String date) => [
          for (final slot in previousMonth.days[date] ?? const <Slot>[])
            if (slot.doctorId == doctor.id) slot,
        ];
    Map<String, dynamic>? last;
    String? lastEnd;
    for (final date in dates) {
      for (final slot in slotsOn(date)) {
        final code = byCode[slot.code];
        final end = code == null ? null : shiftEnd(date, code);
        // Two shifts on one day: the last one is the later end, and a shift
        // whose end cannot be known never displaces one whose end can.
        if (last != null && lastEnd != null) {
          if (end == null) continue;
          if (end.compareTo(lastEnd) <= 0) continue;
        }
        last = {'date': date, 'code': slot.code, 'end': end};
        lastEnd = end;
      }
    }
    if (last == null) {
      out[doctor.id] = null;
      continue;
    }
    // Rule 38, with rule 16: consecutive working days and consecutive nights
    // are capped, and a run that crosses the month edge is one run rather than
    // two. The cap can only be checked if the length of the run that ended the
    // month travels with the request, so it is measured here from the same
    // saved roster as the last shift.
    var workRun = 0;
    var nightRun = 0;
    var workOpen = true;
    var nightOpen = true;
    for (final date in dates.reversed) {
      if (!workOpen && !nightOpen) break;
      final slots = slotsOn(date);
      if (workOpen) {
        if (slots.isNotEmpty) {
          workRun++;
        } else {
          workOpen = false;
        }
      }
      if (nightOpen) {
        if (slots.any((slot) => isNight(slot.code))) {
          nightRun++;
        } else {
          nightOpen = false;
        }
      }
    }
    last['trailingNights'] = nightRun;
    last['trailingWorkDays'] = workRun;
    // A run still counting on the saved month's first day may have begun
    // before it: the number is a floor, and the request says so.
    last['trailingAtLeast'] = workOpen || nightOpen;
    out[doctor.id] = last;
  }
  return out;
}

/// When a shift ends, as a local date-time: `2027-01-01T07:00`.
///
/// A shift whose end is at or before its start runs past midnight, so its end
/// belongs to the next day - which is exactly the fact a rest check across the
/// month edge needs.
String shiftEnd(String date, ShiftCode code) {
  final day = DateTime.parse(date);
  var end = DateTime(day.year, day.month, day.day, 0, code.endMin);
  if (code.endMin <= code.startMin) {
    end = end.add(const Duration(days: 1));
  }
  String two(int v) => v.toString().padLeft(2, '0');
  return '${end.year}-${two(end.month)}-${two(end.day)}'
      'T${two(end.hour)}:${two(end.minute)}';
}
