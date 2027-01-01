/// Data model for a department's scheduling setup and a generated month.
///
/// Everything here is plain Dart with no Flutter imports, so the engine and the
/// model can be tested on their own.
library;

import 'dart:convert';

import 'review.dart';

import 'package:crypto/crypto.dart';

String dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime parseDateKey(String s) {
  final p = s.split('-');
  return DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]));
}

String hhmm(int minutes) {
  final m = minutes % (24 * 60);
  return '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
}

int parseHhmm(String s) {
  final p = s.split(':');
  return int.parse(p[0]) * 60 + int.parse(p[1]);
}

/// The month's arithmetic, recounted from the days it holds: used after a
/// doctor is taken off the department, so the totals follow the grid instead of
/// describing a month that no longer exists.
MonthSchedule recountMonth(DepartmentConfig config, MonthSchedule schedule) {
  final counts = <String, int>{for (final d in config.doctors) d.id: 0};
  var filled = 0;
  var required = 0;
  for (final slots in schedule.days.values) {
    for (final slot in slots) {
      required++;
      final id = slot.doctorId;
      if (id != null && counts.containsKey(id)) {
        filled++;
        counts[id] = counts[id]! + 1;
      }
    }
  }
  // The month's own numbers, pro-rated over each doctor's contract days: the
  // recount has to agree with what the month was built against, or a doctor
  // taken off the department would be re-judged against a different target.
  final targets = {
    for (final d in config.doctors)
      d.id: numberForMonth(d, schedule.terms, schedule.year, schedule.month,
          prorate: config.prorateTarget)
  };
  final capacity = config.doctors.fold<int>(
      0,
      (sum, d) =>
          sum +
          numberForMonth(d, schedule.terms, schedule.year, schedule.month,
              prorate: config.prorateTarget));
  final rule = coverageRequirement(config, schedule.year, schedule.month);
  final old = schedule.report;
  return schedule.copyWith(
    report: GenerationReport(
      required: required,
      filled: filled,
      notes: old.notes,
      perDoctor: counts,
      targets: targets,
      breaches: old.breaches,
      analysis: old.analysis,
      rules: old.rules,
      capacity: capacity,
      baseRequirement: rule,
      requirement: rule,
      surplusPlaced: required > rule ? required - rule : 0,
      surplus: capacity > rule ? capacity - rule : 0,
      surplusUnplaced: old.surplusUnplaced,
      shortfall: rule > capacity ? rule - capacity : 0,
    ),
  );
}

/// The cover the department's own rule asks for in a month: every day's posts
/// added up, from the coverage rule and nothing else. This is the only number
/// that may be called the Requirement; what the roster happens to hold is a
/// different count and gets its own label.
int coverageRequirement(DepartmentConfig config, int year, int month) {
  final days = DateTime(year, month + 1, 0).day;
  var total = 0;
  for (var d = 1; d <= days; d++) {
    total += config.postsFor(DateTime(year, month, d)).length;
  }
  return total;
}

/// One shift type in the department, e.g. A 07:00-15:00.
class ShiftCode {
  final String code;
  final String label;
  final int startMin;
  final int endMin;

  /// The department says this shift counts as a night for the run and rest
  /// rules, whatever its clock times are.
  /// Legacy, parsed and never read. Rule 19: "A code is night if and only if
  /// its start is at or after the night-start setting ... there is no near-night
  /// category", so no flag can make a night. Old department files carry it and
  /// still load; nothing in the app reads it, and it is no longer written back,
  /// so a file this app saves cannot carry a flag that another engine would
  /// honour over the department's own setting.
  final bool night;

  /// A code with no hours, such as supervision: it fills a post but carries no
  /// working hours for the hours limits.
  final bool noHours;

  /// Rule 19 and 20: what kind of shift this is. Only a clinical shift covers a
  /// day; a supervision, administrative or educational shift fills a cell and
  /// counts in the month's number, and never covers a post.
  final String kind;

  /// Rule 33, as amended: this code may carry a surplus post. A code that is
  /// not distributable never appears in the surplus order, and a pair that is
  /// not in the order takes no surplus at all.
  final bool distributable;

  const ShiftCode({
    required this.code,
    this.label = '',
    required this.startMin,
    required this.endMin,
    this.night = false,
    this.noHours = false,
    this.kind = 'clinical',
    // His decision of 28 December 2026, 07:00: a new code starts OPEN. A
    // department that never touched the switch kept a cover-only month - eight
    // doctors at eighteen placing 93 of 144 posts and all eight finishing under
    // their number - because the default was closed and nothing said so. The
    // default is the new code's; a stored department keeps the value it saved,
    // and `fromJson` still reads a missing flag as false so old settings do not
    // change under a head who never chose this.
    this.distributable = true,
  });

  /// Rule 20: only a clinical shift covers a day.
  bool get isClinical => kind.isEmpty || kind == 'clinical';

  /// Rule 28: a code with no hours has no length. The field says so itself
  /// rather than leaving every caller to remember it: a supervision code fills
  /// a post, enters the counts, and gives no hours.
  int get durationMinutes => noHours
      ? 0
      : endMin > startMin
          ? endMin - startMin
          : endMin + 1440 - startMin;

  String get timeRange => '${hhmm(startMin)}-${hhmm(endMin)}';

  ShiftCode copyWith(
          {String? code,
          String? label,
          int? startMin,
          int? endMin,
          bool? night,
          bool? noHours,
          String? kind,
          bool? distributable}) =>
      ShiftCode(
        code: code ?? this.code,
        label: label ?? this.label,
        startMin: startMin ?? this.startMin,
        endMin: endMin ?? this.endMin,
        night: night ?? this.night,
        noHours: noHours ?? this.noHours,
        kind: kind ?? this.kind,
        distributable: distributable ?? this.distributable,
      );

  Map<String, dynamic> toJson() => {
        'code': code,
        'label': label,
        'start': hhmm(startMin),
        'end': hhmm(endMin),
        if (noHours) 'noHours': true,
        if (!isClinical) 'kind': kind,
        if (distributable) 'distributable': true,
      };

  static ShiftCode fromJson(Map<String, dynamic> j) => ShiftCode(
        code: j['code'] as String,
        label: (j['label'] as String?) ?? '',
        startMin: parseHhmm(j['start'] as String),
        endMin: parseHhmm(j['end'] as String),
        night: (j['night'] as bool?) ?? false,
        noHours: (j['noHours'] as bool?) ?? false,
        distributable: (j['distributable'] as bool?) ?? false,
        kind: (j['kind'] as String?) ?? 'clinical',
      );
}

/// The rules of the department, in the form a head of department states them.
class DeptRules {
  final int maxConsecutiveShifts;
  final int maxConsecutiveNights;
  final int minRestHours;

  /// A doctor may not start earlier than the shift they worked the day before
  /// unless they had a day off in between (no C then A next morning).
  final bool noBackwardShiftWithoutDayOff;

  /// Preferred run of the same shift, used as a soft preference only.
  final int blockTarget;

  /// Where the department's night begins. A setting, not a constant: one
  /// department's night starts at 20:00 and another's at 22:00. There is no end
  /// to it: G-25 forbids a night window with an end, a near-night category or a
  /// per-code night flag, and R-44 makes night a question of the start time
  /// alone. A shift that begins before the night start is not a night, however
  /// late it runs.
  final int nightStartMin;
  /// True when the department has actually chosen its night window. The window
  /// has a default (18:00-05:00) so a department is never blocked by it, but a
  /// default the code supplies is not a decision the department made: rule 42
  /// makes the window a setting, and fairness counts nights by it, so the app
  /// has to be able to say "nobody has set this yet" instead of computing a
  /// fairness number on a value nobody chose.
  final bool nightWindowSet;

  /// How far back into the previous month the engine looks for continuity
  /// (setting S22). Five days by default.
  final int lookBackDays;

  /// Rule 37: the block ceilings. Null means the department has not set one,
  /// and an unset ceiling is not reported. They are never enforced.
  final int? blockMaxDays;
  final int? maxBlocks;
  final int? maxSingleDayBlocks;
  final int? maxFamilySwitches;

  /// The department's own hours limits, in hours. Null means the department has
  /// not set one, and an unset limit is never enforced. These are the
  /// department's numbers, not a claim about any country's law.
  final int? maxHoursPerDay;
  final int? maxHoursPerWeek;
  final int? maxHoursPerMonth;
  final int? minHoursPerMonth;

  /// Setting S39, `empty_post_priority`: the order in which posts are left
  /// empty when the shortfall survives the ladder (rule 74 item 4) - a ranked
  /// list of codes, not a number. An empty list means the engine derives the
  /// order from the night definition rather than writing one department's codes
  /// into the code.
  final List<String> emptyPostPriority;

  /// Setting S40, `search_budget`: the ceiling on the shortfall search - two
  /// minutes or 200 attempts, whichever comes first (rule 74 item 3).
  final int searchBudgetMinutes;
  final int searchBudgetAttempts;

  /// Setting S41, `fairness_tolerance`: how far apart two doctors may be on
  /// weekend and holiday days (rule 36), and how far apart two days may be in
  /// surplus shifts (rule 33 item 5). The rules document makes it a setting -
  /// "the tolerance in rules 36 and 33 item 5, now a setting instead of the
  /// number one" - and its default is 1.
  final int fairnessTolerance;

  /// Setting, `fairness_window`: how far apart two doctors may be on the count
  /// of any one shift code (rule 36). A window of 1 means a code may be held by
  /// one doctor more than another, never by two. It is a setting because a
  /// department with a two-week block rotation cannot hold the same window as
  /// one that rotates every week.
  final int fairnessWindow;

  /// How long a month sent for review stays open before it is deemed approved
  /// (setting: review_deadline_hours, default 72). The reminder goes out 24
  /// hours before the deadline. It is shown to the head before he sends, because
  /// it is the number the notice promises his doctors.
  final int reviewDeadlineHours;

  /// Rule 33, as amended: the surplus order - one ranked list of shift-and-day
  /// pairs. A pair not in this list takes no surplus at all; an empty list
  /// falls back to the days with the thinnest cover. There is no per-day
  /// maximum: the list itself is the decision.
  final List<SurplusRow> surplusOrder;

  /// Which weekday a week starts on, 1 = Monday ... 7 = Sunday. The grid and
  /// the week headers read it; nothing assumes Monday.
  final int weekStart;

  /// Rule 26: the days the card sets aside for overtime, as yyyy-MM-dd. When
  /// this list is non-empty the overtime goes to those days and the per-doctor
  /// availability is not used at all: his words were "unless the days there are
  /// already set", which makes the two alternatives, not two fields that both
  /// apply. Empty means the per-doctor availability is what applies.
  final List<String> overtimeDays;

  /// Rule 26: the acceptance percentage the overtime card carries. The rules
  /// file says what it is a percentage OF is not stated and not established, so
  /// the app carries the number to the engine unchanged and never interprets it
  /// itself: inventing a base here would be inventing a rule.
  final int? overtimeAcceptPercent;

  /// Rule 39: what a block owes in days off, and the cap on a run of days off.
  final int daysOffPerLongBlock;
  final int daysOffPerShortBlock;
  final int daysOffBlockThreshold;
  final int maxDaysOffInRow;

  const DeptRules({
    this.maxConsecutiveShifts = 5,
    this.maxConsecutiveNights = 4,
    this.minRestHours = 11,
    this.noBackwardShiftWithoutDayOff = true,
    this.blockTarget = 3,
    this.nightStartMin = 18 * 60,
    this.nightWindowSet = false,
    this.lookBackDays = 5,
    this.blockMaxDays,
    this.maxBlocks,
    this.maxSingleDayBlocks,
    this.maxFamilySwitches,
    this.maxHoursPerDay,
    this.maxHoursPerWeek,
    this.maxHoursPerMonth,
    this.minHoursPerMonth,
    this.reviewDeadlineHours = 72,
    this.fairnessTolerance = 1,
    this.emptyPostPriority = const [],
    this.searchBudgetMinutes = 2,
    this.searchBudgetAttempts = 200,
    this.fairnessWindow = 1,
    this.overtimeDays = const [],
    this.overtimeAcceptPercent,
    this.surplusOrder = const [],
    this.weekStart = 1,
    this.daysOffPerLongBlock = 2,
    this.daysOffPerShortBlock = 1,
    this.daysOffBlockThreshold = 3,
    this.maxDaysOffInRow = 5,
  });

  DeptRules copyWith({
    int? maxConsecutiveShifts,
    int? maxConsecutiveNights,
    int? minRestHours,
    bool? noBackwardShiftWithoutDayOff,
    int? blockTarget,
    int? nightStartMin,
    bool? nightWindowSet,
    int? lookBackDays,
    int? blockMaxDays,
    int? maxBlocks,
    int? maxSingleDayBlocks,
    int? maxFamilySwitches,
    int? maxHoursPerDay,
    int? maxHoursPerWeek,
    int? maxHoursPerMonth,
    int? minHoursPerMonth,
    int? reviewDeadlineHours,
    int? fairnessTolerance,
    List<String>? emptyPostPriority,
    int? searchBudgetMinutes,
    int? searchBudgetAttempts,
    int? fairnessWindow,
    List<SurplusRow>? surplusOrder,
    int? weekStart,
    int? daysOffPerLongBlock,
    int? daysOffPerShortBlock,
    int? daysOffBlockThreshold,
    int? maxDaysOffInRow,
    int? overtimeAcceptPercent,
    List<String>? overtimeDays,
  }) =>
      DeptRules(
        maxConsecutiveShifts: maxConsecutiveShifts ?? this.maxConsecutiveShifts,
        maxConsecutiveNights: maxConsecutiveNights ?? this.maxConsecutiveNights,
        minRestHours: minRestHours ?? this.minRestHours,
        noBackwardShiftWithoutDayOff:
            noBackwardShiftWithoutDayOff ?? this.noBackwardShiftWithoutDayOff,
        blockTarget: blockTarget ?? this.blockTarget,
        nightStartMin: nightStartMin ?? this.nightStartMin,
        nightWindowSet: nightWindowSet ?? this.nightWindowSet,
        lookBackDays: lookBackDays ?? this.lookBackDays,
        blockMaxDays: blockMaxDays ?? this.blockMaxDays,
        maxBlocks: maxBlocks ?? this.maxBlocks,
        maxSingleDayBlocks: maxSingleDayBlocks ?? this.maxSingleDayBlocks,
        maxFamilySwitches: maxFamilySwitches ?? this.maxFamilySwitches,
        maxHoursPerDay: maxHoursPerDay ?? this.maxHoursPerDay,
        maxHoursPerWeek: maxHoursPerWeek ?? this.maxHoursPerWeek,
        maxHoursPerMonth: maxHoursPerMonth ?? this.maxHoursPerMonth,
        minHoursPerMonth: minHoursPerMonth ?? this.minHoursPerMonth,
        reviewDeadlineHours: reviewDeadlineHours ?? this.reviewDeadlineHours,
        fairnessTolerance: fairnessTolerance ?? this.fairnessTolerance,
        emptyPostPriority: emptyPostPriority ?? this.emptyPostPriority,
        searchBudgetMinutes: searchBudgetMinutes ?? this.searchBudgetMinutes,
        searchBudgetAttempts: searchBudgetAttempts ?? this.searchBudgetAttempts,
        fairnessWindow: fairnessWindow ?? this.fairnessWindow,
        surplusOrder: surplusOrder ?? this.surplusOrder,
        weekStart: weekStart ?? this.weekStart,
        daysOffPerLongBlock: daysOffPerLongBlock ?? this.daysOffPerLongBlock,
        daysOffPerShortBlock: daysOffPerShortBlock ?? this.daysOffPerShortBlock,
        daysOffBlockThreshold:
            daysOffBlockThreshold ?? this.daysOffBlockThreshold,
        maxDaysOffInRow: maxDaysOffInRow ?? this.maxDaysOffInRow,
        overtimeAcceptPercent:
            overtimeAcceptPercent ?? this.overtimeAcceptPercent,
        overtimeDays: overtimeDays ?? this.overtimeDays,
      );

