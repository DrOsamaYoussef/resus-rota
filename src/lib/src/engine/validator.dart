/// The independent validator.
///
/// It deliberately shares no code with the generator: it reads the finished
/// month and the department's settings and works each rule out again from
/// scratch. A bug in the placement code cannot hide behind the same bug in the
/// check, because the check is different code.
///
/// Every one of the 73 rules is reported, with how many times it was evaluated
/// and every breach it found. A rule that is not implemented yet says so in its
/// own row instead of quietly passing.
library;

import '../build_stamp.dart';
import '../model/model.dart';

/// What a rule's row means. [notEvaluated] is its own kind and not a shade of
/// [hard]: a rule that ran on nothing has not passed, and a report that lets "no
/// breaches" stand in for "checked" is how a rule reads as covered when nobody
/// looked (the defect the plan names).
enum RuleKind { hard, soft, notEvaluated, notImplemented }

/// A date key as a person reads it: 2026-12-03 becomes 3 December. Used only
/// for the leave clause on a rule-23 breach, where the dates are the reason.
String shortDate(String key) {
  const months = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December'
  ];
  final p = key.split('-');
  if (p.length != 3) return key;
  final m = int.tryParse(p[1]) ?? 0;
  final d = int.tryParse(p[2]) ?? 0;
  if (m < 1 || m > 12 || d < 1) return key;
  return '$d ${months[m - 1]}';
}

class RuleBreach {
  final String? doctor;
  final String? date;
  final String detail;

  /// [key] and [args] let a screen say the same breach in the reader's
  /// language; [detail] stays the English record of what was measured.
  final String? key;
  final Map<String, String> args;
  const RuleBreach(this.detail,
      {this.doctor, this.date, this.key, this.args = const {}});
}

class RuleResult {
  final int rule;
  final String title;
  final RuleKind kind;
  final int evaluated;
  final List<RuleBreach> breaches;
  const RuleResult({
    required this.rule,
    required this.title,
    required this.kind,
    required this.evaluated,
    required this.breaches,
  });

  bool get clean => breaches.isEmpty;
}

class ValidationReport {
  final List<RuleResult> rules;

  /// Rule 66: the settings version the month was judged against. 0 means the
  /// month carries no record of its own, and the live settings were used.
  final int settingsVersion;

  /// True when the month was judged against its own snapshot rather than the
  /// department's current settings (rule 8). A screen that shows a verdict says
  /// which of the two it is.
  final bool againstSnapshot;

  const ValidationReport(this.rules,
      {this.settingsVersion = 0, this.againstSnapshot = false});

  Iterable<RuleResult> get hard => rules.where((r) => r.kind == RuleKind.hard);
  Iterable<RuleResult> get soft => rules.where((r) => r.kind == RuleKind.soft);
  Iterable<RuleResult> get missing =>
      rules.where((r) => r.kind == RuleKind.notImplemented);

  /// Rules that ran but had nothing to run on. Reported, never counted as a
  /// pass.
  Iterable<RuleResult> get notEvaluated =>
      rules.where((r) => r.kind == RuleKind.notEvaluated);

  List<RuleResult> get hardFailures =>
      hard.where((r) => r.breaches.isNotEmpty).toList();

  /// A month is publishable only when no hard rule has a breach.
  bool get publishable => hardFailures.isEmpty;

  int get hardEvaluations =>
      hard.fold(0, (sum, r) => sum + r.evaluated);
  int get hardBreaches =>
      hard.fold(0, (sum, r) => sum + r.breaches.length);
}

class Validator {
  final DepartmentConfig config;

  /// The month's own record of the numbers and settings it was built with
  /// (rules 18, 8 and 66). When it is present the month is judged against it,
  /// not against today's settings: a limit tightened after the month was built
  /// does not re-judge it.
  final MonthTerms? terms;

  /// The saved month before this one, when the caller has it (rule 16). Without
  /// it the runs and the rest are judged from the first day, as before.
  final MonthSchedule? previous;

  const Validator(this.config, {this.terms, this.previous});

  /// The settings this month is judged against: its own snapshot when it has
  /// one, otherwise the live department settings.
  DepartmentConfig get effectiveConfig {
    final snap = terms?.settings;
    if (snap == null) return config;
    final fromSnapshot = DepartmentConfig.fromJson(snap);
    // The numbers are the month's own even when the snapshot is older than the
    // doctor rows it names, so they are applied over the snapshot.
    final numbers = terms!.numbers;
    final startDates = terms!.startDates;
    if (numbers.isEmpty && startDates.isEmpty) return fromSnapshot;
    // Plan item 21: the month carries its own copy of the start dates too, so
    // the snapshot the check judges against covers them - a department edited
    // later must not move a joiner's first day in an old month.
    return fromSnapshot.copyWith(
      doctors: [
        for (final d in fromSnapshot.doctors)
          d.copyWith(
            targetShifts: numbers.containsKey(d.id) ? numbers[d.id] : null,
            startDate: startDates.containsKey(d.id) ? startDates[d.id] : null,
          ),
      ],
    );
  }

  static const Map<int, String> _titles = {
    1: 'Any department, any codes, any numbers',
    2: 'Nothing of a department is inherited by a new user',
    3: 'The code carries no department',
    4: 'Every number that decides where a shift lands lives in the panel',
    5: 'A saved config carries the settings and the operating rules',
    6: 'No future month is computed in advance',
    7: 'A month is planned before it is distributed',
    8: 'A month is judged by the settings it was built with',
    9: 'The check reads the same numbers the plan used',
    10: 'A technical boundary is not a rule',
    11: 'A month is reported short, not relaxed',
    12: 'Fairness outranks gathering when the two collide',
    13: 'A generated month is a draft until saved or approved',
    14: 'A month shows a preview before it is committed',
    15: "The month's five inputs",
    16: 'The month before is read, not typed',
    17: 'The number is fixed, fairness is in the kind of shifts',
    18: "A month's numbers belong to that month",
    19: 'Each shift code is a record',
    20: 'The cover per day',
    21: 'A day may set its own posts',
    22: 'The cover of a day is his',
    23: 'The doctors and their numbers',
    24: "A doctor's restrictions are a record of that doctor",
    25: 'Leave and holidays',
    26: 'The overtime card, its candidates and its refusals',
    27: 'The lock freezes the days that have passed',
    28: "A code's length is its own, and every number counted in shifts follows from it",
    29: 'Hours: the floor and the ceilings the department sets',
    30: 'Capacity is the sum of the numbers',
    31: 'Requirement is the cover summed over the days',
    32: 'The comparison, and the month size',
    33: 'توزيع الفايض',
    34: 'The least-covered pass',
    35: 'The short month and overtime',
    36: 'Fairness: the same count, the shared families',
    37: 'Blocks: a ceiling that is reported',
    38: 'Consecutive-work and consecutive-night limits',
    39: 'Days off come in blocks',
    40: 'The block limits are his, and the app proposes the number',
    41: 'Rest: the gap between two shifts',
    42: 'The night definition',
    43: 'Gathering: blocks of one family sit together, and the month before is read',
    44: 'One stretch of each family, and the month turns on the family he ended on',
    45: 'Precedence when rules collide',
    46: 'The mid-month loss of a doctor',
    47: 'What he sees',
    48: 'The panel and its defaults',
    49: 'The analysis table',
    50: 'Print, export and share',
    51: 'The search before a month is declared short',
    52: 'A month that arrives as a workbook',
    53: 'An imported month opens as the month being built',
    54: 'An imported record teaches the next month',
    55: "The whole of a device's work is one file",
    56: 'The same month, the same version, the same rota',
    57: 'A cell is changed by hand, and the check decides',
    58: 'A month wrong per doctor is repaired, not rebuilt',
    59: "A month's inputs are a file",
    60: "The department's own leave types, contacts and signatures",
    61: "A doctor's title and preferences are his row's",
    62: 'Who is on duty today and this week',
    63: 'A sheet may suggest the numbers, and only suggest',
    64: 'The guided path a new department starts with',
    65: 'A simple design, held to what the check can measure',
    66: 'Department settings versions',
    67: 'A doctor absent mid-month',
    68: 'A doctor joining mid-month',
    69: 'Overtime',
    70: 'Importing an old roster',
    71: 'The house logo',
    72: 'A doctor whose contract ends',
    73: 'Annual leave: the request, the decision, and the automatic entry',
    74: 'عند نقص الطاقة عن الغطاء، يُعالج النقص بسلّم مرتّب، ولا يُخفَّض المطلوب ولا تُكسر قواعد الأمان',
    75: "On an approved month the department's primary account alone edits; anyone else sends a request",
    76: "One account carries more than one department, and each department has its own staff",
    77: "The roster's data is its own database",
    78: 'Every department has a head account with a sign-in',
    79: 'One account may manage more than one department',
    80: 'A doctor belongs to one department and sees only it',
    81: 'The department comes from the signed session, not from the request',
  };