  Map<String, dynamic> toJson() => {
        'maxConsecutiveShifts': maxConsecutiveShifts,
        'maxConsecutiveNights': maxConsecutiveNights,
        'minRestHours': minRestHours,
        'noBackwardShiftWithoutDayOff': noBackwardShiftWithoutDayOff,
        'blockTarget': blockTarget,
        'nightStart': hhmm(nightStartMin),
        'nightWindowSet': nightWindowSet,
        'lookBackDays': lookBackDays,
        'blockMaxDays': blockMaxDays,
        'maxBlocks': maxBlocks,
        'maxSingleDayBlocks': maxSingleDayBlocks,
        'maxFamilySwitches': maxFamilySwitches,
        'maxHoursPerDay': maxHoursPerDay,
        'maxHoursPerWeek': maxHoursPerWeek,
        'maxHoursPerMonth': maxHoursPerMonth,
        'minHoursPerMonth': minHoursPerMonth,
        'reviewDeadlineHours': reviewDeadlineHours,
        'fairnessTolerance': fairnessTolerance,
        'emptyPostPriority': emptyPostPriority,
        'searchBudgetMinutes': searchBudgetMinutes,
        'searchBudgetAttempts': searchBudgetAttempts,
        'fairnessWindow': fairnessWindow,
        'overtimeDays': overtimeDays,
        'overtimeAcceptPercent': overtimeAcceptPercent,
        'surplusOrder': [for (final row in surplusOrder) row.toJson()],
        'weekStart': weekStart,
        'daysOffPerLongBlock': daysOffPerLongBlock,
        'daysOffPerShortBlock': daysOffPerShortBlock,
        'daysOffBlockThreshold': daysOffBlockThreshold,
        'maxDaysOffInRow': maxDaysOffInRow,
      };

  /// Every field toJson writes is read back here. It used to read five and
  /// drop the rest, so a saved department's night times, look-back, block
  /// ceilings, hour caps, review deadline, extras and days-off rules all came
  /// back as defaults - the panel showed numbers nobody had set.
  static DeptRules fromJson(Map<String, dynamic> j) {
    int? intOf(String key) => (j[key] as num?)?.toInt();
    return DeptRules(
      maxConsecutiveShifts: intOf('maxConsecutiveShifts') ?? 5,
      maxConsecutiveNights: intOf('maxConsecutiveNights') ?? 4,
      minRestHours: intOf('minRestHours') ?? 11,
      noBackwardShiftWithoutDayOff:
          (j['noBackwardShiftWithoutDayOff'] as bool?) ?? true,
      blockTarget: intOf('blockTarget') ?? 3,
      nightStartMin: j['nightStart'] is String
          ? parseHhmm(j['nightStart'] as String)
          : 18 * 60,
      nightWindowSet: (j['nightWindowSet'] as bool?) ?? false,
      lookBackDays: intOf('lookBackDays') ?? 5,
      blockMaxDays: intOf('blockMaxDays'),
      maxBlocks: intOf('maxBlocks'),
      maxSingleDayBlocks: intOf('maxSingleDayBlocks'),
      maxFamilySwitches: intOf('maxFamilySwitches'),
      maxHoursPerDay: intOf('maxHoursPerDay'),
      maxHoursPerWeek: intOf('maxHoursPerWeek'),
      maxHoursPerMonth: intOf('maxHoursPerMonth'),
      minHoursPerMonth: intOf('minHoursPerMonth'),
      reviewDeadlineHours: intOf('reviewDeadlineHours') ?? 72,
      fairnessTolerance: intOf('fairnessTolerance') ?? 1,
      emptyPostPriority: ((j['emptyPostPriority'] as List?) ?? const [])
          .cast<String>()
          .toList(),
      searchBudgetMinutes: intOf('searchBudgetMinutes') ?? 2,
      searchBudgetAttempts: intOf('searchBudgetAttempts') ?? 200,
      fairnessWindow: intOf('fairnessWindow') ?? 1,
      overtimeDays: ((j['overtimeDays'] as List?) ?? const [])
          .cast<String>()
          .toList(),
      overtimeAcceptPercent: intOf('overtimeAcceptPercent'),
      surplusOrder: [
        for (final row in (j['surplusOrder'] as List?) ?? const [])
          if (row is Map)
            SurplusRow.fromJson(row.cast<String, dynamic>()),
      ],
      weekStart: intOf('weekStart') ?? 1,
      daysOffPerLongBlock: intOf('daysOffPerLongBlock') ?? 2,
      daysOffPerShortBlock: intOf('daysOffPerShortBlock') ?? 1,
      daysOffBlockThreshold: intOf('daysOffBlockThreshold') ?? 3,
      maxDaysOffInRow: intOf('maxDaysOffInRow') ?? 5,
    );
  }
}

/// Rule 33, as amended: one row of the surplus order - a shift code and a
/// weekday. The list is ranked, and a pair that is not in it takes no surplus
/// at all, which is how a department says "no extra on Tuesday".
class SurplusRow {
  final String code;

  /// 1 = Monday ... 7 = Sunday, as DateTime.weekday reads it.
  final int weekday;
  const SurplusRow({required this.code, required this.weekday});

  Map<String, dynamic> toJson() => {'code': code, 'weekday': weekday};
  static SurplusRow fromJson(Map<String, dynamic> j) => SurplusRow(
        code: j['code'] as String,
        weekday: (j['weekday'] as num?)?.toInt() ?? 1,
      );
}

/// A fixed assignment the department insists on, e.g. the head works A every
/// Sunday.
class Pin {
  final String date; // yyyy-MM-dd
  final String code;
  const Pin({required this.date, required this.code});
  Map<String, dynamic> toJson() => {'date': date, 'code': code};
  static Pin fromJson(Map<String, dynamic> j) =>
      Pin(date: j['date'] as String, code: j['code'] as String);
}

/// A leave range with a type, as the department states it: annual, sick,
/// mission. Its days are excluded from placement and printed in the leave block
/// of the sheet.
class LeaveRange {
  final String from;
  final String to;
  final String type;

  const LeaveRange({required this.from, required this.to, this.type = ''});

  List<String> get dates {
    final out = <String>[];
    var d = parseDateKey(from);
    final end = parseDateKey(to);
    while (!d.isAfter(end)) {
      out.add(dateKey(d));
      d = d.add(const Duration(days: 1));
    }
    return out;
  }

  Map<String, dynamic> toJson() =>
      {'from': from, 'to': to, if (type.isNotEmpty) 'type': type};

  static LeaveRange fromJson(Map<String, dynamic> j) => LeaveRange(
        from: j['from'] as String,
        to: j['to'] as String,
        type: (j['type'] as String?) ?? '',
      );
}

class Doctor {
  final String id;
  final String name;
  final String role;
  final int targetShifts;

  /// The doctor's contact number, printed in the contact block of the official
  /// sheet. Optional: a sheet with no numbers prints the block empty.
  final String phone;

  /// The email his account signs in with, when he has one.
  ///
  /// This is the only thing that ties an account to a row: a name is not an
  /// identity (two doctors can share one), and a row id is not something a
  /// person can be asked for. Empty means no account, which is what every row
  /// saved before accounts existed says - the key is written only when it has a
  /// value, so those rows are unchanged byte for byte.
  final String accountEmail;

  /// Empty means every shift code in the department.
  final List<String> allowedCodes;
  final List<String> preferredCodes;
  final List<String> unavailableDates; // yyyy-MM-dd, leave and days off

  /// Leave as ranges with a type. A range's days are also in
  /// [unavailableDates], so the engine and the sheet agree by construction.
  final List<LeaveRange> leave;
  final bool worksWeekends;

  /// Rule 24: which weekdays he works are properties of his row, the same way
  /// his codes are. 1 = Monday ... 7 = Sunday, as DateTime.weekday reads it.
  ///
  /// Empty means every day, exactly as an empty [allowedCodes] means every
  /// code, so a row saved before this field existed builds the month it built
  /// before it - the field cannot move a roster that never set it.
  final Set<int> allowedWeekdays;
  final List<Pin> pins;

  /// Rule 68, item 1: the day this doctor's contract starts, as yyyy-MM-dd.
  /// Null means he was there from the beginning of the month. It lives on the
  /// doctor row because it belongs to his contract (rule 72 reads it too), and
  /// it is copied into the month's own terms when the month is created - a
  /// department edited later must not change what an old month was judged
  /// against (rule 8).
  final String? startDate;

  /// Rule 72: the day this doctor's contract ended, as yyyy-MM-dd. Null means
  /// he has not left. A doctor who left mid-month stays in the month he worked
  /// and the rest of it is an absence under rule 67; the months after it do not
  /// show him at all.
  final String? leftDate;

  /// Rule 26: the overtime available per doctor, counted in shifts, as the card
  /// holds it. This is availability, not a ceiling: the rule sets no per-doctor
  /// maximum and the app adds none. It applies only when the card names no
  /// days - "unless the days there are already set" - and then it is ignored,
  /// not merged (see DeptRules.overtimeDays).
  final int overtimeShifts;

  const Doctor({
    required this.id,
    required this.name,
    this.role = '',
    required this.targetShifts,
    this.phone = '',
    this.accountEmail = '',
    this.allowedCodes = const [],
    this.preferredCodes = const [],
    this.unavailableDates = const [],
    this.leave = const [],
    this.worksWeekends = true,
    this.allowedWeekdays = const {},
    this.pins = const [],
    this.overtimeShifts = 0,
    this.startDate,
    this.leftDate,
  });

  bool allows(String code) =>
      allowedCodes.isEmpty || allowedCodes.contains(code);

  /// The department's weekend, and nothing else. Kept apart from the row's own
  /// days so a reason can say which of the two stopped him.
  bool blockedByWeekend(int weekday, List<int> weekendDays) =>
      !worksWeekends && weekendDays.contains(weekday);

  /// His row's own days, and nothing else.
  bool blockedByWeekdays(int weekday) =>
      allowedWeekdays.isNotEmpty && !allowedWeekdays.contains(weekday);

  /// The one weekday test the whole app asks.
  ///
  /// Rule 24 makes the days properties of his row, so a condition written out
  /// in one place and forgotten in another is a defect, not a variation: the
  /// generator, the repair pass, the validator, the open-post reason and the
  /// grid's edit guard all come through here.
  bool worksOn(int weekday, List<int> weekendDays) =>
      !blockedByWeekend(weekday, weekendDays) && !blockedByWeekdays(weekday);

  Doctor copyWith({
    String? id,
    String? name,
    String? role,
    int? targetShifts,
    String? phone,
    String? accountEmail,
    List<String>? allowedCodes,
    List<String>? preferredCodes,
    List<String>? unavailableDates,
    List<LeaveRange>? leave,
    bool? worksWeekends,
    Set<int>? allowedWeekdays,
    List<Pin>? pins,
    int? overtimeShifts,
    String? startDate,
    String? leftDate,
    // A start date that is set has to be clearable, and `?? this.startDate`
    // cannot express "clear it". The flag says so rather than the caller
    // reaching for a constructor.
    bool clearStartDate = false,
    // The same for the end of a contract: an end date that is set has to be
    // clearable, because a contract that was extended is corrected, not deleted.
    bool clearLeftDate = false,
  }) =>
      Doctor(
        id: id ?? this.id,
        name: name ?? this.name,
        role: role ?? this.role,
        targetShifts: targetShifts ?? this.targetShifts,
        phone: phone ?? this.phone,
        accountEmail: accountEmail ?? this.accountEmail,
        allowedCodes: allowedCodes ?? this.allowedCodes,
        preferredCodes: preferredCodes ?? this.preferredCodes,
        unavailableDates: unavailableDates ?? this.unavailableDates,
        leave: leave ?? this.leave,
        worksWeekends: worksWeekends ?? this.worksWeekends,
        allowedWeekdays: allowedWeekdays ?? this.allowedWeekdays,
        pins: pins ?? this.pins,
        overtimeShifts: overtimeShifts ?? this.overtimeShifts,
        startDate: clearStartDate ? null : (startDate ?? this.startDate),
        leftDate: clearLeftDate ? null : (leftDate ?? this.leftDate),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'role': role,
        'targetShifts': targetShifts,
        if (phone.isNotEmpty) 'phone': phone,
        if (accountEmail.isNotEmpty) 'accountEmail': accountEmail,
        if (leave.isNotEmpty) 'leave': leave.map((l) => l.toJson()).toList(),
        'allowedCodes': allowedCodes,
        'preferredCodes': preferredCodes,
        'unavailableDates': unavailableDates,
        'worksWeekends': worksWeekends,
        // Written only when it says something, so every row that never set it
        // stays byte for byte the row it was.
        if (allowedWeekdays.isNotEmpty)
          'allowedWeekdays': (allowedWeekdays.toList()..sort()),
        'pins': pins.map((p) => p.toJson()).toList(),
        if (overtimeShifts != 0) 'overtimeShifts': overtimeShifts,
        if (startDate != null) 'startDate': startDate,
        if (leftDate != null) 'leftDate': leftDate,
      };

  /// The shifts this doctor must work in a given month, pro-rated over the days
  /// his contract covers it.
  ///
  /// His rule, 22 December 2026: "كدة كده بيتحدد عدد الشفتات المطلوبة في الشهر
  /// و علي اساسها عدد الايام اللي هيشتغلها من الشهر هتكون نصابة بنسبتها" - the
  /// month's target multiplied by the days he works over the month's days.
  ///
  /// The denominator is the month's own days, not the working days: that is the
  /// same denominator his leave rule already counts Friday and Saturday in, and
  /// two answers to "how long is this month" would be one too many.
  ///
  /// A doctor with no contract dates, or whose dates span the month, gets the
  /// full target to the shift - the ratio is exactly 1 - so no roster built
  /// before this rule moves by a single shift. The result rounds to the nearest
  /// shift, halves up.
  int targetFor(int year, int month, {bool prorate = true, int? base}) {
    // Rule 73 item 4: the same proration, over a number the caller supplies.
    // The leave path passes the month's own base, because a month that already
    // carries a number (14) must be prorated, not returned as it stands - and
    // it must be prorated from the base every time, so a second leave on the
    // same month gives the same answer as one leave covering both days.
    final number = base ?? targetShifts;
    if (!prorate) return number;
    final daysInMonth = DateTime(year, month + 1, 0).day;
    var from = DateTime(year, month, 1);
    var to = DateTime(year, month, daysInMonth);
    final start = startDate == null ? null : DateTime.tryParse(startDate!);
    final left = leftDate == null ? null : DateTime.tryParse(leftDate!);
    if (start != null && start.isAfter(from)) from = start;
    if (left != null && left.isBefore(to)) to = left;
    // Rule 67: a day he is away is not a day he can work, so it is not a day
    // his number is measured over. `unavailableDates` carries the leave ranges
    // too, so this reads one list and the sheet and the engine agree.
    final away = unavailableDates.toSet();
    var active = 0;
    for (var d = from; !d.isAfter(to); d = DateTime(d.year, d.month, d.day + 1)) {
      if (away.contains(dateKey(d))) continue;
      active++;
    }
    if (active >= daysInMonth) return number;
    return (number * active / daysInMonth).round();
  }

  static Doctor fromJson(Map<String, dynamic> j) => Doctor(
        id: j['id'] as String,
        name: j['name'] as String,
        role: (j['role'] as String?) ?? '',
        targetShifts: (j['targetShifts'] as num).toInt(),
        phone: (j['phone'] as String?) ?? '',
        accountEmail: (j['accountEmail'] as String?) ?? '',
        leave: [
          for (final l in (j['leave'] as List? ?? const []))
            LeaveRange.fromJson((l as Map).cast<String, dynamic>())
        ],
        allowedCodes:
            ((j['allowedCodes'] as List?) ?? const []).cast<String>().toList(),
        preferredCodes: ((j['preferredCodes'] as List?) ?? const [])
            .cast<String>()
            .toList(),
        unavailableDates: ((j['unavailableDates'] as List?) ?? const [])
            .cast<String>()
            .toList(),
        worksWeekends: (j['worksWeekends'] as bool?) ?? true,
        allowedWeekdays: ((j['allowedWeekdays'] as List?) ?? const [])
            .map((e) => (e as num).toInt())
            .toSet(),
        overtimeShifts: (j['overtimeShifts'] as num?)?.toInt() ?? 0,
        startDate: j['startDate'] as String?,
        leftDate: j['leftDate'] as String?,
        pins: ((j['pins'] as List?) ?? const [])
            .map((e) => Pin.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
      );
}

/// A whole department: its shifts, what each weekday asks for, its rules and
/// its doctors.
/// The five steps of the guided path, in the order they are asked (rule 2 and
/// rule 64). Named here so the gate, the wizard and a saved department agree on
/// what "every step" means without a second list to drift.
const List<String> setupStepKeys = [
  'hospital',
  'codes',
  'cover',
  'limits',
  'doctors',
];

class DepartmentConfig {
  /// Stable for the life of the department: it is what an account-backed store
  /// keys on, and what a month belongs to. Never reused for another department.
  final String id;

  /// The account that owns this department. Null means it has not been claimed
  /// by an account yet - the local, no-account case the app ships with today.
  final String? owner;

  /// Bumped on every save. It is what lets a local edit and an account edit be
  /// compared later instead of one silently overwriting the other.
  final int revision;
  final String? updatedAt;
  final String name;
  final String hospital;

  /// The head of department, as he signs: his name and his title. This is the
  /// only identity the app approves under. It is never taken from a doctor row,
  /// so an approval can never name someone who did not approve.
  final String headName;
  final String headTitle;

  /// Rule 60: the two lines the printed page signs with, in the department's
  /// own words. The words here are the visible default a head edits, not a
  /// constant of the code: an empty line prints nothing under it.
  final String chiefSignature;
  final String directorSignature;

  /// Rule 60: the name above the second signature line. The head's own name is
  /// [headName], printed above the first line; the director is not in the
  /// department's list of doctors, so his name needs its own field.
  final String directorName;

  /// Keyed by DateTime.weekday (1 = Monday ... 7 = Sunday). This is the
  /// weekday *default*: rule 21 lets a single date carry its own cover, and a
  /// date with no entry in [dayCover] uses this.
  final Map<int, List<String>> coverage;

  /// Rule 21: a day may set its own posts. Keyed by the date as the rest of the
  /// app writes it (yyyy-mm-dd). A date with no entry here takes [coverage] for
  /// its weekday, so a department that never sets a day behaves exactly as it
  /// did before this field existed.
  final Map<String, List<String>> dayCover;
  final List<ShiftCode> shiftCodes;
  final DeptRules rules;
  final List<Doctor> doctors;

  /// Weekday numbers treated as the weekend for fairness tracking.
  final List<int> weekendDays;

  /// The department's own logo, as a data URI, kept on the device with the rest
  /// of the config. Null means no logo: the app shows nothing, not an empty
  /// frame.
  final String? logoDataUri;

  /// Official holidays, as dates. They are counted in fairness like a weekend
  /// day (rule 25); they do not remove a day's cover.
  final List<String> holidays;

  /// Rule 60: the leave names the department uses, in its own words. Empty
  /// means the department has not named one yet; the app never supplies a type
  /// of its own, because a leave type is the department's word.
  final List<String> leaveTypes;

  /// Rule 50 and S30: the paper the printable page is laid out for.
  /// True while the department still carries the starter codes and cover the app
  /// offers a new user. The screens say so and the head can clear them.
  final bool isStarter;

  final String paperSize;

  /// Rule 66: the settings have a version, bumped every time a save changes
  /// them. A month records the version it was built under, so a reader can tell
  /// which numbers and limits produced it.
  final int settingsVersion;

  /// How long the doctors have to answer when a month is sent for review, in
  /// hours. A department setting rather than a constant: departments differ, and
  /// the head should not have to ask for a code change to move his own window.
  /// The review records the hours it was sent under, so moving this later does
  /// not rewrite a month already sent.
  final int reviewHours;

  /// Where the logo sits in the header: left, center or right. The app header
  /// and the printed sheet both follow it.
  final String logoPosition;

  /// Whether a doctor's month target is pro-rated over the days his contract
  /// covers. True by default, because that is his rule; a department that wants
  /// a flat target for a part-timer sets it false and gets today's behaviour.
  final bool prorateTarget;

  /// Rule 2, in its own words: "no month is built until he answers ... every
  /// number is confirmed, even when he keeps the default." The five steps of
  /// the guided path, each confirmed by the user on the screen that holds its
  /// numbers. A step absent from this set has not been confirmed, and a
  /// department with any step unconfirmed cannot build: a number nobody
  /// confirmed is not a decision he made.
  ///
  /// Empty by default, deliberately. A default that assumed the answers were
  /// confirmed would be the silent edit rule 2 exists to stop, and a department
  /// saved before this field existed reads back with nothing confirmed - which
  /// is the truth about it.
  final Set<String> confirmedSteps;

  const DepartmentConfig({
    required this.id,
    this.owner,
    this.revision = 1,
    this.updatedAt,
    required this.name,
    required this.hospital,
    this.headName = '',
    this.headTitle = '',
    this.chiefSignature = 'Chief, A & E Dept',
    this.directorSignature = 'Director, Medical Administration',
    this.directorName = '',
    required this.coverage,
    this.dayCover = const {},
    required this.shiftCodes,
    this.rules = const DeptRules(),
    required this.doctors,
    this.weekendDays = const [],
    this.logoDataUri,
    this.logoPosition = 'center',
    this.isStarter = false,
    this.paperSize = 'A4',
    this.settingsVersion = 1,
    this.reviewHours = 72,
    this.holidays = const [],
    this.leaveTypes = const [],
    this.prorateTarget = true,
    this.confirmedSteps = const {},
  });

  /// Whether this shift is a night in *this* department's window.
  /// How the head signs an approved month: his name, and his title when he has
  /// set one. Empty when the department has no head identity yet.
  String get headSignature => headName.trim().isEmpty
      ? ''
      : [headName.trim(), headTitle.trim()]
          .where((p) => p.isNotEmpty)
          .join(', ');

  /// Every step of the guided path confirmed, which is what rule 2 asks before
  /// a month is built.
  bool get allStepsConfirmed =>
      setupStepKeys.every((step) => confirmedSteps.contains(step));

  /// The steps still unanswered. Named rather than counted, so a screen can say
  /// which one is open instead of "something is missing".
  List<String> get unconfirmedSteps => [
        for (final step in setupStepKeys)
          if (!confirmedSteps.contains(step)) step
      ];

  /// This department with [steps] confirmed.
  DepartmentConfig confirming(Iterable<String> steps) =>
      copyWith(confirmedSteps: {...confirmedSteps, ...steps});

  bool isNightShift(String code) {
    final shift = shiftByCode(code);
    if (shift == null) return false;
    // R-44 and G-25: a night is decided by the start time alone. There is no
    // window with an end, so a shift that starts before the night start is not
    // a night however far into the small hours it runs.
    return shift.startMin >= rules.nightStartMin;
  }

  ShiftCode? shiftByCode(String code) {
    for (final s in shiftCodes) {
      if (s.code == code) return s;
    }
    return null;
  }

  Doctor? doctorById(String id) {
    for (final d in doctors) {
      if (d.id == id) return d;
    }
    return null;
  }

  /// The weekday default, read in this one place so the rule-21 seam stays
  /// closed: nothing else in the app may read [coverage] directly.
  List<String> weekdayCover(int weekday) => coverage[weekday] ?? const [];

  /// Rule 21: the posts for a date - the day's own cover when the head set one,
  /// the weekday's default otherwise. Every caller that holds a date uses this.
  List<String> postsFor(DateTime day) {
    final own = dayCover[dateKey(day)];
    return _definedPosts(own ?? weekdayCover(day.weekday));
  }

  /// The posts of a cover list, minus any code the department no longer
  /// defines. A code deleted from the shift list used to leave its posts in the
  /// cover: the month then carried posts nobody could be given a time for, the
  /// requirement counted them, and the solver answered `KeyError` for a code it
  /// had never been sent. The department's cover is the cover of the codes it
  /// defines - an orphan entry is ignored here, and the wizard strips it on
  /// delete so it is not kept in the settings either.
  List<String> _definedPosts(List<String> codes) =>
      [for (final c in codes) if (shiftByCode(c) != null) c];

  /// True when this date carries cover of its own (rule 21).
  bool hasDayCover(DateTime day) => dayCover.containsKey(dateKey(day));

  /// Set one date's cover. A null list, or one equal to the weekday's default,
  /// removes the override: a day that agrees with the rule is not an exception
  /// and must not read as one. The settings version is bumped by the store on
  /// save (rule 66), not here.
  DepartmentConfig withDayCover(DateTime day, List<String>? codes) {
    final next = Map<String, List<String>>.from(dayCover);
    final key = dateKey(day);
    if (codes == null || _samePosts(codes, weekdayCover(day.weekday))) {
      next.remove(key);
    } else {
      next[key] = List<String>.unmodifiable(codes);
    }
    return copyWith(dayCover: next);
  }

  static bool _samePosts(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    final x = [...a]..sort();
    final y = [...b]..sort();
    for (var i = 0; i < x.length; i++) {
      if (x[i] != y[i]) return false;
    }
    return true;
  }

  /// Every date in the given month that carries cover of its own (rule 21),
  /// oldest first.
  List<String> dayCoversIn(int year, int month) {
    final prefix = '${year.toString().padLeft(4, '0')}-'
        '${month.toString().padLeft(2, '0')}-';
    return dayCover.keys.where((k) => k.startsWith(prefix)).toList()..sort();
  }

  /// The posts a week asks for, counting a day's own cover where one falls in
  /// that week (rule 21). Anchored to a real week because an override is a date:
  /// a total summed from the weekday values alone contradicts the month it
  /// describes the moment one day carries its own cover.
  int postsInWeekOf(DateTime anyDayInWeek) {
    final monday =
        anyDayInWeek.subtract(Duration(days: anyDayInWeek.weekday - 1));
    var total = 0;
    for (var i = 0; i < 7; i++) {
      total +=
          postsFor(DateTime(monday.year, monday.month, monday.day + i)).length;
    }
    return total;
  }

  /// The weekly total with no date in hand: the week of [anchor], today when it
  /// is not given. Every screen that shows "posts a week" uses this, so a day
  /// with its own cover is counted rather than hidden behind its weekday.
  int postsPerWeek({DateTime? anchor}) =>
      postsInWeekOf(anchor ?? DateTime.now());

  /// The posts the cover asks for in one month, counted day by day through
  /// [postsFor] so a day's own cover counts (rule 21).
  int postsInMonth(int year, int month) {
    final days = DateTime(year, month + 1, 0).day;
    var total = 0;
    for (var d = 1; d <= days; d++) {
      total += postsFor(DateTime(year, month, d)).length;
    }
    return total;
  }

  int get monthlyDemand {
    if (doctors.isEmpty) return 0;
    final now = DateTime.now();
    return postsInMonth(now.year, now.month);
  }

  DepartmentConfig copyWith({
    String? owner,
    int? revision,
    String? updatedAt,
    String? name,
    String? hospital,
    String? headName,
    String? headTitle,
    String? chiefSignature,
    String? directorSignature,
    String? directorName,
    Map<int, List<String>>? coverage,
    Map<String, List<String>>? dayCover,
    List<ShiftCode>? shiftCodes,
    DeptRules? rules,
    List<Doctor>? doctors,
    List<int>? weekendDays,
    String? logoDataUri,
    String? logoPosition,
    bool? isStarter,
    String? paperSize,
    List<String>? holidays,
    Set<String>? confirmedSteps,
    int? settingsVersion,
    int? reviewHours,
    List<String>? leaveTypes,
    bool? prorateTarget,
  }) =>
      DepartmentConfig(
        id: id,
        owner: owner ?? this.owner,
        revision: revision ?? this.revision,
        updatedAt: updatedAt ?? this.updatedAt,
        name: name ?? this.name,
        hospital: hospital ?? this.hospital,
        headName: headName ?? this.headName,
        headTitle: headTitle ?? this.headTitle,
        chiefSignature: chiefSignature ?? this.chiefSignature,
        directorSignature: directorSignature ?? this.directorSignature,
        directorName: directorName ?? this.directorName,
        coverage: coverage ?? this.coverage,
        dayCover: dayCover ?? this.dayCover,
        shiftCodes: shiftCodes ?? this.shiftCodes,
        rules: rules ?? this.rules,
        doctors: doctors ?? this.doctors,
        weekendDays: weekendDays ?? this.weekendDays,
        logoDataUri: logoDataUri ?? this.logoDataUri,
        logoPosition: logoPosition ?? this.logoPosition,
        isStarter: isStarter ?? this.isStarter,
        paperSize: paperSize ?? this.paperSize,
        holidays: holidays ?? this.holidays,
        settingsVersion: settingsVersion ?? this.settingsVersion,
        reviewHours: reviewHours ?? this.reviewHours,
        leaveTypes: leaveTypes ?? this.leaveTypes,
        prorateTarget: prorateTarget ?? this.prorateTarget,
        confirmedSteps: confirmedSteps ?? this.confirmedSteps,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'owner': owner,
        'revision': revision,
        'updatedAt': updatedAt,
        'name': name,
        'hospital': hospital,
        'headName': headName,
        'headTitle': headTitle,
        'chiefSignature': chiefSignature,
        'directorSignature': directorSignature,
        'directorName': directorName,
        'coverage': coverage.map((k, v) => MapEntry(k.toString(), v)),
        'dayCover': dayCover,
        'shiftCodes': shiftCodes.map((s) => s.toJson()).toList(),
        'rules': rules.toJson(),
        'doctors': doctors.map((d) => d.toJson()).toList(),
        'weekendDays': weekendDays,
        'logoDataUri': logoDataUri,
        'logoPosition': logoPosition,
        'isStarter': isStarter,
        'paperSize': paperSize,
        'prorateTarget': prorateTarget,
        'holidays': holidays,
        'settingsVersion': settingsVersion,
        'reviewHours': reviewHours,
        'leaveTypes': leaveTypes,
        'confirmedSteps': confirmedSteps.toList(),
      };