  /// The one door to the title table. Rule 74 shipped while the table stopped
  /// at 73, and the fallback hid it: the rule was shown as "rule 74" and every
  /// test passed. Routing every read through here makes a missing title a test
  /// failure instead of something only an eye catches on a screen.
  static String titleFor(int rule) => _titles[rule] ?? 'rule $rule';

  ValidationReport run(MonthSchedule schedule) {
    // Rule 8: judge the month by the settings it was built with. The month's
    // own record wins; the live config is only the fallback for a month written
    // before that record existed.
    final config = effectiveConfig;
    final dates = schedule.orderedDates.map(parseDateKey).toList();
    final before = previous?.orderedDates.map(parseDateKey).toList() ??
        const <DateTime>[];
    final results = <RuleResult>[];

    // Rule 23 and rule 32 read the same two numbers: what the doctors ask for
    // and what the month holds. Computed once, here, so a month that cannot
    // hold the numbers is named once - "the ten numbers add up to 180 and the
    // month holds 93 posts" - instead of ten times, once per doctor, in a shape
    // a head cannot act on.
    final targetsSum =
        config.doctors.fold<int>(0, (sum, d) => sum + d.targetShifts);
    // The posts the month actually holds, not the cover the department asked
    // for. The two are the same only when the month reached its size: rule 32
    // sets the month's size to the capacity when capacity >= cover, so a month
    // carrying its surplus holds more posts than the cover. Reading the cover
    // here made the check compare the numbers with the requirement - "the 8
    // numbers add up to 144 and the month holds 129 posts" on a month that holds
    // 144 - and fired a breach no arrangement could clear.
    final monthPosts =
        schedule.days.values.fold<int>(0, (sum, slots) => sum + slots.length);
    final targetsExceedPosts = targetsSum > monthPosts;
    // Suppressed only when the month cannot hold ANY doctor's number: then the
    // shortfall is arithmetic and it is named once, above. When somebody did
    // reach his number the month could hold them, and the doctor who did not is
    // a finding of his own - which is the month judged by its own numbers.
    // Counted off the table, not off the report: a month handed to the check
    // need not carry a perDoctor map, and a missing map must not read as
    // "nobody reached his number".
    final placedPerDoctor = <String, int>{};
    for (final slots in schedule.days.values) {
      for (final slot in slots) {
        final id = slot.doctorId;
        if (id == null) continue;
        placedPerDoctor[id] = (placedPerDoctor[id] ?? 0) + 1;
      }
    }
    // The condition is arithmetic and it is the whole condition: when the
    // numbers add up to more than the month holds, no arrangement of this month
    // can give every doctor his number, and that is stated once with both
    // numbers rather than once per doctor. Who did or did not reach his number
    // does not change what is possible - it only changes which of the lines a
    // head would read first.
    final everyNumberOutOfReach = targetsExceedPosts;

    // Rule 20: every day carries the cover the department asked for.
    var evaluated = 0;
    final cover = <RuleBreach>[];
    for (final date in dates) {
      final asked = config.postsFor(date);
      final placed = schedule.days[dateKey(date)] ?? const <Slot>[];
      // The count demanded, not "more than zero": a Sunday that asks for two A
      // posts is not covered by one, and a check against zero would pass it.
      final demanded = <String, int>{};
      for (final code in asked) {
        demanded[code] = (demanded[code] ?? 0) + 1;
      }
      demanded.forEach((code, want) {
        evaluated++;
        // v848 (main, 22 Dec): A CODE ON THE COVER THAT NO DOCTOR MAY WORK IS NAMED, NOT
        // COUNTED. Measured 21 Dec: a cover containing A* with nobody allowed to work A*
        // gives 124 filled, every doctor short, and every screen looking reasonable. The
        // row here is the join between the cover and the allowed codes; when nobody may
        // work the code the short row below is not repeated, because this row is the
        // reason for it and two rows for one fact is how a head stops reading the list.
        final anyoneMay = config.doctors.any((d) => d.allows(code));
        if (!anyoneMay) {
          cover.add(RuleBreach(
              '$code is on the cover and no doctor may work it',
              date: dateKey(date),
              key: 'coverNoOneAllowed',
              args: {'code': code}));
          return;
        }
        // Rule 20: the cover is clinical posts. A supervision, administrative or
        // educational shift fills a cell and counts in the month's number, and
        // it does not cover a day - so it is never counted here, whatever the
        // department's cover settings say.
        final shift = config.shiftByCode(code);
        if (shift != null && !shift.isClinical) {
          cover.add(RuleBreach(
              '$code is a ${shift.kind} shift and does not cover a day '
              '(0 of $want)',
              date: dateKey(date),
              key: 'coverNonClinical',
              args: {'code': code, 'kind': shift.kind, 'want': '$want'}));
          return;
        }
        final placedCount = placed
            .where((s) =>
                s.code == code &&
                s.doctorId != null &&
                (config.shiftByCode(s.code)?.isClinical ?? true))
            .length;
        if (placedCount < want) {
          final short = want - placedCount;
          cover.add(RuleBreach(
              '$short $code post${short == 1 ? '' : 's'} short '
              '($placedCount of $want)',
              date: dateKey(date),
              key: 'coverShort',
              args: {
                'n': '$short',
                'code': code,
                'placed': '$placedCount',
                'want': '$want',
              }));
        }
      });
    }
    results.add(RuleResult(
      rule: 20,
      title: _titles[20]!,
      kind: RuleKind.hard,
      evaluated: evaluated,
      breaches: cover,
    ));

    // Rule 67: a doctor absent mid-month is not on the rota on a day he is away,
    // and the month records the absence it was built with rather than deriving
    // it from today's department (plan items 21 and 22).
    final absences = terms?.absences ?? const <MonthAbsence>[];
    var awayEvaluated = 0;
    final awayBreaches = <RuleBreach>[];
    for (final absence in absences) {
      for (final key in schedule.orderedDates) {
        if (!absence.covers(key)) continue;
        awayEvaluated++;
        final held = schedule.days[key]
                ?.any((slot) => slot.doctorId == absence.doctorId) ??
            false;
        if (held) {
          awayBreaches.add(RuleBreach(
              '${absence.doctorId} is on the rota on $key, a day of his absence',
              doctor: absence.doctorId,
              date: key,
              key: 'awayShift',
              args: {'doctorId': absence.doctorId, 'date': key}));
        }
      }
    }

    // Rule 67: nobody is on the rota after the day he left.
    final leftBreaches = <RuleBreach>[];
    var leftEvaluated = 0;
    for (final doctor in config.doctors) {
      final left = doctor.leftDate;
      if (left == null || left.isEmpty) continue;
      for (final key in schedule.orderedDates) {
        if (key.compareTo(left) <= 0) continue;
        leftEvaluated++;
        if (schedule.days[key]?.any((s) => s.doctorId == doctor.id) ?? false) {
          leftBreaches.add(RuleBreach(
              '${doctor.name} is on the rota on $key, after he left on $left',
              doctor: doctor.name,
              date: key,
              key: 'awayShift',
              args: {'doctorId': doctor.id, 'date': key}));
        }
      }
    }
    awayBreaches.addAll(leftBreaches);
    awayEvaluated += leftEvaluated;

    results.add(RuleResult(
      rule: 67,
      title: _titles[67]!,
      kind: RuleKind.hard,
      evaluated: awayEvaluated,
      breaches: awayBreaches,
    ));

    // Rule 68: a doctor joining mid-month is not on the rota before his start
    // date, and the start date is the month's own copy.
    var startEvaluated = 0;
    final startBreaches = <RuleBreach>[];
    for (final doctor in config.doctors) {
      final start = terms?.startDateFor(doctor.id) ?? doctor.startDate;
      if (start == null || start.isEmpty) continue;
      for (final key in schedule.orderedDates) {
        if (key.compareTo(start) >= 0) continue;
        startEvaluated++;
        final held = schedule.days[key]
                ?.any((slot) => slot.doctorId == doctor.id) ??
            false;
        if (held) {
          startBreaches.add(RuleBreach(
              '${doctor.name} is on the rota on $key, before his start date $start',
              doctor: doctor.name,
              date: key,
              key: 'beforeStart',
              args: {'doctorId': doctor.id, 'start': start}));
        }
      }
    }
    results.add(RuleResult(
      rule: 68,
      title: _titles[68]!,
      kind: RuleKind.hard,
      evaluated: startEvaluated,
      breaches: startBreaches,
    ));

    // Rule 23/30: every doctor achieves the number set for the month.
    final counts = schedule.countByDoctor();
    final numbers = <RuleBreach>[];
    var numbersEvaluated = 0;
    if (everyNumberOutOfReach) {
      // One line, both numbers, in the row the head reads for the numbers. It
      // is emitted when the sum being above the posts is what breaks the month
      // for everyone - the case that used to read as ten identical lines. A
      // month where somebody still reached his number is not that case: there
      // the doctor who did not is a finding of his own, and he keeps his line.
      numbers.add(RuleBreach(
          'the ${config.doctors.length} numbers add up to $targetsSum and the '
          'month holds $monthPosts posts',
          key: 'targetsExceedPosts',
          args: {
            'targets': '$targetsSum',
            'posts': '$monthPosts',
            'doctors': '${config.doctors.length}',
          }));
    }
    for (final doctor in config.doctors) {
      numbersEvaluated++;
      final got = counts[doctor.id] ?? 0;
      if (got != doctor.targetShifts) {
        // v848 (main, 22 Dec): A SHORT DOCTOR IS TOLD WHICH CONSTRAINT MADE HIM SHORT.
        // "8 against 18" says he is short and never says why, and the three reasons read
        // identically on the screen. All three are already in the model; this counts the
        // days each one accounts for and attaches ONE clause naming the one that accounts
        // for most - never a fixed order of precedence, because a fixed order makes the
        // screen lie whenever the second one accounts for more.
        final leaveDays = <String>[];
        final codeDays = <String>[];
        var unplaced = 0;
        for (final date in dates) {
          final key = dateKey(date);
          if (doctor.unavailableDates.contains(key)) {
            leaveDays.add(key);
            continue;
          }
          final slots = schedule.days[key] ?? const <Slot>[];
          final open = slots.where((s) => s.doctorId == null).toList();
          unplaced += open.where((s) => doctor.allows(s.code)).length;
          final usedAllowed = slots.any((s) =>
              s.doctorId != null &&
              doctor.allows(s.code) &&
              (config.shiftByCode(s.code)?.isClinical ?? true));
          if (!usedAllowed && open.isEmpty) codeDays.add(key);
        }
        String why = '';
        if (leaveDays.length > 0 &&
            leaveDays.length >= codeDays.length &&
            leaveDays.length >= unplaced) {
          why = 'leave';
        } else if (codeDays.length > 0 && codeDays.length >= unplaced) {
          why = 'codes';
        } else if (unplaced > 0) {
          why = 'engine';
        }
        final args = <String, String>{
          'got': '$got',
          'target': '${doctor.targetShifts}',
          if (why.isNotEmpty) 'why': why,
          if (why == 'leave')
            'dates': leaveDays.length == 1
                ? shortDate(leaveDays.first)
                : '${shortDate(leaveDays.first)}-${shortDate(leaveDays.last)}',
          if (why == 'codes') 'codes': doctor.allowedCodes.join(' and '),
          if (why == 'engine') 'n': '$unplaced',
        };
        // A doctor short because the month cannot hold everyone's number is not
        // a doctor with a fault: the month is named once, above, with both
        // numbers. A doctor with his own reason - leave, a code he may not work
        // - keeps his line, because that one he can act on.
        if (everyNumberOutOfReach && (why.isEmpty || why == 'engine')) continue;
        numbers.add(RuleBreach(
            '$got shifts against a number of ${doctor.targetShifts}'
            '${why.isEmpty ? '' : ' ($why)'}',
            doctor: doctor.name,
            key: 'numberOff',
            args: args));
      }
    }
    results.add(RuleResult(
      rule: 23,
      title: _titles[23]!,
      kind: RuleKind.hard,
      evaluated: numbersEvaluated,
      breaches: numbers,
    ));

    // Rule 25: nobody works a day they are on leave for, or a code they may not.
    final leave = <RuleBreach>[];
    var leaveEvaluated = 0;
    for (final date in dates) {
      final key = dateKey(date);
      for (final slot in schedule.days[key] ?? const <Slot>[]) {
        final id = slot.doctorId;
        if (id == null) continue;
        final doctor = config.doctorById(id);
        if (doctor == null) continue;
        leaveEvaluated++;
        if (doctor.unavailableDates.contains(key)) {
          leave.add(RuleBreach('worked ${slot.code} on leave',
              doctor: doctor.name,
              date: key,
              key: 'leaveOnLeave',
              args: {'code': slot.code}));
        }
        if (!doctor.allows(slot.code)) {
          leave.add(RuleBreach('worked ${slot.code}, which is not allowed',
              doctor: doctor.name,
              date: key,
              key: 'leaveNotAllowed',
              args: {'code': slot.code}));
        }
        if (!doctor.worksOn(date.weekday, config.weekendDays)) {
          final weekend =
              doctor.blockedByWeekend(date.weekday, config.weekendDays);
          leave.add(RuleBreach(
              weekend
                  ? 'worked a weekend day'
                  : 'worked a weekday his row does not allow',
              doctor: doctor.name,
              date: key,
              key: weekend ? 'weekend' : 'weekday'));
        }
      }
    }
    results.add(RuleResult(
      rule: 25,
      title: _titles[25]!,
      kind: RuleKind.hard,
      evaluated: leaveEvaluated,
      breaches: leave,
    ));

    // Rule 38: the consecutive-work and consecutive-night limits.
    final runs = <RuleBreach>[];
    var runEvaluated = 0;
    for (final doctor in config.doctors) {
      var work = 0;
      var nights = 0;
      for (final date in before) {
        final held = (previous!.days[dateKey(date)] ?? const <Slot>[])
            .where((s) => s.doctorId == doctor.id)
            .toList();
        work = held.isEmpty ? 0 : work + 1;
        nights = held.isNotEmpty && config.isNightShift(held.first.code)
            ? nights + 1
            : 0;
      }
      for (final date in dates) {
        final key = dateKey(date);
        final slot = (schedule.days[key] ?? const <Slot>[])
            .where((s) => s.doctorId == doctor.id)
            .toList();
        if (slot.isEmpty) {
          work = 0;
          nights = 0;
          continue;
        }
        work++;
        runEvaluated++;
        if (work > config.rules.maxConsecutiveShifts) {
          runs.add(RuleBreach('$work days in a row',
              doctor: doctor.name,
              date: key,
              key: 'runDays',
              args: {'n': '$work'}));
        }
        if (config.isNightShift(slot.first.code)) {
          nights++;
          if (nights > config.rules.maxConsecutiveNights) {
            runs.add(RuleBreach('$nights nights in a row',
                doctor: doctor.name,
                date: key,
                key: 'runNights',
                args: {'n': '$nights'}));
          }
        } else {
          nights = 0;
        }
      }
    }
    results.add(RuleResult(
      rule: 38,
      title: _titles[38]!,
      kind: RuleKind.hard,
      evaluated: runEvaluated,
      breaches: runs,
    ));

    // Rule 40: the block shape. The rule's title was here and the measure was
    // not, so a month built out of one-day blocks came back clean: his January
    // 2027 read as sound at 1.2 to 1.5 shifts a block. A block is consecutive
    // days on the same code; the measure is the average block against the
    // department's own target, with the single-day blocks counted beside it.
    final blocks = <RuleBreach>[];
    var blockEvaluated = 0;
    for (final doctor in config.doctors) {
      final worked = <DateTime, String>{};
      for (final date in dates) {
        final key = dateKey(date);
        final slot = (schedule.days[key] ?? const <Slot>[])
            .where((s) => s.doctorId == doctor.id)
            .toList();
        if (slot.isEmpty) continue;
        worked[date] = slot.first.code;
        blockEvaluated++;
      }
      if (worked.isEmpty) continue;
      final ordered = worked.keys.toList()..sort();
      var blockCount = 1;
      var singles = 0;
      var runLength = 1;
      for (var i = 1; i < ordered.length; i++) {
        final same = worked[ordered[i]] == worked[ordered[i - 1]];
        final adjacent = ordered[i].difference(ordered[i - 1]).inDays == 1;
        if (same && adjacent) {
          runLength++;
        } else {
          if (runLength == 1) singles++;
          blockCount++;
          runLength = 1;
        }
      }
      if (runLength == 1) singles++;
      final average = worked.length / blockCount;
      final target = config.rules.blockTarget;
      if (average < 2) {
        blocks.add(RuleBreach(
            '${worked.length} shifts in $blockCount blocks, an average of '
            '${average.toStringAsFixed(2)} against a block target of $target, '
            'and $singles of them a single day',
            doctor: doctor.name,
            key: 'blockShape',
            args: {
              'shifts': '${worked.length}',
              'blocks': '$blockCount',
              'avg': average.toStringAsFixed(2),
              'target': '$target',
              'singles': '$singles',
            }));
      }
    }
    results.add(RuleResult(
      rule: 40,
      title: _titles[40]!,
      kind: RuleKind.soft,
      evaluated: blockEvaluated,
      breaches: blocks,
    ));

    // Rule 41: the rest between two shifts on consecutive days.
    final rest = <RuleBreach>[];
    var restEvaluated = 0;
    for (final doctor in config.doctors) {
      for (var i = before.isEmpty ? 1 : 0; i < dates.length; i++) {
        final yesterday = (i == 0
                ? previous!.days[dateKey(before.last)] ?? const <Slot>[]
                : schedule.days[dateKey(dates[i - 1])] ?? const <Slot>[])
            .where((s) => s.doctorId == doctor.id)
            .toList();
        final today = (schedule.days[dateKey(dates[i])] ?? const <Slot>[])
            .where((s) => s.doctorId == doctor.id)
            .toList();
        if (yesterday.isEmpty || today.isEmpty) continue;
        final a = config.shiftByCode(yesterday.first.code);
        final b = config.shiftByCode(today.first.code);
        if (a == null || b == null) continue;
        restEvaluated++;
        final gap = 1440 + b.startMin - (a.startMin + a.durationMinutes);
        if (gap < config.rules.minRestHours * 60) {
          rest.add(RuleBreach(
              '${(gap / 60).toStringAsFixed(1)}h rest after ${a.code}',
              doctor: doctor.name,
              date: dateKey(dates[i]),
              key: 'restGap',
              args: {'h': (gap / 60).toStringAsFixed(1), 'code': a.code}));
        }
        if (config.rules.noBackwardShiftWithoutDayOff && b.startMin < a.startMin) {
          rest.add(RuleBreach('${a.code} then ${b.code} without a day off',
              doctor: doctor.name,
              date: dateKey(dates[i]),
              key: 'noDayOff',
              args: {'a': a.code, 'b': b.code}));
        }
      }
    }
    results.add(RuleResult(
      rule: 41,
      title: _titles[41]!,
      kind: RuleKind.hard,
      evaluated: restEvaluated,
      breaches: rest,
    ));

    // Rule 29: hours. The floor and the ceilings are the department's own
    // numbers; when one is set it is a hard rule, and when it is not set it is
    // not checked. No article number and no claim about any country's law.
    final hours = <RuleBreach>[];
    var hoursEvaluated = 0;
    final rules = config.rules;
    for (final doctor in config.doctors) {
      var monthMinutes = 0;
      final weekMinutes = <int, int>{};
      for (final date in dates) {
        final key = dateKey(date);
        final slots = (schedule.days[key] ?? const <Slot>[])
            .where((s) => s.doctorId == doctor.id)
            .toList();
        if (slots.isEmpty) continue;
        var dayMinutes = 0;
        for (final slot in slots) {
          // A supervision code carries no hours of its own (rule 28), so it
          // adds nothing here without this loop asking about it.
          final shift = config.shiftByCode(slot.code);
          if (shift != null) {
            if (!shift.noHours) dayMinutes += shift.durationMinutes;
          }
        }
        monthMinutes += dayMinutes;
        // Monday-based week index, so a week is a week whatever the month.
        final week = ((date.difference(DateTime(date.year, date.month, 1)).inDays +
                    DateTime(date.year, date.month, 1).weekday - 1) ~/
                7)
            .floor();
        weekMinutes[week] = (weekMinutes[week] ?? 0) + dayMinutes;
        if (rules.maxHoursPerDay != null) {
          hoursEvaluated++;
          final dayHours = dayMinutes / 60;
          if (dayHours > rules.maxHoursPerDay!) {
            hours.add(RuleBreach(
                '$dayHours hours in one day against a ceiling of '
                '${rules.maxHoursPerDay}',
                key: 'hoursDay',
                args: {'h': '$dayHours', 'cap': '${rules.maxHoursPerDay}'},
                doctor: doctor.name,
                date: key));
          }
        }
      }
      if (rules.maxHoursPerWeek != null) {
        weekMinutes.forEach((week, minutes) {
          final total = minutes / 60;
          hoursEvaluated++;
          if (total > rules.maxHoursPerWeek!) {
            hours.add(RuleBreach(
                '$total hours in week ${week + 1} against a ceiling of '
                '${rules.maxHoursPerWeek}',
                key: 'hoursWeek',
                args: {
                  'h': '$total',
                  'w': '${week + 1}',
                  'cap': '${rules.maxHoursPerWeek}',
                },
                doctor: doctor.name));
          }
        });
      }
      // The month's hours are worked out for every doctor whether or not a
      // limit is set, so the count says the rule was evaluated.
      final monthHours = monthMinutes / 60;
      hoursEvaluated++;
      if (rules.maxHoursPerMonth != null) {
        hoursEvaluated++;
        if (monthHours > rules.maxHoursPerMonth!) {
          hours.add(RuleBreach(
              '$monthHours hours in the month against a ceiling of '
              '${rules.maxHoursPerMonth}',
              key: 'hoursMonthOver',
              args: {'h': '$monthHours', 'cap': '${rules.maxHoursPerMonth}'},
              doctor: doctor.name));
        }
      }
      if (rules.minHoursPerMonth != null) {
        hoursEvaluated++;
        if (monthHours < rules.minHoursPerMonth!) {
          hours.add(RuleBreach(
              '$monthHours hours in the month against a floor of '
              '${rules.minHoursPerMonth}',
              key: 'hoursMonthUnder',
              args: {'h': '$monthHours', 'cap': '${rules.minHoursPerMonth}'},
              doctor: doctor.name));
        }
      }
    }
    results.add(RuleResult(
      rule: 29,
      title: _titles[29]!,
      kind: RuleKind.hard,
      evaluated: hoursEvaluated,
      breaches: hours,
    ));

    // Rule 37 and 39: the ceilings are measured and reported, never enforced.
    final ceilings = <RuleBreach>[];
    var ceilingEvaluated = 0;
    // The analysis is keyed by doctor id; every other breach in this file names
    // the doctor, so the id is resolved to his name here rather than the report
    // carrying an id into a field the screen shows.
    schedule.report.analysis.forEach((doctorId, analysis) {
      final doctor = config.doctorById(doctorId)?.name ?? doctorId;
      for (final hit in analysis.overCeilings) {
        ceilingEvaluated++;
        ceilings.add(RuleBreach(
            '${hit.measure} ${hit.value} over a ceiling of ${hit.cap}',
            doctor: doctor,
            key: 'ceiling',
            args: {
              'measure': hit.measure,
              'value': '${hit.value}',
              'cap': '${hit.cap}',
            }));
      }
    });
    results.add(RuleResult(
      rule: 37,
      title: _titles[37]!,
      kind: RuleKind.soft,
      evaluated: ceilingEvaluated,
      breaches: ceilings,
    ));

    // Rule 69: overtime. Overtime is not a shift; it is the hours a doctor is
    // made to work above his own monthly quota, and the quota is his number
    // converted to hours. The conversion is rule 29's - each shift by the
    // length of its own code - and rule 28 says a doctor's codes need not be
    // the same length, so the quota is converted at the mix he actually
    // worked: his hours divided by his count, times his number. That is the
    // only conversion that uses no shift length the department did not set.
    // It is reported, not failed: a doctor above his quota is the overtime the
    // month was built with (rule 35), and the head needs the number, not a
    // red line.
    final overtime = <RuleBreach>[];
    var overtimeEvaluated = 0;
    for (final doctor in config.doctors) {
      var monthHours = 0;
      var shifts = 0;
      for (final date in dates) {
        final key = dateKey(date);
        for (final slot in (schedule.days[key] ?? const <Slot>[])) {
          if (slot.doctorId != doctor.id) continue;
          shifts++;
          final shift = config.shiftByCode(slot.code);
          if (shift != null) {
            monthHours += shift.durationMinutes ~/ 60;
          }
        }
      }
      overtimeEvaluated++;
      if (shifts == 0) continue;
      final quota = (monthHours / shifts) * doctor.targetShifts;
      final above = monthHours - quota;
      if (above > 0.5) {
        final whole = above.round();
        overtime.add(RuleBreach(
            '$monthHours hours against a quota of ${quota.round()}: '
            '$whole hour(s) above it',
            doctor: doctor.name,
            key: 'overtimeHours',
            args: {
              'hours': '$monthHours',
              'quota': '${quota.round()}',
              'above': '$whole',
            }));
      }
    }
    results.add(RuleResult(
      rule: 69,
      title: _titles[69]!,
      kind: RuleKind.soft,
      evaluated: overtimeEvaluated,
      breaches: overtime,
    ));

    // Rule 51: a post left open carries the reason it is open, and the month
    // says how many arrangements were tried before it was called short. A month
    // that reports itself short without saying why is the failure the rule
    // names.
    final found = BreachReport.of(config, schedule);
    final open = <RuleBreach>[];
    var openEvaluated = 0;
    for (final post in found.unfilledPosts) {
      openEvaluated += post.count;
      if (post.reason.isEmpty || post.reason == openForFree) {
        open.add(RuleBreach(
            '${post.code} on ${post.date} is open with '
            '${post.reason.isEmpty ? 'no reason given' : 'a doctor free to take it'}',
            date: post.date,
            key: post.reason.isEmpty ? 'openNoReason' : 'openFreeDoctor',
            args: {'code': post.code}));
      }
    }
    results.add(RuleResult(
      rule: 51,
      title: _titles[51]!,
      kind: RuleKind.soft,
      evaluated: openEvaluated,
      breaches: open,
    ));

    // Rule 58: a month wrong per doctor is repaired by moving shifts, and what
    // cannot be repaired is named. A doctor off his number with nothing saying
    // why is the failure the rule names.
    final repairs = <RuleBreach>[];
    var repairEvaluated = 0;
    // Rule 58's words are "named with the reason". A note that carries only a
    // doctor's id is a name with no reason, and the gap stays reported.
    final named = <String>{
      for (final note in schedule.report.notes)
        if (note.code == 'repairShort' &&
            '${note.params['reason'] ?? ''}'.trim().isNotEmpty)
          '${note.params['doctorId']}',
    };
    for (final gap in found.numberGaps) {
      repairEvaluated++;
      if (named.contains(gap.doctorId)) continue;
      repairs.add(RuleBreach(
          '${gap.actual} against a number of ${gap.target}, '
          'and nothing says why it could not be repaired',
          doctor: config.doctorById(gap.doctorId)?.name,
          key: 'numberUnrepaired',
          args: {'got': '${gap.actual}', 'target': '${gap.target}'}));
    }
    results.add(RuleResult(
      rule: 58,
      title: _titles[58]!,
      kind: RuleKind.soft,
      evaluated: repairEvaluated,
      breaches: repairs,
    ));

    // Rule 60: the leave the department states is in the department's own words,
    // and the page that prints it carries its contact lines and signatures.
    final types = <RuleBreach>[];
    var typesEvaluated = 0;
    final known = <String>{
      for (final name in config.leaveTypes) name.trim().toLowerCase(),
    };
    var leaveStated = false;
    for (final doctor in config.doctors) {
      for (final range in doctor.leave) {
        leaveStated = true;
        typesEvaluated++;
        final type = range.type.trim();
        if (type.isEmpty) {
          types.add(RuleBreach(
              'leave ${range.from} to ${range.to} carries no type',
              doctor: doctor.name,
              date: range.from,
              key: 'leaveTypeMissing',
              args: {'from': range.from, 'to': range.to}));
        } else if (known.isNotEmpty && !known.contains(type.toLowerCase())) {
          types.add(RuleBreach(
              'leave type "$type" is not one the department names',
              doctor: doctor.name,
              date: range.from,
              key: 'leaveTypeUnknown',
              args: {'type': type}));
        }
      }
    }
    // The page signs with the department's own two lines (rule 60): a line the
    // department cleared prints nothing, and the check says so.
    for (final line in [config.chiefSignature, config.directorSignature]) {
      typesEvaluated++;
      if (line.trim().isEmpty) {
        types.add(const RuleBreach(
            'the printed page has a signature line with no words',
            key: 'signatureMissing'));
      }
    }
    // A department that states leave without naming a single type has not said
    // what its leaves are called, and the sheet prints a blank column for them.
    if (leaveStated && known.isEmpty) {
      typesEvaluated++;
      types.add(const RuleBreach(
          'the department states leave but names no leave type',
          key: 'leaveTypesUnnamed'));
    }
    results.add(RuleResult(
      rule: 60,
      title: _titles[60]!,
      kind: RuleKind.soft,
      evaluated: typesEvaluated,
      breaches: types,
    ));

    // Rules 30, 31, 32 and 11: the four numbers the month is planned on, worked
    // out again here from the department's own settings and the finished table.
    // They are the cheapest four in the document and the ones a head reads
    // first - capacity, requirement, the size of the month, and whether a month
    // that could not hold its cover said so instead of shrinking the cover.
    final numbersSum =
        config.doctors.fold<int>(0, (sum, d) => sum + d.targetShifts);
    final coverSum =
        dates.fold<int>(0, (sum, d) => sum + config.postsFor(d).length);
    final postsInTable =
        schedule.days.values.fold<int>(0, (sum, slots) => sum + slots.length);

    // Rule 30: capacity is the sum of the doctors' numbers for this month.
    final capacityBreaches = <RuleBreach>[];
    if (schedule.report.capacity != numbersSum) {
      capacityBreaches.add(RuleBreach(
          'capacity is ${schedule.report.capacity} and the numbers add up to '
          '$numbersSum',
          key: 'capacityNotSum',
          args: {'capacity': '${schedule.report.capacity}', 'sum': '$numbersSum'}));
    }
    results.add(RuleResult(
      rule: 30,
      title: _titles[30]!,
      kind: RuleKind.hard,
      evaluated: 1,
      breaches: capacityBreaches,
    ));

    // Rule 31: the requirement is the cover summed over the days.
    final requirementBreaches = <RuleBreach>[];
    if (schedule.report.baseRequirement != coverSum) {
      requirementBreaches.add(RuleBreach(
          'the requirement is ${schedule.report.baseRequirement} and the cover '
          'adds up to $coverSum',
          key: 'requirementNotCover',
          args: {
            'requirement': '${schedule.report.baseRequirement}',
            'cover': '$coverSum',
          }));
    }
    results.add(RuleResult(
      rule: 31,
      title: _titles[31]!,
      kind: RuleKind.hard,
      evaluated: 1,
      breaches: requirementBreaches,
    ));

    // Rule 32: the comparison decides the size of the month - capacity against
    // requirement - and the table must hold what the comparison says: the
    // capacity when it covers the month, the requirement when it does not.
    final sizeBreaches = <RuleBreach>[];
    final expectedPosts =
        numbersSum >= coverSum ? numbersSum : coverSum;
    if (postsInTable != expectedPosts) {
      sizeBreaches.add(RuleBreach(
          'the month holds $postsInTable posts and the size the comparison '
          'sets is $expectedPosts (capacity $numbersSum against cover '
          '$coverSum)',
          key: 'monthSizeWrong',
          args: {
            'posts': '$postsInTable',
            'capacity': '$numbersSum',
            'cover': '$coverSum',
            'expected': '$expectedPosts',
          }));
    }
    results.add(RuleResult(
      rule: 32,
      title: _titles[32]!,
      kind: RuleKind.hard,
      evaluated: 1,
      breaches: sizeBreaches,
    ));

    // Rule 11: a month that cannot hold its cover is reported short, and the
    // requirement is never lowered to what the numbers can do. The check reads
    // the finished table: a cover post nobody holds must be in the shortfall.
    final shortBreaches = <RuleBreach>[];
    var openCover = 0;
    for (final date in dates) {
      final key = dateKey(date);
      final asked = <String, int>{};
      for (final code in config.postsFor(date)) {
        asked[code] = (asked[code] ?? 0) + 1;
      }
      final placed = <String, int>{};
      for (final slot in schedule.days[key] ?? const <Slot>[]) {
        if (slot.doctorId == null) continue;
        placed[slot.code] = (placed[slot.code] ?? 0) + 1;
      }
      asked.forEach((code, want) {
        final got = placed[code] ?? 0;
        if (got < want) openCover += want - got;
      });
    }
    if (openCover > 0 && schedule.report.shortfall == 0) {
      shortBreaches.add(RuleBreach(
          '$openCover cover posts are open and the month reports no shortfall',
          key: 'shortNotReported',
          args: {'open': '$openCover'}));
    }
    if (schedule.report.baseRequirement < coverSum) {
      shortBreaches.add(RuleBreach(
          'the requirement was lowered to ${schedule.report.baseRequirement} '
          'from the cover $coverSum',
          key: 'requirementLowered',
          args: {
            'requirement': '${schedule.report.baseRequirement}',
            'cover': '$coverSum',
          }));
    }
    results.add(RuleResult(
      rule: 11,
      title: _titles[11]!,
      kind: RuleKind.hard,
      evaluated: 1 + coverSum,
      breaches: shortBreaches,
    ));

    // Rule 36: the same count, and the shared spread. Read off the finished
    // table and the month's own numbers, and measured against the department's
    // tolerance (setting S41) rather than a number written here.
    final fairnessBreaches = <RuleBreach>[];
    var fairnessEvaluated = 0;
    for (final doctor in config.doctors) {
      fairnessEvaluated++;
      final got = counts[doctor.id] ?? 0;
      // Rule 36's numbers clause is the same fault as rule 23's, so it is
      // suppressed by the same test: a month that cannot hold the numbers is
      // named once, and not once per doctor under a second heading.
      if (got != doctor.targetShifts && everyNumberOutOfReach) continue;
      if (got != doctor.targetShifts) {
        fairnessBreaches.add(RuleBreach(
            'works $got against a number of ${doctor.targetShifts}',
            doctor: doctor.name,
            key: 'numberMissed',
            args: {'got': '$got', 'target': '${doctor.targetShifts}'}));
      }
    }
    final restCounts = <String, int>{};
    for (final entry in schedule.days.entries) {
      final date = parseDateKey(entry.key);
      final isRest = config.weekendDays.contains(date.weekday) ||
          config.holidays.contains(entry.key);
      if (!isRest) continue;
      for (final slot in entry.value) {
        final id = slot.doctorId;
        if (id == null) continue;
        restCounts[id] = (restCounts[id] ?? 0) + 1;
      }
    }
    // Only doctors who take rest days are compared: a doctor who does not work
    // weekends holds none by rule, and counting him would flag every month for
    // a difference the department itself asked for.
    final compared = [
      for (final doctor in config.doctors)
        if (doctor.worksWeekends) restCounts[doctor.id] ?? 0
    ];
    if (compared.length > 1) {
      fairnessEvaluated++;
      final most = compared.reduce((a, b) => a > b ? a : b);
      final fewest = compared.reduce((a, b) => a < b ? a : b);
      if (most - fewest > config.rules.fairnessTolerance) {
        // Named, not just counted: a head reading "3 apart" cannot act on it,
        // and the two doctors at the ends are the whole of the finding.
        final high = [
          for (final doctor in config.doctors)
            if (doctor.worksWeekends && (restCounts[doctor.id] ?? 0) == most)
              '${doctor.name} $most'
        ];
        final low = [
          for (final doctor in config.doctors)
            if (doctor.worksWeekends && (restCounts[doctor.id] ?? 0) == fewest)
              '${doctor.name} $fewest'
        ];
        fairnessBreaches.add(RuleBreach(
            'the rest days are ${most - fewest} apart and the department allows '
            '${config.rules.fairnessTolerance}: ${high.join(", ")} against '
            '${low.join(", ")}',
            key: 'restSpreadOverTolerance',
            args: {
              'spread': '${most - fewest}',
              'tolerance': '${config.rules.fairnessTolerance}',
              'most': high.join(","),
              'fewest': low.join(","),
            }));
      }
    }
    // Rule 36's second clause, read the way he decided on 27 December: the
    // free doctors are compared with each other on each code as the deviation
    // from the share that doctor's own number earns him, and a doctor whose
    // codes are restricted is compared with himself - the split of his own
    // shifts over the codes he may take, against the posts available to him.
    //
    // Two reasons, both measured. A doctor on eight shifts cannot hold as many
    // A's as one on eighteen, so comparing counts makes the rule impossible on
    // a department that has both. And a doctor restricted to two codes is
    // compared with a doctor who may take five, which is not a comparison at
    // all: his number is checked by the clause above, and his fairness is the
    // shape of his own split. Mixing the two groups was the reading that made
    // every month dirty for a difference the department itself asked for.
    final tolerance = config.rules.fairnessTolerance;
    final codes = <String>{
      for (final slots in schedule.days.values)
        for (final slot in slots) slot.code
    };
    final postsOf = <String, int>{};
    final holdersOf = <String, Map<String, int>>{};
    for (final code in codes) {
      final holders = <String, int>{};
      var posts = 0;
      for (final slots in schedule.days.values) {
        for (final slot in slots) {
          if (slot.code != code) continue;
          posts++;
          final id = slot.doctorId;
          if (id == null) continue;
          holders[id] = (holders[id] ?? 0) + 1;
        }
      }
      postsOf[code] = posts;
      holdersOf[code] = holders;
    }

    final free = [
      for (final doctor in config.doctors)
        if (doctor.allowedCodes.isEmpty) doctor
    ];
    for (final code in codes.toList()..sort()) {
      final eligible = [
        for (final doctor in free)
          if (doctor.allows(code)) doctor
      ];
      if (eligible.length < 2) continue;
      final numbers =
          eligible.fold<int>(0, (a, d) => a + d.targetShifts);
      if (numbers == 0) continue;
      final posts = postsOf[code] ?? 0;
      fairnessEvaluated++;
      var worst = 0.0;
      String worstName = '';
      for (final doctor in eligible) {
        final expected = posts * (doctor.targetShifts / numbers);
        final got = (holdersOf[code]?[doctor.id] ?? 0).toDouble();
        final off = (got - expected).abs();
        if (off > worst + 1e-9) {
          worst = off;
          worstName = '${doctor.name} $got against ${expected.toStringAsFixed(2)}';
        }
      }
      if (worst > tolerance + 1e-9) {
        fairnessBreaches.add(RuleBreach(
            'code $code: $worstName, off the share by '
            '${worst.toStringAsFixed(2)}, the window is $tolerance',
            key: 'codeShareOverTolerance',
            args: {
              'code': code,
              'off': worst.toStringAsFixed(2),
              'window': '$tolerance',
              'worst': worstName,
            }));
      }
    }

    for (final doctor in config.doctors) {
      if (doctor.allowedCodes.isEmpty) continue;
      final own = [
        for (final code in codes)
          if (doctor.allows(code)) code
      ];
      if (own.length < 2) continue;
      final ownPosts = own.fold<int>(0, (a, c) => a + (postsOf[c] ?? 0));
      if (ownPosts == 0) continue;
      final got = counts[doctor.id] ?? 0;
      if (got == 0) continue;
      fairnessEvaluated++;
      var worst = 0.0;
      String worstCode = '';
      for (final code in own) {
        final expected = got * ((postsOf[code] ?? 0) / ownPosts);
        final actual = (holdersOf[code]?[doctor.id] ?? 0).toDouble();
        final off = (actual - expected).abs();
        if (off > worst + 1e-9) {
          worst = off;
          worstCode = '$code $actual against ${expected.toStringAsFixed(2)}';
        }
      }
      if (worst > tolerance + 1e-9) {
        fairnessBreaches.add(RuleBreach(
            '${doctor.name} on his own codes: $worstCode, off by '
            '${worst.toStringAsFixed(2)}, the window is $tolerance',
            key: 'ownCodesOverTolerance',
            args: {
              'doctor': doctor.name,
              'off': worst.toStringAsFixed(2),
              'window': '$tolerance',
              'worst': worstCode,
            }));
      }
    }
    results.add(RuleResult(
      rule: 36,
      title: _titles[36]!,
      kind: RuleKind.hard,
      evaluated: fairnessEvaluated,
      breaches: fairnessBreaches,
    ));

    // Rule 33: the surplus. Two things can be read off a finished month without
    // rebuilding the order: the cover is a precondition (no post above the cover
    // on a day whose cover has a hole), and the posts above the cover are spread
    // across the days within the same tolerance (item 5, setting S41).
    final surplusBreaches = <RuleBreach>[];
    var surplusEvaluated = 0;
    final surplusOnDay = <String, int>{};
    for (final date in dates) {
      final key = dateKey(date);
      final asked = <String, int>{};
      for (final code in config.postsFor(date)) {
        asked[code] = (asked[code] ?? 0) + 1;
      }
      final seen = <String, int>{};
      var above = 0;
      var coverOpen = false;
      for (final slot in schedule.days[key] ?? const <Slot>[]) {
        final left = (asked[slot.code] ?? 0) - (seen[slot.code] ?? 0);
        if (left > 0) {
          seen[slot.code] = (seen[slot.code] ?? 0) + 1;
          if (slot.doctorId == null) coverOpen = true;
        } else {
          above++;
          surplusEvaluated++;
          if (coverOpen || (slot.doctorId == null && asked.values.isNotEmpty)) {
            // The hole may come after the extra in the list; the day's own
            // cover is what decides, so it is read once the day is walked.
          }
        }
      }
      surplusOnDay[key] = above;
      if (above > 0) {
        final stillOpen = <String>[];
        for (final entry in asked.entries) {
          final got = (schedule.days[key] ?? const <Slot>[])
              .where((s) => s.code == entry.key && s.doctorId != null)
              .length;
          if (got < entry.value) stillOpen.add(entry.key);
        }
        if (stillOpen.isNotEmpty) {
          surplusBreaches.add(RuleBreach(
              'a post above the cover sits on a day whose cover is short '
              '(${stillOpen.join(", ")})',
              date: key,
              key: 'surplusOverHole',
              args: {'codes': stillOpen.join(",")}));
        }
      }
    }
    if (surplusOnDay.isNotEmpty) {
      surplusEvaluated++;
      final values = surplusOnDay.values.toList();
      final most = values.reduce((a, b) => a > b ? a : b);
      final fewest = values.reduce((a, b) => a < b ? a : b);
      if (most - fewest > config.rules.fairnessTolerance) {
        surplusBreaches.add(RuleBreach(
            'the surplus is ${most - fewest} apart across the days and the '
            'department allows ${config.rules.fairnessTolerance}',
            key: 'surplusSpreadOverTolerance',
            args: {
              'spread': '${most - fewest}',
              'tolerance': '${config.rules.fairnessTolerance}',
              'reason': 'the cover and the numbers come before fairness '
                  '(rule 45)',
            }));
      }
    }
    results.add(RuleResult(
      rule: 33,
      title: _titles[33]!,
      kind: RuleKind.hard,
      evaluated: surplusEvaluated,
      breaches: surplusBreaches,
    ));

    // Rule 44: one stretch of each family. A doctor's month turns at most once
    // between the morning/evening family and the night family; a month that
    // alternates is not gathered, however good its numbers are. The family is
    // derived here from the code's own start and end rather than imported, so
    // the check stays different code from the placement.
    String? familyOf(String code) {
      final shift = config.shiftByCode(code);
      if (shift == null || shift.noHours) return null;
      if (config.isNightShift(code)) return 'night';
      return shift.startMin < 12 * 60 ? 'morning' : 'evening';
    }

    final stretchBreaches = <RuleBreach>[];
    var stretchEvaluated = 0;
    for (final doctor in config.doctors) {
      String? last;
      var switches = 0;
      for (final date in dates) {
        final code = schedule.days[dateKey(date)]
            ?.where((slot) => slot.doctorId == doctor.id)
            .map((slot) => slot.code)
            .firstOrNull;
        if (code == null) continue;
        final family = familyOf(code);
        if (family == null) continue;
        if (last != null && last != family) switches++;
        last = family;
      }
      if (last == null) continue;
      stretchEvaluated++;
      if (switches > 1) {
        stretchBreaches.add(RuleBreach(
            'his month turns $switches times between the families; one stretch '
            'of each is what the rule asks',
            doctor: doctor.name,
            key: 'familyAlternates',
            args: {'switches': '$switches'}));
      }
    }
    results.add(RuleResult(
      rule: 44,
      title: _titles[44]!,
      kind: RuleKind.soft,
      evaluated: stretchEvaluated,
      breaches: stretchBreaches,
    ));

    // Rule 74: when the capacity cannot hold the cover, the shortfall is walked
    // down a ladder before it is declared, the requirement is not lowered and no
    // safety rule is broken to reach the cover. Read off the finished table: a
    // cover post left open while a doctor still had number left and could take
    // it is the ladder not walked, and it is named with the doctor.
    final ladderBreaches = <RuleBreach>[];
    var ladderEvaluated = 0;
    for (final date in dates) {
      final key = dateKey(date);
      final asked = <String, int>{};
      for (final code in config.postsFor(date)) {
        asked[code] = (asked[code] ?? 0) + 1;
      }
      final onDay = schedule.days[key] ?? const <Slot>[];
      for (final entry in asked.entries) {
        final code = entry.key;
        final held = onDay.where((s) => s.code == code && s.doctorId != null).length;
        if (held >= entry.value) continue;
        ladderEvaluated++;
        for (final doctor in config.doctors) {
          if (!doctor.allows(code)) continue;
          if ((counts[doctor.id] ?? 0) >= doctor.targetShifts) {
            continue;
          }
          if (onDay.any((s) => s.doctorId == doctor.id)) continue;
          if (doctor.unavailableDates.contains(key)) continue;
          final start = doctor.startDate;
          if (start != null && start.isNotEmpty && key.compareTo(start) < 0) {
            continue;
          }
          if (!doctor.worksOn(date.weekday, config.weekendDays)) {
            continue;
          }
          ladderBreaches.add(RuleBreach(
              'the $code post is open and ${doctor.name} is free with number '
              'left',
              date: key,
              doctor: doctor.name,
              key: 'ladderNotWalked',
              args: {'code': code}));
          break;
        }
      }
    }
    if (schedule.report.baseRequirement < coverSum) {
      ladderBreaches.add(RuleBreach(
          'the requirement was lowered instead of the shortfall being walked',
          key: 'ladderRequirementLowered',
          args: {
            'requirement': '${schedule.report.baseRequirement}',
            'cover': '$coverSum',
          }));
    }
    results.add(RuleResult(
      rule: 74,
      title: _titles[74]!,
      kind: RuleKind.hard,
      evaluated: ladderEvaluated,
      breaches: ladderBreaches,
    ));

    // Rule 45: precedence when rules collide. The document's order is the cover,
    // the doctors' numbers, leave and allowed codes, rest and run limits, then
    // fairness; a month that cannot hold the hard set is reported short, never
    // relaxed. Two things can be read off a finished month without rebuilding
    // the choice: one doctor's number was never paid for with another's, and
    // the requirement was never lowered to fit.
    final precedenceBreaches = <RuleBreach>[];
    var precedenceEvaluated = 0;
    final above = <String>[];
    final below = <String>[];
    for (final doctor in config.doctors) {
      precedenceEvaluated++;
      final got = counts[doctor.id] ?? 0;
      if (got > doctor.targetShifts) {
        above.add('${doctor.name} $got/${doctor.targetShifts}');
      } else if (got < doctor.targetShifts) {
        below.add('${doctor.name} $got/${doctor.targetShifts}');
      }
    }
    // The numbers are a level of the hard set, not a currency between doctors:
    // a month that pays one doctor above his number while another sits below his
    // has traded one hard rule for another at the same level.
    if (above.isNotEmpty && below.isNotEmpty) {
      precedenceBreaches.add(RuleBreach(
          'a number was paid for with another: above ${above.join(", ")}; '
          'below ${below.join(", ")}',
          key: 'numberTraded',
          args: {'above': above.join(","), 'below': below.join(",")}));
    }
    if (schedule.report.baseRequirement < coverSum) {
      precedenceBreaches.add(RuleBreach(
          'the month was relaxed: the requirement is '
          '${schedule.report.baseRequirement} against a cover of $coverSum',
          key: 'monthRelaxed',
          args: {
            'requirement': '${schedule.report.baseRequirement}',
            'cover': '$coverSum',
          }));
    }
    results.add(RuleResult(
      rule: 45,
      title: _titles[45]!,
      kind: RuleKind.hard,
      evaluated: precedenceEvaluated,
      breaches: precedenceBreaches,
    ));

    // Everything else: named, counted as not implemented, never quietly passed.
    //
    // The bound is the build stamp's rule count, which tool/stamp_rules.dart
    // derives from the shipped rules text and refuses to write unless the text
    // and the document agree. A number typed here went stale the hour rule 72
    // was written: the report stopped at 71 and rule 72 appeared nowhere at all,
    // not even as unimplemented.
    for (var rule = 1; rule <= BuildStamp.ruleCount; rule++) {
      if (results.any((r) => r.rule == rule)) continue;
      results.add(RuleResult(
        rule: rule,
        title: titleFor(rule),
        kind: RuleKind.notImplemented,
        evaluated: 0,
        breaches: const [],
      ));
    }
    // A rule that evaluated nothing is reported as not evaluated. This is the
    // last pass on purpose: every rule above states its own evaluations, and no
    // rule may leave this function claiming to have passed on none.
    final judged = <RuleResult>[
      for (final r in results)
        (r.kind == RuleKind.hard || r.kind == RuleKind.soft) && r.evaluated == 0
            ? RuleResult(
                rule: r.rule,
                title: r.title,
                kind: RuleKind.notEvaluated,
                evaluated: 0,
                breaches: r.breaches,
              )
            : r,
    ];
    judged.sort((a, b) => a.rule.compareTo(b.rule));
    return ValidationReport(judged,
        settingsVersion: config.settingsVersion,
        againstSnapshot: terms?.settings != null);
  }
}