  static DepartmentConfig fromJson(Map<String, dynamic> j) => DepartmentConfig(
        id: j['id'] as String,
        owner: j['owner'] as String?,
        revision: (j['revision'] as num?)?.toInt() ?? 1,
        updatedAt: j['updatedAt'] as String?,
        name: j['name'] as String,
        hospital: (j['hospital'] as String?) ?? '',
        coverage: ((j['coverage'] as Map?) ?? const {}).map(
          (k, v) => MapEntry(int.parse(k.toString()), (v as List).cast<String>().toList()),
        ),
        dayCover: ((j['dayCover'] as Map?) ?? const {}).map(
          (k, v) => MapEntry(k.toString(), (v as List).cast<String>().toList()),
        ),
        shiftCodes: ((j['shiftCodes'] as List?) ?? const [])
            .map((e) => ShiftCode.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
        rules: DeptRules.fromJson(((j['rules'] as Map?) ?? const {}).cast<String, dynamic>()),
        doctors: ((j['doctors'] as List?) ?? const [])
            .map((e) => Doctor.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
        weekendDays: ((j['weekendDays'] as List?) ?? const [])
            .map((e) => (e as num).toInt())
            .toList(),
        logoDataUri: j['logoDataUri'] as String?,
        logoPosition: (j['logoPosition'] as String?) ?? 'left',
        headName: (j['headName'] as String?) ?? '',
        headTitle: (j['headTitle'] as String?) ?? '',
        chiefSignature:
            (j['chiefSignature'] as String?) ?? 'Chief, A & E Dept',
        directorSignature:
            (j['directorSignature'] as String?) ?? 'Director, Medical Administration',
        directorName: (j['directorName'] as String?) ?? '',
        isStarter: (j['isStarter'] as bool?) ?? false,
        paperSize: (j['paperSize'] as String?) ?? 'A4',
        prorateTarget: (j['prorateTarget'] as bool?) ?? true,
        holidays: ((j['holidays'] as List?) ?? const []).cast<String>().toList(),
        settingsVersion: (j['settingsVersion'] as num?)?.toInt() ?? 1,
        reviewHours: (j['reviewHours'] as num?)?.toInt() ?? 72,
        confirmedSteps: ((j['confirmedSteps'] as List?) ?? const [])
            .map((e) => e.toString())
            .toSet(),
        leaveTypes: ((j['leaveTypes'] as List?) ?? const [])
            .cast<String>()
            .toList(),
      );
}

/// One post in one day: a shift code plus the doctor who holds it.
class Slot {
  final String code;
  String? doctorId;
  /// True when the head fixed this post to its doctor. Mutable because the pin
  /// is decided after the post exists: `_placePins` used to REPLACE the slot
  /// with a pinned copy, which left every reference to the old slot - the map's
  /// own post among them - pointing at a post that was no longer in the month.
  bool pinned;
  final List<String> issues;

  Slot({required this.code, this.doctorId, this.pinned = false, List<String>? issues})
      : issues = issues ?? <String>[];

  bool get filled => doctorId != null;

  Slot copy() => Slot(
        code: code,
        doctorId: doctorId,
        pinned: pinned,
        issues: List<String>.from(issues),
      );

  /// The same post with another of the department's codes on it: rule 57's
  /// hand may change what the cell is, not only who is in it.
  Slot withCode(String newCode) => Slot(
        code: newCode,
        doctorId: doctorId,
        pinned: pinned,
        issues: List<String>.from(issues),
      );
}

/// Rule 13: a generated month is a draft until it is saved or approved. A
/// draft does not print, does not export and does not carry to the next month.
/// Where a month stands. `inReview` is the month sent to the doctors and not
/// yet settled: it is neither a draft the head may rebuild nor an approved
/// month the rota may read, and every switch over this enum has to say what
/// it looks like rather than fall through to one of the other two.
enum MonthState { draft, saved, inReview, approved }

/// What a month was built against: the number each doctor was given for that
/// month, the department's settings as they stood at the moment of building,
/// and which settings version that was.
///
/// Three rules rest on this record travelling with the month:
///   rule 18 - a month's numbers belong to that month, so changing a doctor's
///             number today cannot rewrite a month built yesterday;
///   rule 8  - a month is judged by the settings it was built with, so a limit
///             tightened later does not re-judge it;
///   rule 66 - settings have versions, and a month names the one it was built
///             under.
/// Rule 67: a doctor who leaves the month partway through, as the month records
/// it.
///
/// The record is written once, when the month is built, and never recomputed
/// from today's department: a month judged against a live doctor row is not
/// judged (rule 8, and item 21 of the plan). It carries what the rule asks to be
/// recorded - the hours he worked before he went, the number he was reduced to,
/// and the shifts his absence left uncovered with the reason each is open.
class MonthAbsence {
  final String doctorId;

  /// The first day he is away, yyyy-MM-dd.
  final String from;

  /// The last day he is away. Null means to the end of the month.
  final String? to;

  /// Rule 67 item 1 and item 22: the hours he worked before the absence,
  /// counted the way rule 29 counts hours - each shift at the length of its own
  /// code, so a code with no hours adds nothing.
  final int hoursBeforeAbsence;

  /// Item 22: the number he was reduced to for this month, which is what he
  /// actually worked before he went.
  final int reducedNumber;

  final String reason;

  /// Item 22: the shifts his absence left uncovered, each with its reason.
  final List<UnfilledPost> uncovered;

  /// Item 13: who could take each uncovered shift, drawn from the same hard set
  /// the build itself uses - available that day, allowed the code, not already
  /// working, and inside the rest and run limits - with what each of them holds
  /// against his own number. A suggestion, never a placement: the head decides
  /// (rule 67 item 8).
  final List<CoverSuggestion> cover;

  const MonthAbsence({
    required this.doctorId,
    required this.from,
    this.to,
    this.hoursBeforeAbsence = 0,
    this.reducedNumber = 0,
    this.reason = '',
    this.uncovered = const [],
    this.cover = const [],
  });

  MonthAbsence copyWith({
    int? hoursBeforeAbsence,
    int? reducedNumber,
    List<UnfilledPost>? uncovered,
    List<CoverSuggestion>? cover,
  }) =>
      MonthAbsence(
        doctorId: doctorId,
        from: from,
        to: to,
        hoursBeforeAbsence: hoursBeforeAbsence ?? this.hoursBeforeAbsence,
        reducedNumber: reducedNumber ?? this.reducedNumber,
        reason: reason,
        uncovered: uncovered ?? this.uncovered,
        cover: cover ?? this.cover,
      );

  /// True when [date] (yyyy-MM-dd) falls inside the absence.
  bool covers(String date) {
    if (date.compareTo(from) < 0) return false;
    final last = to;
    if (last == null || last.isEmpty) return true;
    return date.compareTo(last) <= 0;
  }

  Map<String, dynamic> toJson() => {
        'doctorId': doctorId,
        'from': from,
        if (to != null) 'to': to,
        'hoursBeforeAbsence': hoursBeforeAbsence,
        'reducedNumber': reducedNumber,
        if (reason.isNotEmpty) 'reason': reason,
        if (uncovered.isNotEmpty)
          'uncovered': uncovered.map((u) => u.toJson()).toList(),
        if (cover.isNotEmpty) 'cover': cover.map((c) => c.toJson()).toList(),
      };

  static MonthAbsence fromJson(Map<String, dynamic> j) => MonthAbsence(
        doctorId: j['doctorId'] as String,
        from: j['from'] as String,
        to: j['to'] as String?,
        hoursBeforeAbsence: (j['hoursBeforeAbsence'] as num?)?.toInt() ?? 0,
        reducedNumber: (j['reducedNumber'] as num?)?.toInt() ?? 0,
        reason: j['reason'] as String? ?? '',
        uncovered: [
          for (final u in (j['uncovered'] as List?) ?? const [])
            UnfilledPost.fromJson((u as Map).cast<String, dynamic>()),
        ],
        cover: [
          for (final c in (j['cover'] as List?) ?? const [])
            CoverSuggestion.fromJson((c as Map).cast<String, dynamic>()),
        ],
      );
}

/// Item 13: one doctor who could take one uncovered shift, and what it would
/// cost him. Data only - the screen writes the sentence, and the head decides.
class CoverSuggestion {
  final String date;
  final String code;
  final String doctorId;

  /// What he already holds this month, and the number he must reach.
  final int worked;
  final int number;

  const CoverSuggestion({
    required this.date,
    required this.code,
    required this.doctorId,
    this.worked = 0,
    this.number = 0,
  });

  /// True when taking the shift leaves him at or below his own number. False
  /// means it would be overtime, which rule 67 item 6 makes the last resort and
  /// the head's decision.
  bool get withinNumber => worked < number;

  Map<String, dynamic> toJson() => {
        'date': date,
        'code': code,
        'doctorId': doctorId,
        'worked': worked,
        'number': number,
      };

  static CoverSuggestion fromJson(Map<String, dynamic> j) => CoverSuggestion(
        date: j['date'] as String,
        code: j['code'] as String,
        doctorId: j['doctorId'] as String,
        worked: (j['worked'] as num?)?.toInt() ?? 0,
        number: (j['number'] as num?)?.toInt() ?? 0,
      );
}

/// Rule 68: a doctor whose contract starts mid-month, as the month records it.
///
/// Item 23 of the plan: the days he was available from his start date, the
/// capacity his number adds, and the shifts that were re-reviewed because the
/// capacity rose. Days before he arrived are untouched (rule 68 item 5), and
/// what he worked before he arrived stays in his own account (item 8).
class MonthJoin {
  final String doctorId;
  final String startDate;

  /// Days from the start date to the end of the month, both counted.
  final int daysAvailable;

  /// The shifts his number adds to the month's capacity.
  final int capacityAdded;

  /// The shifts re-reviewed because the capacity rose (rule 68 item 6), as
  /// `yyyy-MM-dd|CODE`.
  final List<String> reReviewed;

  /// Rule 68 item 1: his quota in hours, and the average shift length it was
  /// computed from, in minutes.
  ///
  /// A joiner has worked nothing, so there is no mix of his own to convert. The
  /// stand-in is the average length of the codes he may work, weighted by what
  /// the department's cover asks of those codes this month. It uses two settings
  /// that already exist and invents none, and it degrades correctly: allowed
  /// everything gives the department's own mix, allowed only days gives days.
  /// It is a derived stand-in and not a rule 29 conversion, and it is recorded
  /// with its derivation so it can be checked rather than trusted.
  final int quotaHours;
  final int averageShiftMinutes;

  /// How the average was weighted: `cover` (by the department's cover for the
  /// codes he may work), `codes` (their own average, when the cover asks nothing
  /// of any of them), or `none` (no code he may work carries hours).
  final String weightedBy;

  const MonthJoin({
    required this.doctorId,
    required this.startDate,
    this.daysAvailable = 0,
    this.capacityAdded = 0,
    this.reReviewed = const [],
    this.quotaHours = 0,
    this.averageShiftMinutes = 0,
    this.weightedBy = 'none',
  });

  Map<String, dynamic> toJson() => {
        'doctorId': doctorId,
        'startDate': startDate,
        'daysAvailable': daysAvailable,
        'capacityAdded': capacityAdded,
        if (reReviewed.isNotEmpty) 'reReviewed': reReviewed,
        'quotaHours': quotaHours,
        'averageShiftMinutes': averageShiftMinutes,
        'weightedBy': weightedBy,
      };

  static MonthJoin fromJson(Map<String, dynamic> j) => MonthJoin(
        doctorId: j['doctorId'] as String,
        startDate: j['startDate'] as String,
        daysAvailable: (j['daysAvailable'] as num?)?.toInt() ?? 0,
        capacityAdded: (j['capacityAdded'] as num?)?.toInt() ?? 0,
        reReviewed:
            ((j['reReviewed'] as List?) ?? const []).cast<String>().toList(),
        quotaHours: (j['quotaHours'] as num?)?.toInt() ?? 0,
        averageShiftMinutes: (j['averageShiftMinutes'] as num?)?.toInt() ?? 0,
        weightedBy: j['weightedBy'] as String? ?? 'none',
      );
}

class MonthTerms {
  /// doctorId -> the number of shifts that doctor was given for this month.
  final Map<String, int> numbers;

  /// doctorId -> the number the month's [numbers] entry was derived from,
  /// before any leave prorated it. Rule 73 item 4 prorates a doctor's number
  /// over the days he is available, and a proration done from an already
  /// prorated number compounds: two separate leaves would each cut what the
  /// last one left. Written once, when the month is built or when the head
  /// sets a number himself, and never rewritten by a proration.
  ///
  /// Empty on a month written before this field existed. The reader then takes
  /// the month's current number as the base, which leaves every such month
  /// exactly as it was until a leave is approved on it.
  final Map<String, int> baseNumbers;

  /// DepartmentConfig.toJson() at the moment the month was built. Null on a
  /// month written before this record existed; the reader then falls back to
  /// the live settings and says so.
  final Map<String, dynamic>? settings;

  /// The settings version the snapshot belongs to.
  final int settingsVersion;

  /// When the snapshot was taken, so a reader can say which day's settings
  /// these were even after several versions have passed.
  final String? takenAt;

  /// Rules 67 and 68, item 20: the month's own copies, beside [numbers]. They
  /// live here and not on the Doctor for the reason rule 8 exists: a department
  /// edited later must not silently change what an old month was judged against.
  final List<MonthAbsence> absences;
  final Map<String, String> startDates;
  final List<MonthJoin> joins;

  /// Days a doctor was off rather than working or away: the sheet's own "off"
  /// mark, which is neither a shift nor leave. Kept per doctor as date keys,
  /// because a month that counts an off day as a missing shift tells the doctor
  /// he is short for a day he was resting.
  final Map<String, List<String>> offDays;

  /// The code decisions the person made on the import screen, the sheet's own
  /// text -> the kind it was decided to be (`shift`, `leave`, `dayOff`,
  /// `ignore`). Stored with the month for the same reason the settings snapshot
  /// is: an imported month that cannot say what its own codes meant is a month
  /// nobody can read back, and reopening the import asks the same questions a
  /// second time as if the first answers never existed.
  final Map<String, String> importMapping;

  /// The hospital the sheet's header named, as the sheet wrote it. Null on a
  /// generated month, and on an imported one whose header named no hospital.
  final String? importHospital;

  const MonthTerms({
    this.numbers = const {},
    this.baseNumbers = const {},
    this.settings,
    this.settingsVersion = 0,
    this.takenAt,
    this.absences = const [],
    this.startDates = const {},
    this.joins = const [],
    this.offDays = const {},
    this.importMapping = const {},
    this.importHospital,
  });

  bool get isEmpty =>
      numbers.isEmpty &&
      settings == null &&
      absences.isEmpty &&
      startDates.isEmpty &&
      joins.isEmpty &&
      offDays.isEmpty &&
      importMapping.isEmpty &&
      importHospital == null;

  /// The number for a doctor this month, or null when this record does not
  /// carry him (an older month, or a doctor who joined after it was built).
  int? numberFor(String doctorId) => numbers[doctorId];

  int get totalNumbers => numbers.values.fold(0, (a, b) => a + b);

  MonthTerms withNumber(String doctorId, int number) => MonthTerms(
        numbers: {...numbers, doctorId: number},
        baseNumbers: baseNumbers,
        settings: settings,
        settingsVersion: settingsVersion,
        takenAt: takenAt,
        absences: absences,
        startDates: startDates,
        joins: joins,
        offDays: offDays,
        importMapping: importMapping,
        importHospital: importHospital,
      );

  /// The head sets the number himself: it becomes both the month's number and
  /// its base, because his own number is the decision, not a calculation.
  MonthTerms withBaseNumber(String doctorId, int number) => MonthTerms(
        numbers: {...numbers, doctorId: number},
        baseNumbers: {...baseNumbers, doctorId: number},
        settings: settings,
        settingsVersion: settingsVersion,
        takenAt: takenAt,
        absences: absences,
        startDates: startDates,
        joins: joins,
        offDays: offDays,
        importMapping: importMapping,
        importHospital: importHospital,
      );

  /// A proration writes the month's number and leaves the base alone: that is
  /// the whole point of the base, and a proration that moved it would compound
  /// on the next one.
  MonthTerms withProratedNumber(String doctorId, int number) =>
      withNumber(doctorId, number);

  /// The same record with the doctor's number taken back out, so the month
  /// falls back to the department's own row. The pair of [withNumber]: a head
  /// who clears the field means "as it was", not "zero shifts".
  MonthTerms withoutNumber(String doctorId) => MonthTerms(
        numbers: {...numbers}..remove(doctorId),
        baseNumbers: {...baseNumbers}..remove(doctorId),
        settings: settings,
        settingsVersion: settingsVersion,
        takenAt: takenAt,
        absences: absences,
        startDates: startDates,
        joins: joins,
        offDays: offDays,
        importMapping: importMapping,
        importHospital: importHospital,
      );

  /// The absence record for a doctor, or null when the month has none.
  MonthAbsence? absenceFor(String doctorId) {
    for (final a in absences) {
      if (a.doctorId == doctorId) return a;
    }
    return null;
  }

  /// The days this month records the doctor as off rather than working.
  List<String> offDaysFor(String doctorId) => offDays[doctorId] ?? const [];

  /// Rule 68: the day a doctor's contract starts this month, or null when he
  /// was there from the first day.
  String? startDateFor(String doctorId) => startDates[doctorId];

  /// Rule 67: record an absence on the month, replacing any earlier one for the
  /// same doctor - a doctor is away once in a month, and two records for him
  /// would leave the engine choosing between them.
  MonthTerms withAbsence(MonthAbsence absence) => MonthTerms(
        numbers: numbers,
        baseNumbers: baseNumbers,
        settings: settings,
        settingsVersion: settingsVersion,
        takenAt: takenAt,
        absences: [
          for (final a in absences)
            if (a.doctorId != absence.doctorId) a,
          absence,
        ],
        startDates: startDates,
        joins: joins,
        offDays: offDays,
        importMapping: importMapping,
        importHospital: importHospital,
      );

  /// Rule 67: the absence record for a doctor is dropped, when the head says he
  /// is back after all.
  MonthTerms withoutAbsence(String doctorId) => MonthTerms(
        numbers: numbers,
        baseNumbers: baseNumbers,
        settings: settings,
        settingsVersion: settingsVersion,
        takenAt: takenAt,
        absences: [
          for (final a in absences)
            if (a.doctorId != doctorId) a,
        ],
        startDates: startDates,
        joins: joins,
        offDays: offDays,
        importMapping: importMapping,
        importHospital: importHospital,
      );

  Map<String, dynamic> toJson() => {
        'numbers': numbers,
        if (baseNumbers.isNotEmpty) 'baseNumbers': baseNumbers,
        'settingsVersion': settingsVersion,
        if (takenAt != null) 'takenAt': takenAt,
        if (settings != null) 'settings': settings,
        if (absences.isNotEmpty)
          'absences': absences.map((a) => a.toJson()).toList(),
        if (startDates.isNotEmpty) 'startDates': startDates,
        if (joins.isNotEmpty) 'joins': joins.map((j) => j.toJson()).toList(),
        if (offDays.isNotEmpty) 'offDays': offDays,
        if (importMapping.isNotEmpty) 'importMapping': importMapping,
        if (importHospital != null) 'importHospital': importHospital,
      };

  static MonthTerms fromJson(Map<String, dynamic>? j) {
    if (j == null) return const MonthTerms();
    return MonthTerms(
      numbers: ((j['numbers'] as Map?) ?? const {})
          .map((k, v) => MapEntry('$k', (v as num).toInt())),
      baseNumbers: ((j['baseNumbers'] as Map?) ?? const {})
          .map((k, v) => MapEntry('$k', (v as num).toInt())),
      settingsVersion: (j['settingsVersion'] as num?)?.toInt() ?? 0,
      takenAt: j['takenAt'] as String?,
      settings: (j['settings'] as Map?)?.cast<String, dynamic>(),
      absences: [
        for (final a in (j['absences'] as List?) ?? const [])
          MonthAbsence.fromJson((a as Map).cast<String, dynamic>()),
      ],
      startDates: ((j['startDates'] as Map?) ?? const {})
          .map((k, v) => MapEntry('$k', '$v')),
      joins: [
        for (final m in (j['joins'] as List?) ?? const [])
          MonthJoin.fromJson((m as Map).cast<String, dynamic>()),
      ],
      offDays: ((j['offDays'] as Map?) ?? const {}).map((k, v) => MapEntry(
          '$k', [for (final d in (v as List?) ?? const []) '$d'])),
      importMapping: ((j['importMapping'] as Map?) ?? const {})
          .map((k, v) => MapEntry('$k', '$v')),
      importHospital: j['importHospital'] as String?,
    );
  }
}

class MonthSchedule {
  final int year;
  final int month;
  final Map<String, List<Slot>> days;
  final GenerationReport report;
  final MonthState state;
  final String? approvedBy;
  final String? approvedAt;

  /// Bumped on every approval. An export taken from an earlier revision stays
  /// readable but is marked as coming from a previous version (rule 13).
  final int revision;

  /// How many export files were written from this month, and whether any of
  /// them came from a revision before the current one.
  final int exportCount;
  final bool exportSuperseded;

  /// When this month was last written, for comparing a local copy with an
  /// account copy later.
  final String? updatedAt;

  /// Every manual change made after generation, oldest first.
  final List<AuditEntry> audit;

  /// Every rule the head overrode, with his reason. A month that carries
  /// overrides is never shown as clean: the count travels with it.
  final List<OverrideRecord> overrides;

  /// What produced this month: the engine and its version. A month is data;
  /// regenerating it later on another version is a convenience, not a promise.
  final String solverVersion;

  /// Rule 54: a month read in from a workbook is marked as imported, never as
  /// one closed here. The mark is what tells the next reader that its last days,
  /// its shift types and each doctor's balance came from a sheet rather than
  /// from this app's own build.
  final bool imported;

  /// True when the month came from the offline greedy fallback rather than the
  /// real engine. A provisional month is labelled as such wherever it is shown
  /// and wherever it is stored: it is a stopgap, not the department's record.
  final bool provisional;

  /// The seed the month was generated with. The engine is deterministic: the
  /// same config and the same seed give the identical rota, so this is what
  /// makes a month reproducible rather than a table someone has to trust.
  final int seed;

  /// Doctors this month still holds who are no longer in the department, with
  /// the name they were known by. An approved month keeps their entries - it is
  /// a signed record - so the grid draws their row and marks it, rather than
  /// counting a person it cannot show.
  final Map<String, String> departedNames;

  /// The numbers, the settings snapshot and the settings version this month was
  /// built under (rules 18, 8 and 66). A month written before this record
  /// existed carries an empty one, and the reader falls back to the live
  /// settings rather than pretending it knows.
  final MonthTerms terms;

  /// The review this month was sent into, or null when it was never sent.
  /// Nullable on purpose: a default-constructed review would make every draft
  /// month look like it is in a review nobody started, and every reader of
  /// this field has to say what it does when there is none.
  final MonthReview? review;

  /// The fingerprint this month was written with, or null for a month written
  /// before the record existed. The live one is computed, never remembered.
  final String? storedRotaHash;

  /// Rule 33 stage 0: the drawing this month was built from. The month's posts
  /// are its posts - a post in the grid that the map does not carry is a post
  /// the app cannot account for. Null on a month read back from storage before
  /// the map existed, and on a month that never went through this engine.
  final Object? map;

  MonthSchedule({
    required this.year,
    required this.month,
    required this.days,
    required this.report,
    this.state = MonthState.draft,
    this.approvedBy,
    this.approvedAt,
    this.revision = 1,
    this.exportCount = 0,
    this.exportSuperseded = false,
    this.updatedAt,
    this.seed = 0,
    // Not proven unless the thing that built it says it proved it. The old
    // default was false, so every path that forgot to answer the question got
    // a month that claimed to be proven - including one built from an empty
    // assignment list. A month is now provisional until its builder proves
    // otherwise, and the builders that do prove it say so in one word.
    this.provisional = true,
    this.imported = false,
    this.solverVersion = 'local-greedy-1',
    this.audit = const [],
    this.overrides = const [],
    this.departedNames = const {},
    this.terms = const MonthTerms(),
    this.review,
    this.storedRotaHash,
    this.map,
  });

  bool get isApproved => state == MonthState.approved;

  /// The rota's fingerprint, computed from the grid and never remembered: the
  /// days in sorted key order, each day's posts in list order, each post's code
  /// and the doctor in it. Storage order is not part of the rota, so it is not
  /// part of the hash; the doctor on a post is.
  String get rotaHash {
    final buffer = StringBuffer();
    for (final key in orderedDates) {
      buffer.write(key);
      for (final slot in days[key]!) {
        buffer
          ..write('|')
          ..write(slot.code)
          ..write(':')
          ..write(slot.doctorId ?? '');
      }
      buffer.write('\n');
    }
    return sha256.convert(utf8.encode(buffer.toString())).toString();
  }

  /// A month written before the record existed carries no hash and is not
  /// called corrupt; a month whose days no longer match the hash it was written
  /// with says so instead of hiding the edit.
  bool get hashMatchesStored => storedRotaHash == null || storedRotaHash == rotaHash;

  /// Only an approved month prints and exports (rule 13).
  bool get canExport => isApproved;

  MonthSchedule copyWith({
    Map<String, List<Slot>>? days,
    GenerationReport? report,
    MonthState? state,
    String? approvedBy,
    String? approvedAt,
    int? revision,
    int? exportCount,
    bool? exportSuperseded,
    String? updatedAt,
    int? seed,
    bool? provisional,
    bool? imported,
    String? solverVersion,
    List<AuditEntry>? audit,
    List<OverrideRecord>? overrides,
    Map<String, String>? departedNames,
    MonthTerms? terms,
    MonthReview? review,
    String? storedRotaHash,
    Object? map,
  }) =>
      MonthSchedule(
        year: year,
        month: month,
        days: days ?? this.days,
        report: report ?? this.report,
        state: state ?? this.state,
        approvedBy: approvedBy ?? this.approvedBy,
        approvedAt: approvedAt ?? this.approvedAt,
        revision: revision ?? this.revision,
        exportCount: exportCount ?? this.exportCount,
        exportSuperseded: exportSuperseded ?? this.exportSuperseded,
        updatedAt: updatedAt ?? this.updatedAt,
        seed: seed ?? this.seed,
        provisional: provisional ?? this.provisional,
        imported: imported ?? this.imported,
        solverVersion: solverVersion ?? this.solverVersion,
        audit: audit ?? this.audit,
        departedNames: departedNames ?? this.departedNames,
        overrides: overrides ?? this.overrides,
        terms: terms ?? this.terms,
        review: review ?? this.review,
        storedRotaHash: storedRotaHash ?? this.storedRotaHash,
        map: map ?? this.map,
      );

  List<String> get orderedDates => days.keys.toList()..sort();

  int get filled => days.values
      .expand((slots) => slots)
      .where((s) => s.doctorId != null)
      .length;

  int get required => days.values.expand((slots) => slots).length;

  Map<String, int> countByDoctor() {
    final out = <String, int>{};
    for (final slots in days.values) {
      for (final s in slots) {
        if (s.doctorId != null) out[s.doctorId!] = (out[s.doctorId!] ?? 0) + 1;
      }
    }
    return out;
  }

  Map<String, dynamic> toJson() => {
        'rotaHash': rotaHash,
        'year': year,
        'month': month,
        'state': state.name,
        'approvedBy': approvedBy,
        'approvedAt': approvedAt,
        'revision': revision,
        'exportCount': exportCount,
        'exportSuperseded': exportSuperseded,
        'updatedAt': updatedAt,
        'seed': seed,
        if (provisional) 'provisional': true,
        if (imported) 'imported': true,
        'solverVersion': solverVersion,
        'audit': audit.map((a) => a.toJson()).toList(),
        if (overrides.isNotEmpty)
          'overrides': overrides.map((o) => o.toJson()).toList(),
        if (departedNames.isNotEmpty) 'departedNames': departedNames,
        'days': days.map((k, v) => MapEntry(
              k,
              v
                  .map((s) => {
                        'code': s.code,
                        'doctorId': s.doctorId,
                        'pinned': s.pinned,
                      })
                  .toList(),
            )),
        'report': report.toJson(),
        if (!terms.isEmpty) 'terms': terms.toJson(),
        // Written only when there is a review: a month never sent carries no
        // key at all, so an old file and a never-sent month read the same way.
        if (review != null) 'review': review!.toJson(),
      };

  static MonthSchedule fromJson(Map<String, dynamic> j) => MonthSchedule(
        storedRotaHash: j['rotaHash'] as String?,
        year: (j['year'] as num).toInt(),
        month: (j['month'] as num).toInt(),
        days: ((j['days'] as Map?) ?? const {}).map(
          (k, v) => MapEntry(
            k.toString(),
            (v as List)
                .map((e) => Slot(
                      code: (e as Map)['code'] as String,
                      doctorId: e['doctorId'] as String?,
                      pinned: (e['pinned'] as bool?) ?? false,
                    ))
                .toList(),
          ),
        ),
        report: GenerationReport.fromJson(
            ((j['report'] as Map?) ?? const {}).cast<String, dynamic>()),
        state: MonthState.values.firstWhere(
          (v) => v.name == (j['state'] as String? ?? 'draft'),
          orElse: () => MonthState.draft,
        ),
        approvedBy: j['approvedBy'] as String?,
        approvedAt: j['approvedAt'] as String?,
        revision: (j['revision'] as num?)?.toInt() ?? 1,
        exportCount: (j['exportCount'] as num?)?.toInt() ?? 0,
        exportSuperseded: (j['exportSuperseded'] as bool?) ?? false,
        updatedAt: j['updatedAt'] as String?,
        seed: (j['seed'] as num?)?.toInt() ?? 0,
        provisional: (j['provisional'] as bool?) ?? false,
        imported: (j['imported'] as bool?) ?? false,
        solverVersion: (j['solverVersion'] as String?) ?? 'local-greedy-1',
        audit: ((j['audit'] as List?) ?? const [])
            .map((e) => AuditEntry.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
        departedNames: ((j['departedNames'] as Map?) ?? const {})
            .map((k, v) => MapEntry('$k', '$v')),
        overrides: ((j['overrides'] as List?) ?? const [])
            .map((e) =>
                OverrideRecord.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
        terms: MonthTerms.fromJson((j['terms'] as Map?)?.cast<String, dynamic>()),
        review: j['review'] == null
            ? null
            : MonthReview.fromJson(
                (j['review'] as Map).cast<String, dynamic>()),
      );
}

/// A fact the engine measured, as data. The engine never builds a sentence a
/// person reads: it emits the code and the numbers, and the screen writes it in
/// the language the app is in.
class ReportNote {
  final String code;
  final Map<String, Object?> params;
  const ReportNote(this.code, [this.params = const {}]);

  Map<String, dynamic> toJson() => {'code': code, 'params': params};
  static ReportNote fromJson(Map<String, dynamic> j) => ReportNote(
        j['code'] as String,
        ((j['params'] as Map?) ?? const {}).cast<String, Object?>(),
      );
}

/// One ceiling a doctor passed: which measure, the value, the ceiling.
class CeilingHit {
  final String measure; // blocks | singleDayBlocks | familySwitches | blockLength | daysOffInRow
  final int value;
  final int cap;
  const CeilingHit(this.measure, this.value, this.cap);
  Map<String, dynamic> toJson() => {'measure': measure, 'value': value, 'cap': cap};
  static CeilingHit fromJson(Map<String, dynamic> j) => CeilingHit(
      j['measure'] as String, (j['value'] as num).toInt(), (j['cap'] as num).toInt());
}

/// Rule 37 and rule 39: the counts a month is measured against and told how
/// far it is from - reported, never enforced, and never the reason a month is
/// refused or made short.
class DoctorAnalysis {
  /// The doctor this entry is about. Written with the entry so a stored month
  /// can be keyed by id at load without the department's config to hand: the
  /// report used to be keyed by NAME, and two doctors who share a name merged
  /// into one entry. A month written before this field existed carries no id,
  /// and `GenerationReport.fromJson` keeps its name under a key that says it
  /// could not be placed rather than dropping him.
  final String? doctorId;

  final int blocks;
  final int singleDayBlocks;
  final int familySwitches;
  final int daysOffOwed;
  final int daysOffTaken;
  final int longestDaysOffRun;
  final List<CeilingHit> overCeilings;

  const DoctorAnalysis({
    this.doctorId,
    required this.blocks,
    required this.singleDayBlocks,
    required this.familySwitches,
    required this.daysOffOwed,
    required this.daysOffTaken,
    required this.longestDaysOffRun,
    this.overCeilings = const [],
  });

  int get daysOffDebt => daysOffOwed - daysOffTaken;

  String get line => '$blocks blocks, $singleDayBlocks of one day, '
      '$familySwitches family switches, days off owed $daysOffOwed taken '
      '$daysOffTaken (debt $daysOffDebt), longest run off $longestDaysOffRun';

  Map<String, dynamic> toJson() => {
        if (doctorId != null) 'doctorId': doctorId,
        'blocks': blocks,
        'singleDayBlocks': singleDayBlocks,
        'familySwitches': familySwitches,
        'daysOffOwed': daysOffOwed,
        'daysOffTaken': daysOffTaken,
        'longestDaysOffRun': longestDaysOffRun,
        'overCeilings': overCeilings.map((c) => c.toJson()).toList(),
      };

  static DoctorAnalysis fromJson(Map<String, dynamic> j) => DoctorAnalysis(
        doctorId: j['doctorId'] as String?,
        blocks: (j['blocks'] as num?)?.toInt() ?? 0,
        singleDayBlocks: (j['singleDayBlocks'] as num?)?.toInt() ?? 0,
        familySwitches: (j['familySwitches'] as num?)?.toInt() ?? 0,
        daysOffOwed: (j['daysOffOwed'] as num?)?.toInt() ?? 0,
        daysOffTaken: (j['daysOffTaken'] as num?)?.toInt() ?? 0,
        longestDaysOffRun: (j['longestDaysOffRun'] as num?)?.toInt() ?? 0,
        overCeilings: ((j['overCeilings'] as List?) ?? const [])
            .map((e) => CeilingHit.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
      );
}

/// One manual change to a finished month. Rule 57: a cell is changed by hand
/// and the check decides. The log records who, when, what, and what the check
/// said afterwards, so an edited month can always be explained.
/// A rule the head broke on purpose, and why. The head is never walled off: a
/// breach is a warning he can override, and an override is a record with a
/// reason, never a silent one. An override without a reason does not happen.
class OverrideRecord {
  final String at;
  final String by;

  /// The rule number the warning named.
  final int rule;
  final String? doctorId;
  final String? date;
  final String detail;

  /// What the head said when he decided to go ahead anyway.
  final String reason;

  /// What he was doing: approving the month, or editing a day.
  final String action;

  /// The warnings he accepted, kept as the parts rather than only as one
  /// sentence: the screen renders each one through the app's own words, so a
  /// field name never reaches a head as if it were English.
  final List<Map<String, dynamic>> lines;

  const OverrideRecord({
    required this.at,
    required this.by,
    required this.rule,
    required this.reason,
    this.doctorId,
    this.date,
    this.detail = '',
    this.action = 'approve',
    this.lines = const [],
  });

  Map<String, dynamic> toJson() => {
        'at': at,
        'by': by,
        'rule': rule,
        if (doctorId != null) 'doctorId': doctorId,
        if (date != null) 'date': date,
        if (detail.isNotEmpty) 'detail': detail,
        'reason': reason,
        'action': action,
      };

  static OverrideRecord fromJson(Map<String, dynamic> j) => OverrideRecord(
        at: j['at'] as String,
        by: j['by'] as String,
        rule: (j['rule'] as num).toInt(),
        reason: (j['reason'] as String?) ?? '',
        doctorId: j['doctorId'] as String?,
        date: j['date'] as String?,
        detail: (j['detail'] as String?) ?? '',
        action: (j['action'] as String?) ?? 'approve',
      );
}


/// What is wrong with a generated month, in the three kinds the head reads
/// differently: a post nobody fills, a doctor off his own number, and a rule the
/// arrangement breaks. The engine never stops the work for these: it produces
/// the best table it can and reports them.
class BreachReport {
  final List<UnfilledPost> unfilledPosts;

  /// A day carrying more on a code than the department's coverage rule asks
  /// for. This is a finding like an unfilled post: a month with one on it is
  /// not exactly complete, and no total may say it is.
  final List<OverCoveredPost> overCoveredPosts;

  /// A doctor off his number for a reason other than leave.
  final List<NumberGap> numberGaps;

  /// A doctor short because of leave: his number as the head set it, what the
  /// month could reach, and the leave days that explain it. Reported as leave,
  /// never as a rule breach, and the number is never rewritten.
  final List<NumberGap> leaveShortfalls;

  final List<String> ruleBreaches;

  const BreachReport({
    this.unfilledPosts = const [],
    this.overCoveredPosts = const [],
    this.numberGaps = const [],
    this.leaveShortfalls = const [],
    this.ruleBreaches = const [],
  });

  bool get clean =>
      unfilledPosts.isEmpty &&
      overCoveredPosts.isEmpty &&
      numberGaps.isEmpty &&
      leaveShortfalls.isEmpty &&
      ruleBreaches.isEmpty;

  static BreachReport of(DepartmentConfig config, MonthSchedule schedule) {
    final counts = schedule.countByDoctor();
    final unfilled = <UnfilledPost>[];
    for (final key in schedule.orderedDates) {
      final byCode = <String, int>{};
      for (final slot in schedule.days[key]!) {
        // A slot holding a doctor the department no longer has is cover: he
        // was on the shift when the month was signed, and the grid draws his
        // row. Counting him as an open post as well would count one shift in
        // two places.
        if (slot.doctorId == null) {
          byCode[slot.code] = (byCode[slot.code] ?? 0) + 1;
        }
      }
      byCode.forEach((code, n) {
        unfilled.add(UnfilledPost(
            date: key,
            code: code,
            count: n,
            reason: openPostReason(config, schedule.days, counts, key, code)));
      });
    }
    // The rule's own cover for each day, against what the roster actually
    // holds. A day with one more doctor on a code than the rule asks for is a
    // finding on the card, not something a total may absorb.
    final over = <OverCoveredPost>[];
    for (final key in schedule.orderedDates) {
      final day = parseDateKey(key);
      final rule = <String, int>{};
      for (final code in config.postsFor(day)) {
        rule[code] = (rule[code] ?? 0) + 1;
      }
      final held = <String, int>{};
      for (final slot in schedule.days[key]!) {
        held[slot.code] = (held[slot.code] ?? 0) + 1;
      }
      held.forEach((code, n) {
        final extra = n - (rule[code] ?? 0);
        if (extra > 0) {
          over.add(OverCoveredPost(date: key, code: code, extra: extra));
        }
      });
    }
    final gaps = <NumberGap>[];
    final leaveGaps = <NumberGap>[];
    final dates = schedule.orderedDates.toSet();
    for (final doctor in config.doctors) {
      final n = counts[doctor.id] ?? 0;
      final leaveDates = <String>{
        for (final range in doctor.leave) ...range.dates,
        ...doctor.unavailableDates,
      }.where(dates.contains).toList()
        ..sort();
      final reachable = doctor.targetShifts - leaveDates.length;
      if (n != doctor.targetShifts) {
        final gap = NumberGap(
          doctorId: doctor.id,
          actual: n,
          target: doctor.targetShifts,
          gap: n - doctor.targetShifts,
          leaveDays: leaveDates.length,
          reachable: reachable < 0 ? 0 : reachable,
          leaveDates: leaveDates,
        );
        if (gap.explainedByLeave) {
          leaveGaps.add(gap);
        } else {
          gaps.add(gap);
        }
      }
    }
    return BreachReport(
      unfilledPosts: unfilled,
      overCoveredPosts: over,
      numberGaps: gaps,
      leaveShortfalls: leaveGaps,
      ruleBreaches: schedule.report.breaches,
    );
  }
}

/// Rule 51: why a post is still open, in the reasons the rule names - the rest
/// a doctor would lose, the block limits, or no doctor the day could take - and
/// one more for the case the rule forbids: an eligible doctor was free and the
/// post was left open anyway.
///
/// The reason is worked out from the finished month and the department's
/// settings, never stored, so a month read back from a file answers the same
/// way a month just built does.
const String openForRest = 'rest';
const String openForBlocks = 'blocks';
const String openForNoDay = 'noEligibleDay';
const String openForFree = 'free';

String openPostReason(DepartmentConfig config, Map<String, List<Slot>> days,
    Map<String, int> counts, String key, String code) {
  final date = parseDateKey(key);
  final shift = config.shiftByCode(code);
  var restBlocks = false;
  var blockLimits = false;
  for (final doctor in config.doctors) {
    if (!doctor.allows(code)) continue;
    if (doctor.unavailableDates.contains(key)) continue;
    if (!doctor.worksOn(date.weekday, config.weekendDays)) continue;
    if ((days[key] ?? const <Slot>[]).any((s) => s.doctorId == doctor.id)) {
      continue; // he already holds a post that day
    }
    if ((counts[doctor.id] ?? 0) >= doctor.targetShifts) continue;
    final verdict = _restVerdict(config, days, doctor, date, shift);
    if (verdict == openForRest) {
      restBlocks = true;
      continue;
    }
    if (verdict == openForBlocks) {
      blockLimits = true;
      continue;
    }
    return openForFree;
  }
  if (restBlocks) return openForRest;
  if (blockLimits) return openForBlocks;
  return openForNoDay;
}

/// The run and rest arithmetic of rules 38 and 41, walked backwards from the
/// day before: the run of days worked, the run of nights, and the gap after the
/// shift he worked yesterday. Empty when nothing stops him.
String _restVerdict(DepartmentConfig config, Map<String, List<Slot>> days,
    Doctor doctor, DateTime date, ShiftCode? shift) {
  if (shift == null) return '';
  String? prevCode;
  var run = 0;
  var cursor = date.subtract(const Duration(days: 1));
  while (true) {
    final slots = days[dateKey(cursor)];
    if (slots == null) break;
    final mine = slots.where((s) => s.doctorId == doctor.id).toList();
    if (mine.isEmpty) break;
    prevCode ??= mine.first.code;
    run++;
    cursor = cursor.subtract(const Duration(days: 1));
  }
  if (run + 1 > config.rules.maxConsecutiveShifts) return openForBlocks;
  if (config.isNightShift(shift.code)) {
    var nights = 0;
    var c = date.subtract(const Duration(days: 1));
    while (true) {
      final slots = days[dateKey(c)];
      if (slots == null) break;
      final mine = slots.where((s) => s.doctorId == doctor.id).toList();
      if (mine.isEmpty) break;
      if (!config.isNightShift(mine.first.code)) break;
      nights++;
      c = c.subtract(const Duration(days: 1));
    }
    if (nights + 1 > config.rules.maxConsecutiveNights) return openForBlocks;
  }
  if (prevCode != null) {
    final prev = config.shiftByCode(prevCode);
    if (prev != null) {
      final rest =
          1440 + shift.startMin - (prev.startMin + prev.durationMinutes);
      if (rest < config.rules.minRestHours * 60) return openForRest;
      if (config.rules.noBackwardShiftWithoutDayOff &&
          shift.startMin < prev.startMin) {
        return openForRest;
      }
    }
  }
  return '';
}

/// A post on a day that nobody holds.
class UnfilledPost {
  final String date;
  final String code;
  final int count;

  /// Rule 51: why the post is open - [openForRest], [openForBlocks],
  /// [openForNoDay], or [openForFree] when an eligible doctor was free and the
  /// post was left open anyway. Worked out from the month, never stored.
  final String reason;

  /// The doctor the month still holds on this post although the department no
  /// longer has him. Named, because an open post nobody can find on the grid is
  /// a dead end rather than a warning.
  final String ghost;

  const UnfilledPost(
      {required this.date,
      required this.code,
      this.count = 1,
      this.reason = '',
      this.ghost = ''});

  Map<String, dynamic> toJson() => {
        'date': date,
        'code': code,
        'count': count,
        if (reason.isNotEmpty) 'reason': reason,
        if (ghost.isNotEmpty) 'ghost': ghost,
      };

  static UnfilledPost fromJson(Map<String, dynamic> j) => UnfilledPost(
        date: j['date'] as String? ?? '',
        code: j['code'] as String? ?? '',
        count: (j['count'] as num?)?.toInt() ?? 1,
        reason: j['reason'] as String? ?? '',
        ghost: j['ghost'] as String? ?? '',
      );
}

/// A day holding more on a code than the coverage rule asks for: the roster is
/// over the rule there, and the month is not exactly complete because of it.
class OverCoveredPost {
  final String date;
  final String code;

  /// How many over the rule this day carries on this code.
  final int extra;

  const OverCoveredPost(
      {required this.date, required this.code, this.extra = 1});

  Map<String, dynamic> toJson() =>
      {'date': date, 'code': code, 'extra': extra};
}

/// A doctor's count against the number he was given. Negative is short.
class NumberGap {
  final String doctorId;
  final int actual;
  final int target;
  final int gap;

  /// Leave days inside the month, and the number the month can actually reach
  /// once they are out. The head's number is never rewritten: both figures are
  /// shown and the difference is explained.
  final int leaveDays;
  final int reachable;
  final List<String> leaveDates;

  const NumberGap({
    required this.doctorId,
    required this.actual,
    required this.target,
    required this.gap,
    this.leaveDays = 0,
    this.reachable = 0,
    this.leaveDates = const [],
  });

  /// True when the shortfall is explained by leave: he worked everything the
  /// month allowed him.
  bool get explainedByLeave => gap < 0 && leaveDays > 0 && actual >= reachable;

  Map<String, dynamic> toJson() => {
        'doctorId': doctorId,
        'actual': actual,
        'target': target,
        'gap': gap,
        if (leaveDays > 0) 'leaveDays': leaveDays,
        if (leaveDays > 0) 'reachable': reachable,
      };
}

class AuditEntry {
  final String at;
  final String by;
  final String date;
  final String code;

  /// The code the cell carried before the edit, when the edit changed it. A
  /// record that keeps only the new code cannot say what the sheet used to
  /// read.
  final String? fromCode;
  final String? fromDoctorId;
  final String? toDoctorId;
  final String? breach;

  const AuditEntry({
    required this.at,
    required this.by,
    required this.date,
    required this.code,
    this.fromCode,
    this.fromDoctorId,
    this.toDoctorId,
    this.breach,
  });

  bool get accepted => breach == null;

  Map<String, dynamic> toJson() => {
        'at': at,
        'by': by,
        'date': date,
        'code': code,
        'fromCode': fromCode,
        'fromDoctorId': fromDoctorId,
        'toDoctorId': toDoctorId,
        'breach': breach,
      };

  static AuditEntry fromJson(Map<String, dynamic> j) => AuditEntry(
        at: j['at'] as String,
        by: j['by'] as String,
        date: j['date'] as String,
        code: j['code'] as String,
        fromCode: j['fromCode'] as String?,
        fromDoctorId: j['fromDoctorId'] as String?,
        toDoctorId: j['toDoctorId'] as String?,
        breach: j['breach'] as String?,
      );
}

/// The one change that would let a post that could not be filled be filled.
///
/// Item 7 of the plan: a short month names the post and the smallest change,
/// instead of absorbing the over-demand by putting a doctor above his number and
/// reporting ok. This is that change as data - the engine never writes the
/// sentence, the screen does - and it is offered, never applied: no number is
/// rewritten by the engine (decision 13, rule 11).
///
/// One step, not a search over steps: the change is the smallest single thing
/// that lets this one post be filled, and it is chosen in the order the rules
/// rank them.
class SmallestChange {
  /// A doctor is free that day and may take the code, but his number for the
  /// month is used up: give him one more shift. First, because it leaves the
  /// cover alone (rule 32: the requirement is never lowered to meet the
  /// numbers).
  static const String addShift = 'addShift';

  /// A doctor is free that day but is not allowed this code: allow it to him.
  /// Second, because it costs no post either.
  static const String allowCode = 'allowCode';

  /// Nobody at all can take the post: lower that day's cover by one. Last,
  /// because it is the only one that takes a post out of the month.
  static const String lowerCover = 'lowerCover';

  final String kind;

  /// The post: the day and the code.
  final String date;
  final String code;

  /// The doctor, for [addShift] and [allowCode].
  final String? doctorId;

  /// Posts lowered or shifts added. Always 1 today: a smallest change is one
  /// unit, and a month short by three posts reports three of them.
  final int by;

  const SmallestChange(
    this.kind,
    this.date,
    this.code, {
    this.doctorId,
    this.by = 1,
  });

  Map<String, dynamic> toJson() => {
        'kind': kind,
        'date': date,
        'code': code,
        if (doctorId != null) 'doctorId': doctorId,
        'by': by,
      };

  static SmallestChange fromJson(Map<String, dynamic> j) => SmallestChange(
        j['kind'] as String,
        j['date'] as String,
        j['code'] as String,
        doctorId: j['doctorId'] as String?,
        by: (j['by'] as num?)?.toInt() ?? 1,
      );
}

/// One stage as it was applied: its name, the best value it reached and how
/// many months were still standing after it.
class FairnessStageStep {
  final String stage;
  final int best;
  final int kept;

  const FairnessStageStep(this.stage, this.best, this.kept);

  Map<String, dynamic> toJson() =>
      {'stage': stage, 'best': best, 'kept': kept};

  static FairnessStageStep fromJson(Map<String, dynamic> j) => FairnessStageStep(
        j['stage'] as String? ?? '',
        (j['best'] as num?)?.toInt() ?? 0,
        (j['kept'] as num?)?.toInt() ?? 0,
      );
}

/// Plan item 4: the four ordered stages, as they were applied to the month that
/// was kept.
///
/// It is recorded with the month so a month can say which stage decided it and
/// what its largest fairness gap is, instead of leaving the choice inside a
/// score nobody can read back. [ledgered] says whether stage 1 was measured on
/// the year's ledger plus this month or on this month alone, so a month built
/// without a ledger is never compared with one built with it and read as a
/// regression.
class FairnessStageReport {
  /// The last stage that removed a candidate: hardSet, numbers,
  /// otherHardRules, largestDeviation, totalDeviation, gathering or
  /// preferences.
  final String decidedBy;

  /// True when nothing separated the candidates and the first was kept.
  final bool undecided;

  /// True when the ledger was part of the fairness measurement, in either of
  /// its two forms.
  final bool ledgered;

  /// What stage 1 was measured against, and it has three values, not two:
  /// `monthOnly` (no history yet: the ledger is absent or empty),
  /// `ledgerCountsOnly` (a ledger with worked counts and no availability
  /// denominators) and `ledger` (shares, once the denominators exist). Written
  /// on every record, so a month measured without a ledger can never be read as
  /// one measured with it.
  final String basis;

  /// How many candidate months the stages chose between.
  final int candidates;

  /// Stage 0: cover posts nobody holds.
  final int coverUnfilled;

  /// Stage 0: the doctors' numbers, summed.
  final int numberGap;

  /// Stage 0: hard rules other than the numbers.
  final int otherBreaches;

  /// Stage 1: the largest deviation, scaled by [scale].
  final int largestDeviationScaled;

  /// Stage 2: every deviation added up, scaled by [scale].
  final int totalDeviationScaled;

  /// What the scaled deviations are multiplied by: the doctors the mean is over.
  final int scale;

  /// Stage 3: family switches.
  final int familySwitches;

  /// Stage 4: shifts worked against a doctor's preference.
  final int preferenceMisses;

  /// Each doctor's deviation summed over the measures, scaled by [scale].
  final Map<String, int> deviationByDoctorScaled;

  final List<FairnessStageStep> steps;

  const FairnessStageReport({
    this.decidedBy = 'hardSet',
    this.undecided = false,
    this.ledgered = false,
    this.basis = 'monthOnly',
    this.candidates = 0,
    this.coverUnfilled = 0,
    this.numberGap = 0,
    this.otherBreaches = 0,
    this.largestDeviationScaled = 0,
    this.totalDeviationScaled = 0,
    this.scale = 0,
    this.familySwitches = 0,
    this.preferenceMisses = 0,
    this.deviationByDoctorScaled = const {},
    this.steps = const [],
  });

  /// The largest fairness gap in the month, in shifts.
  double get largestDeviation =>
      scale == 0 ? 0 : largestDeviationScaled / scale;

  /// One doctor's gap, in shifts.
  double deviationOf(String doctorId) =>
      scale == 0 ? 0 : (deviationByDoctorScaled[doctorId] ?? 0) / scale;

  Map<String, dynamic> toJson() => {
        'decidedBy': decidedBy,
        'undecided': undecided,
        'ledgered': ledgered,
        'basis': basis,
        'candidates': candidates,
        'coverUnfilled': coverUnfilled,
        'numberGap': numberGap,
        'otherBreaches': otherBreaches,
        'largestDeviationScaled': largestDeviationScaled,
        'totalDeviationScaled': totalDeviationScaled,
        'scale': scale,
        'familySwitches': familySwitches,
        'preferenceMisses': preferenceMisses,
        'deviationByDoctorScaled': deviationByDoctorScaled,
        'steps': steps.map((s) => s.toJson()).toList(),
      };

  static FairnessStageReport fromJson(Map<String, dynamic> j) =>
      FairnessStageReport(
        decidedBy: j['decidedBy'] as String? ?? 'hardSet',
        undecided: (j['undecided'] as bool?) ?? false,
        ledgered: (j['ledgered'] as bool?) ?? false,
        // A record written before this field existed reads as monthOnly: the
        // safer of the two wrong readings, because it cannot be mistaken for a
        // month that had a ledger.
        basis: (j['basis'] as String?) ??
            (((j['ledgered'] as bool?) ?? false) ? 'ledgerCountsOnly' : 'monthOnly'),
        candidates: (j['candidates'] as num?)?.toInt() ?? 0,
        coverUnfilled: (j['coverUnfilled'] as num?)?.toInt() ?? 0,
        numberGap: (j['numberGap'] as num?)?.toInt() ?? 0,
        otherBreaches: (j['otherBreaches'] as num?)?.toInt() ?? 0,
        largestDeviationScaled:
            (j['largestDeviationScaled'] as num?)?.toInt() ?? 0,
        totalDeviationScaled:
            (j['totalDeviationScaled'] as num?)?.toInt() ?? 0,
        scale: (j['scale'] as num?)?.toInt() ?? 0,
        familySwitches: (j['familySwitches'] as num?)?.toInt() ?? 0,
        preferenceMisses: (j['preferenceMisses'] as num?)?.toInt() ?? 0,
        deviationByDoctorScaled:
            ((j['deviationByDoctorScaled'] as Map?) ?? const {}).map(
                (k, v) => MapEntry(k.toString(), (v as num).toInt())),
        steps: [
          for (final s in (j['steps'] as List?) ?? const [])
            FairnessStageStep.fromJson((s as Map).cast<String, dynamic>()),
        ],
      );
}

/// What the generator did, in the form the head of department reads first.
class GenerationReport {
  /// Rule 44 diagnosis: the components of every candidate score on the opening
  /// days and wherever a family switch is being decided, plus the pool each post
  /// was offered from. Empty unless `RosterEngine.traceScores` is on, and read
  /// by nothing but the probe - a diagnostic, not a number for the screen.
  final List<String> scoreTrace;

  /// Rule 44: the family switches in the month after each pass that can change
  /// a doctor's code, in the order the passes run (`afterFill`, `afterRepair`,
  /// `afterChain`, `afterBalance`, `afterGather`). A switch count without a
  /// source is a number nobody can act on; this is what says which pass made
  /// the switch - and `afterGather` against `afterBalance` is what says whether
  /// the gathering pass did anything at all.
  final Map<String, int> familySwitchTrace;

  /// Rule 44 diagnosis: why the gathering pass refused the swaps it looked at,
  /// one count per clause, plus how many it considered and how many it took.
  ///
  /// It carries ONLY the entries that happened, so a month whose pass refused
  /// nothing serialises without a tally and `if (gatherTrace.isNotEmpty)` is a
  /// guard that can fail. The live buffer on the attempt is seeded with all
  /// twelve keys instead, because a reader of that buffer should never have to
  /// ask whether a zero means "not counted" or "counted, and none" - the two
  /// maps are seeded differently on purpose. A printer that wants the full line
  /// reads [gatherTraceKeys] and fills the gaps with zero, which is the
  /// difference between "refused nothing" and "did not run": twelve zeros
  /// against nothing at all. A diagnostic, not a number for the screen.
  final Map<String, int> gatherTrace;

  /// Rule 44 diagnosis, per candidate rather than per clause: one line for
  /// every block-exchange candidate the gathering pass looked at, naming the
  /// doctor, his island, the partner's stretch and the clause that refused the
  /// move or the word accepted. Empty unless `RosterEngine.traceGather` is on.
  ///
  /// [gatherTrace] answers "how many were refused for rest" across the whole
  /// search; this answers "why was this doctor never touched", which is a
  /// different question and the one a doctor left at two switches asks.
  final List<String> gatherBlockTrace;

  /// Every key [gatherTrace] can carry, in the order a reader should see them.
  /// The map holds only what happened; this list is what makes the full line
  /// printable without the map being seeded.
  static const List<String> gatherTraceKeys = [
    'considered',
    'accepted',
    'sameCode',
    'partnerBusy',
    'notAllowed',
    'preference',
    'dayNotHis',
    'rest',
    'rises',
    'opening',
    'vector',
    'nights',
    'breach',
    'blockUnpaired',
    'blockAccepted',
  ];

  final int required;
  final int filled;
  final List<ReportNote> notes;
  final Map<String, int> perDoctor;
  final Map<String, int> targets;
  final List<String> breaches;
  final Map<String, DoctorAnalysis> analysis;

  /// The independent validator's row for every rule it reports, as the month
  /// was last saved: `rule`, `title`, `kind`, `evaluated`, `breaches`.
  ///
  /// Main, 1 January 2027: the validator ran on every save and its result was
  /// thrown away, so no month carried the check that produced it - the stored
  /// report said what the generator believed and never what the validator
  /// measured. The store writes it on every save, the export carries it, and it
  /// reads back untouched. Empty only on a month written before the field
  /// existed. A row that says `notImplemented` stays in the record: a rule that
  /// was not checked is a fact about the product, and dropping the row is how a
  /// report comes to look covered when it is not.
  final List<Map<String, dynamic>> rules;

  /// Rules 30-32: capacity (the numbers the doctors must achieve), requirement
  /// (the cover summed over the month), the month's size and the surplus or
  /// shortfall between them.
  final int capacity;

  /// The cover the department's rule asks for in this month, and nothing else.
  /// The slots the roster actually holds is a different number (`required`),
  /// and only this one may be labelled Requirement.
  final int baseRequirement;
  final int requirement;

  /// Shifts the placer put on the month beyond the rule's cover. Stored and
  /// printed as its own number: it is never folded into the requirement.
  final int surplusPlaced;

  /// Where the surplus posts came from: the department's ranked list (rule 33
  /// item 2) and the least-covered fallback (item 3). Without these two numbers
  /// a report cannot say whether a listed day was skipped because no doctor
  /// could work it, or whether the list was never read at all - the question
  /// that decided the shape of this pass on 28 December 2026.
  final int surplus;

  /// The part of the surplus the month had nowhere to put: the doctors' numbers
  /// paid for these posts and no day could take them, so this many shifts of
  /// the numbers go unmet. It is a shortfall against the numbers, reported as
  /// one, not a note about arithmetic.
  final int surplusUnplaced;

  /// How many surplus posts each row of the department's order placed, in the
  /// order the department set them. A row the surplus never reached reads 0,
  /// and the screen says which row it stopped at - a month that quietly drops
  /// surplus is the failure rule 33 exists to prevent.
  final List<int> surplusRowPlaced;

  /// Posts the second pass placed after the listed rows ran out.
  final int surplusFallback;
  final int shortfall;

  /// How many attempts the search ran, and how long it took in milliseconds.
  ///
  /// A difficult month is only explainable with these two: "the cover is short
  /// by three" invites "then try harder", and "after 200 attempts in 118 s" is
  /// the answer to that. Zero on a report written before they were recorded -
  /// a month built by an older build keeps its own numbers, and a zero is read
  /// as "not recorded", never as "no attempts".
  final int searchAttempts;
  final int searchMs;

  /// Plan item 7: one entry per post nobody holds, each naming the smallest
  /// single change that would have let it be filled. Offered, never applied:
  /// no number is rewritten by the engine (decision 13).
  final List<SmallestChange> smallestChanges;

  /// Plan item 4: the four ordered stages, as they were applied.
  ///
  /// Null means the month was not built by the stage engine - the server or the
  /// device solver made it - and it is written to the record as such
  /// (`fairnessRecorded: false`), never left out: a reader who finds no fairness
  /// block must not be able to read that silence as "a ledger was used".
  final FairnessStageReport? fairness;

  const GenerationReport({
    this.scoreTrace = const [],
    this.familySwitchTrace = const {},
    this.gatherTrace = const {},
    this.gatherBlockTrace = const [],
    required this.required,
    required this.filled,
    this.notes = const [],
    this.perDoctor = const {},
    this.targets = const {},
    this.breaches = const [],
    this.analysis = const {},
    this.rules = const [],
    this.capacity = 0,
    this.baseRequirement = 0,
    this.requirement = 0,
    this.surplusPlaced = 0,
    this.surplus = 0,
    this.surplusUnplaced = 0,
    this.surplusRowPlaced = const [],
    this.surplusFallback = 0,
    this.shortfall = 0,
    this.searchAttempts = 0,
    this.searchMs = 0,
    this.fairness,
    this.smallestChanges = const [],
  });

  /// The same report with the validator's rows replaced, every other field
  /// carried over untouched. The store calls this on every save.
  GenerationReport withRuleRows(List<Map<String, dynamic>> rows) =>
      GenerationReport(
        scoreTrace: scoreTrace,
        familySwitchTrace: familySwitchTrace,
        gatherTrace: gatherTrace,
        gatherBlockTrace: gatherBlockTrace,
        required: required,
        filled: filled,
        notes: notes,
        perDoctor: perDoctor,
        targets: targets,
        breaches: breaches,
        analysis: analysis,
        rules: rows,
        capacity: capacity,
        baseRequirement: baseRequirement,
        requirement: requirement,
        surplusPlaced: surplusPlaced,
        surplus: surplus,
        surplusUnplaced: surplusUnplaced,
        surplusRowPlaced: surplusRowPlaced,
        surplusFallback: surplusFallback,
        shortfall: shortfall,
        searchAttempts: searchAttempts,
        searchMs: searchMs,
        fairness: fairness,
        smallestChanges: smallestChanges,
      );

  bool get complete => filled == required;

  /// True when the doctors' numbers are bigger than the month has posts. The
  /// month cannot then put every doctor on his number, whatever it does, and no
  /// line may say it did.
  bool get numbersAbovePosts => capacity > required;

  /// How many doctors the month leaves short of the number the head set. A
  /// doctor with no entry at all counts: nothing is not his number.
  int get shortOfNumber {
    var n = 0;
    for (final entry in targets.entries) {
      if ((perDoctor[entry.key] ?? 0) < entry.value) n++;
    }
    return n;
  }

  /// The single line the app shows above the month. It states what the month
  /// reached and, when the numbers are bigger than the posts, that the numbers
  /// cannot all be met - it never claims a doctor is on his number while the
  /// list under it shows otherwise.
  String oneLine(String monthLabel) {
    final b = StringBuffer()
      ..write('$monthLabel · $filled of $required shifts filled');
    if (numbersAbovePosts) {
      b.write(' · numbers total $capacity against $required posts'
          ' · $shortOfNumber doctors cannot reach their number');
    } else if (perDoctor.isNotEmpty) {
      final off = <String>[];
      for (final entry in targets.entries) {
        final n = perDoctor[entry.key] ?? 0;
        if (n != entry.value) off.add('${entry.key} $n/${entry.value}');
      }
      b.write(off.isEmpty
          ? ' · every doctor on their number'
          : ' · off number: ${off.join(', ')}');
    }
    if (breaches.isNotEmpty) {
      b.write(' · ${breaches.length} rule breach${breaches.length == 1 ? '' : 'es'}');
    }
    return b.toString();
  }

  Map<String, dynamic> toJson() => {
        'required': required,
        'filled': filled,
        'notes': notes.map((n) => n.toJson()).toList(),
        'perDoctor': perDoctor,
        'targets': targets,
        'breaches': breaches,
        'analysis': analysis.map((k, v) => MapEntry(k, v.toJson())),
        'rules': rules,
        'capacity': capacity,
        'baseRequirement': baseRequirement,
        'requirement': requirement,
        'surplusPlaced': surplusPlaced,
        'surplus': surplus,
        'surplusUnplaced': surplusUnplaced,
        'surplusRowPlaced': surplusRowPlaced,
        'surplusFallback': surplusFallback,
        'shortfall': shortfall,
        if (searchAttempts > 0) 'searchAttempts': searchAttempts,
        if (searchMs > 0) 'searchMs': searchMs,
        'smallestChanges': smallestChanges.map((c) => c.toJson()).toList(),
        // Written on every report, true or false. A missing fairness block is
        // the one thing that would let a ledgerless month be read as ledgered.
        'fairnessRecorded': fairness != null,
        if (fairness != null) 'fairness': fairness!.toJson(),
        if (familySwitchTrace.isNotEmpty) 'familySwitchTrace': familySwitchTrace,
        if (gatherTrace.isNotEmpty) 'gatherTrace': gatherTrace,
        if (scoreTrace.isNotEmpty) 'scoreTrace': scoreTrace,
      };

  /// The analysis keyed by doctor id, whoever wrote the month.
  ///
  /// A month written before the key changed carries doctor NAMES as keys, and a
  /// month written after carries ids. Both must read back the same, because a
  /// month approved on 20 December must not read differently on 24 December:
  /// nothing crashes if it does, and a reader that looks up by id on an old
  /// month gets null and prints a report with a doctor missing from it - which
  /// is the defect this key change exists to fix, moved into the stored record.
  ///
  /// Where an entry carries its own id, that id is the key. Where it does not,
  /// the old name is kept and marked `unresolved:`, so a report over an old month
  /// can name the doctor it could not place instead of omitting him. The live
  /// config is deliberately not consulted here: it is not in scope at load, and a
  /// doctor who has left is exactly the case that would not resolve against it.
  static Map<String, DoctorAnalysis> _analysisByDoctorId(Map raw) {
    final out = <String, DoctorAnalysis>{};
    raw.forEach((key, value) {
      final name = key.toString();
      final analysis =
          DoctorAnalysis.fromJson((value as Map).cast<String, dynamic>());
      final id = analysis.doctorId;
      out[id ?? 'unresolved:$name'] = analysis;
    });
    return out;
  }

  static GenerationReport fromJson(Map<String, dynamic> j) => GenerationReport(
        familySwitchTrace: ((j['familySwitchTrace'] as Map?) ?? const {})
            .map((k, v) => MapEntry(k.toString(), (v as num).toInt())),
        gatherTrace: ((j['gatherTrace'] as Map?) ?? const {})
            .map((k, v) => MapEntry(k.toString(), (v as num).toInt())),
        scoreTrace: ((j['scoreTrace'] as List?) ?? const []).cast<String>().toList(),
        required: (j['required'] as num?)?.toInt() ?? 0,
        filled: (j['filled'] as num?)?.toInt() ?? 0,
        notes: ((j['notes'] as List?) ?? const [])
            .map((e) => ReportNote.fromJson((e as Map).cast<String, dynamic>()))
            .toList(),
        perDoctor: ((j['perDoctor'] as Map?) ?? const {})
            .map((k, v) => MapEntry(k.toString(), (v as num).toInt())),
        targets: ((j['targets'] as Map?) ?? const {})
            .map((k, v) => MapEntry(k.toString(), (v as num).toInt())),
        breaches: ((j['breaches'] as List?) ?? const []).cast<String>().toList(),
        analysis: _analysisByDoctorId((j['analysis'] as Map?) ?? const {}),
        rules: [
          for (final r in (j['rules'] as List?) ?? const [])
            (r as Map).cast<String, dynamic>(),
        ],
        capacity: (j['capacity'] as num?)?.toInt() ?? 0,
        baseRequirement: (j['baseRequirement'] as num?)?.toInt() ??
            (j['requirement'] as num?)?.toInt() ??
            0,
        requirement: (j['requirement'] as num?)?.toInt() ?? 0,
        surplusPlaced: (j['surplusPlaced'] as num?)?.toInt() ?? 0,
        surplus: (j['surplus'] as num?)?.toInt() ?? 0,
        surplusUnplaced: (j['surplusUnplaced'] as num?)?.toInt() ?? 0,
        surplusRowPlaced: [
          for (final v in (j['surplusRowPlaced'] as List?) ?? const [])
            if (v is num) v.toInt(),
        ],
        surplusFallback: (j['surplusFallback'] as num?)?.toInt() ?? 0,
        shortfall: (j['shortfall'] as num?)?.toInt() ?? 0,
        searchAttempts: (j['searchAttempts'] as num?)?.toInt() ?? 0,
        searchMs: (j['searchMs'] as num?)?.toInt() ?? 0,
        smallestChanges: [
          for (final c in (j['smallestChanges'] as List?) ?? const [])
            SmallestChange.fromJson((c as Map).cast<String, dynamic>()),
        ],
        fairness: j['fairness'] == null
            ? null
            : FairnessStageReport.fromJson(
                (j['fairness'] as Map).cast<String, dynamic>()),
      );
}

/// The shape of a month's key: one department's one month, in the store and in
/// every tool that writes a seed. It lives here, in pure Dart, because a tool
/// that cannot import the Flutter store still has to write the key the store
/// reads: on 26 December 2026 tool/seed.dart wrote 'id:2027-1' by hand while the
/// store read 'id|2027-01', and every seed looked like an empty department.
String rotaMonthKey(String departmentId, int year, int month) =>
    '$departmentId|$year-${month.toString().padLeft(2, '0')}';

/// The number a doctor is asked for in one month.
///
/// His decision of 28 December 2026: a number written on the month is a hard
/// number - «لو اتعدل ف هو بيضغط ويكون هو الرقم القابل للتنفيذ بدون تقريب او
/// تصغير». It is taken literally: not prorated, not rounded, not capped, and it
/// beats [targetShifts]. The settings' own number keeps rule 31's reading, and
/// [prorate] governs that default alone.
///
/// Measured on the backup of 28 December 2026: a written 8 came out as 4 and a
/// written 8 as 2, because the written number was written onto targetShifts and
/// then prorated a second time by the build.
/// One leave range per exact range.
///
/// His instruction of 28 December 2026: a leave is replaced, never added, and
/// two identical entries are not allowed. The backup he sent carried the same
/// range twice on the department and three times in the settings history,
/// because the editor appended on every save.
List<LeaveRange> withLeaveRange(List<LeaveRange> existing, LeaveRange range) => [
      for (final r in existing)
        if (!(r.from == range.from && r.to == range.to)) r,
      range,
    ];

/// The same rule for a month's own absences: one record per doctor and range.
List<MonthAbsence> withoutDuplicateAbsences(List<MonthAbsence> absences) {
  final seen = <String>{};
  final out = <MonthAbsence>[];
  for (final a in absences) {
    final key = '${a.doctorId}|${a.from}|${a.to ?? a.from}';
    if (seen.add(key)) out.add(a);
  }
  return out;
}

int numberForMonth(
  Doctor doctor,
  MonthTerms? terms,
  int year,
  int month, {
  required bool prorate,
}) {
  final written = terms?.numberFor(doctor.id);
  if (written != null) return written;
  return doctor.targetFor(year, month, prorate: prorate);
}

/// Rule 73 item 4, read against rule 67: "the doctor's number of shifts is
/// prorated over the days he is available". [numberForMonth] answers "what
/// number does this month carry", and a month that already carries one returns
/// it untouched - which is right for reading a month and wrong for a leave
/// landing on it. This answers the other question: what the month's number
/// becomes once the doctor is away for [days].
///
/// The base is the number the month was given - the head's own number when he
/// set one ([MonthTerms.baseNumbers]), the number the month already carries on
/// a month written before that field existed, or the department's target. A
/// month with no [MonthTerms.baseNumbers] is therefore read exactly as it was
/// before this existed, and nothing moves until a leave is approved on it.
int proratedNumberForMonth(
  Doctor doctor,
  MonthTerms terms,
  int year,
  int month, {
  required bool prorate,
}) {
  final base = terms.baseNumbers[doctor.id] ??
      terms.numberFor(doctor.id) ??
      doctor.targetShifts;
  return doctor.targetFor(year, month, prorate: prorate, base: base);
}
