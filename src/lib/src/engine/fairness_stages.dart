/// Plan item 4: fairness as ordered stages, not a weighted sum.
///
/// A weighted sum lets one term pay for another: a month that fills one more
/// post wins even when the price is a doctor carrying far more nights than his
/// colleagues. These stages cannot do that, because each one is applied to the
/// months that survived the one before it, and the best value a stage reaches
/// becomes a constraint on everything after it.
///
/// The order is rule 45's own: the hard set first (the cover, then the doctors'
/// numbers, then leave, allowed codes, rest, the run and night limits), then
/// fairness, then - where a choice still remains - gathering, then preferences.
/// Rule 12 is why gathering sits below fairness and not beside it: where a month
/// cannot both gather a family and share the load, the load is shared.
///
/// The stages, in the order they are applied:
///
///   0  the hard set: posts of the department's cover nobody holds, then the
///      gap between each doctor and his number, then every other hard rule.
///      A month that leaves a cover post open loses to one that fills it, and
///      nothing below can buy it back - but a month that fills an EXTRA post
///      (rule 33's surplus, above the cover) gets no credit here, because the
///      surplus is not cover. That single distinction is the defect this file
///      exists to fix.
///   1  the largest deviation: the biggest gap between one doctor's share of a
///      measure (nights, weekends, holidays, each code, his total) and the
///      department's mean for it, minimised. Min-max, not an average: a month
///      with one doctor far out of line loses to one where nobody is.
///   2  the sum of those deviations, inside stage 1's optimum.
///   3  gathering: family switches, rule 43 and rule 44.
///   4  preferences: the codes a doctor asked for.
///
/// Fairness is measured on the year's ledger plus the month when the ledger is
/// there (M3: each shift type, weekends, holidays, nights, and the gap to the
/// department's mean), and on the month alone when it is not - a new department
/// has no history, and rule 36 still applies to the month it is building. The
/// branch is named in the month's own record so a ledgerless month is never
/// compared with a ledgered one and read as a regression.
library;

import '../model/model.dart';
import 'ledger.dart';

/// The measures fairness is counted on. Rule 17 counts the kinds of shift, not
/// the count of shifts; M3 names each shift type, weekends, holidays and nights.
class FairnessMeasure {
  static const String total = 'total';
  static const String nights = 'nights';
  static const String weekends = 'weekends';
  static const String holidays = 'holidays';

  /// One measure per shift code, so a doctor's share of each kind of shift is
  /// compared as its own thing.
  static String code(String code) => 'code:$code';
}

/// Rule 43: the family a code gathers into, derived from the code's own times -
/// morning for a shift that starts before noon, night for one the department
/// calls night, evening for the rest. A code with no hours falls into no family
/// and takes no part in gathering, so it is not counted in the switches.
///
/// The no-hours case is checked before the times: a supervision code with no
/// hours starts at 0 in the model, and reading its times alone would call it a
/// night and count a switch rule 43 says it does not have.
String? familyOf(DepartmentConfig config, String code) {
  final shift = config.shiftByCode(code);
  if (shift == null) return null;
  if (shift.noHours) return null;
  if (config.isNightShift(code)) return 'night';
  return shift.startMin < 12 * 60 ? 'morning' : 'evening';
}

/// What one doctor worked this month, counted the ways fairness counts it:
/// [FairnessMeasure.total], nights, weekends, holidays, and one entry per code.
Map<String, Map<String, int>> monthCounts(DepartmentConfig config,
    List<DateTime> dates, Map<String, Map<String, String>> worked) {
  final out = <String, Map<String, int>>{
    for (final doctor in config.doctors) doctor.id: <String, int>{},
  };
  void bump(String doctorId, String measure) {
    final per = out[doctorId]!;
    per[measure] = (per[measure] ?? 0) + 1;
  }

  for (final date in dates) {
    final key = dateKey(date);
    final weekend = config.weekendDays.contains(date.weekday);
    final holiday = config.holidays.contains(key);
    final onDay = worked[key];
    if (onDay == null) continue;
    for (final entry in onDay.entries) {
      final doctorId = entry.key;
      if (!out.containsKey(doctorId)) continue;
      final code = entry.value;
      bump(doctorId, FairnessMeasure.total);
      bump(doctorId, FairnessMeasure.code(code));
      if (config.isNightShift(code)) bump(doctorId, FairnessMeasure.nights);
      if (weekend) bump(doctorId, FairnessMeasure.weekends);
      if (holiday) bump(doctorId, FairnessMeasure.holidays);
    }
  }
  return out;
}

/// What stage 1 was measured against.
///
/// [monthOnly] is a department with no history: the ledger is absent, or it is
/// there and empty, and the month is measured on its own distribution (rule 36).
/// That is the one test for "no history yet" - `ledger.doctors.isEmpty` - and
/// not a null and not a count of zero.
///
/// [ledgerCountsOnly] is a ledger that carries worked counts but no
/// denominators. It is today's shape, and it is a real state: two doctors of
/// different availability are being compared on raw counts, which is the best
/// that can be done until the denominators land.
///
/// [ledger] is a ledger that carries the availability denominators, so the
/// deviation is measured on shares (`nightShare`, `totalShare`, `shareOf(code)`)
/// rather than on counts. Nothing sets it yet; see `_ledgerCount` for the one
/// place that changes when the ledger gains them.
enum FairnessBasis { monthOnly, ledgerCountsOnly, ledger }

/// One doctor's distance from the department's mean, on one measure.
///
/// Kept as an integer scaled by the number of doctors: the deviation is
/// `count - mean`, and `count * doctors - total` is that same number multiplied
/// by `doctors`, with no rounding anywhere. Comparing scaled values compares
/// the deviations exactly.
class FairnessDeviation {
  /// The largest single deviation in the month, scaled.
  final int largestScaled;

  /// Every deviation added up, scaled.
  final int totalScaled;

  /// What the scaled values are multiplied by: the doctors the mean is over.
  final int scale;

  /// Each doctor's own deviation, summed over the measures, scaled.
  final Map<String, int> byDoctorScaled;

  /// What the deviation was measured against. Three states, not two: a month
  /// with no history, a month measured on the ledger's counts, and a month
  /// measured on the ledger's shares once the ledger carries the denominators
  /// that make two doctors comparable at all (a doctor available 18 days and one
  /// available 26 cannot be compared on nights alone).
  final FairnessBasis basis;

  const FairnessDeviation({
    this.largestScaled = 0,
    this.totalScaled = 0,
    this.scale = 0,
    this.byDoctorScaled = const {},
    this.basis = FairnessBasis.monthOnly,
  });

  /// True when the year's ledger was part of the sum at all, whichever of its
  /// two forms it was in. Kept as its own question because a reader of the
  /// record asks it, and because "no ledger" and "a ledger without
  /// denominators" must never be read as the same thing.
  bool get ledgered => basis != FairnessBasis.monthOnly;

  /// The largest deviation in shifts, for a screen or a report line.
  double get largestShifts => scale == 0 ? 0 : largestScaled / scale;

  /// One doctor's gap, in shifts.
  double gapOf(String doctorId) {
    if (scale == 0) return 0;
    return (byDoctorScaled[doctorId] ?? 0) / scale;
  }
}

/// The ledger's own count for a measure, or zero when the ledger does not carry
/// that doctor yet.
///
/// THIS IS THE ONE PLACE THE DENOMINATORS LAND. When DoctorLedger carries
/// `availableDays`, `availableNights`, `availableWeekends`, `availableHolidays`,
/// `availableTotal`, `availableByCode` and the `nightShare` / `totalShare` /
/// `shareOf(code)` getters, `deviationOf` stops adding counts and compares
/// shares instead, and `FairnessBasis.ledger` becomes the value it reports. The
/// comparison is the same one either way - each doctor against the department's
/// mean - so the stages do not change; only the number they are handed does.
int _ledgerCount(YearLedger? ledger, String doctorId, String measure) {
  if (ledger == null) return 0;
  final row = ledger.doctors[doctorId];
  if (row == null) return 0;
  switch (measure) {
    case FairnessMeasure.total:
      return row.total;
    case FairnessMeasure.nights:
      return row.nights;
    case FairnessMeasure.weekends:
      return row.weekends;
    case FairnessMeasure.holidays:
      return row.holidays;
  }
  if (measure.startsWith('code:')) {
    return row.byCode[measure.substring(5)] ?? 0;
  }
  return 0;
}

/// Every doctor's gap to the department's mean this month, on every measure,
/// with the year's ledger added in when there is one.
FairnessDeviation deviationOf({
  required DepartmentConfig config,
  required Map<String, Map<String, int>> month,
  YearLedger? ledger,
}) {
  final doctors = config.doctors;
  final scale = doctors.length;
  if (scale == 0) return const FairnessDeviation();
  // "No history yet" is the ledger being absent OR empty. A ledger object that
  // exists and carries nobody is not history, and must not be reported as one.
  // Read through a local so the null is settled here rather than left to flow
  // analysis on a bool: the rows are what the loop below walks.
  final ledgerRows = ledger?.doctors ?? const <String, DoctorLedger>{};
  final hasLedger = ledgerRows.isNotEmpty;

  // The measures that exist: the four named ones, every code anybody worked
  // this month, and every code the ledger carries. A measure nobody has any of
  // is all zeroes and adds nothing, so it is not worth carrying.
  final measures = <String>{
    FairnessMeasure.total,
    FairnessMeasure.nights,
    FairnessMeasure.weekends,
    FairnessMeasure.holidays,
  };
  for (final per in month.values) {
    for (final measure in per.keys) {
      measures.add(measure);
    }
  }
  if (hasLedger) {
    for (final row in ledgerRows.values) {
      for (final code in row.byCode.keys) {
        measures.add(FairnessMeasure.code(code));
      }
    }
  }

  var largest = 0;
  var total = 0;
  final byDoctor = <String, int>{for (final doctor in doctors) doctor.id: 0};
  for (final measure in measures) {
    final counts = <String, int>{};
    var sum = 0;
    for (final doctor in doctors) {
      final value = (month[doctor.id]?[measure] ?? 0) +
          _ledgerCount(ledger, doctor.id, measure);
      counts[doctor.id] = value;
      sum += value;
    }
    for (final doctor in doctors) {
      // (count - mean) * doctors, exactly.
      final scaled = counts[doctor.id]! * scale - sum;
      final gap = scaled.abs();
      if (gap > largest) largest = gap;
      total += gap;
      byDoctor[doctor.id] = byDoctor[doctor.id]! + gap;
    }
  }
  return FairnessDeviation(
    largestScaled: largest,
    totalScaled: total,
    scale: scale,
    byDoctorScaled: byDoctor,
    // Counts only, until the ledger carries denominators. The third value of
    // this enum is the day it does.
    basis: hasLedger ? FairnessBasis.ledgerCountsOnly : FairnessBasis.monthOnly,
  );
}

/// One month, measured on the four stages.
class MonthStageValues {
  /// Stage 0a: posts of the department's cover that nobody holds. This is the
  /// cover, not every slot the month happens to hold: a surplus post above the
  /// cover earns nothing here.
  final int coverUnfilled;

  /// Stage 0b: the doctors' numbers, summed - |worked - number| over everyone.
  final int numberGap;

  /// Stage 0c: hard rules other than the numbers - leave, allowed codes, rest,
  /// the run and night limits.
  final int otherBreaches;

  /// Stage 1: the largest deviation, scaled.
  final int largestDeviation;

  /// Stage 2: every deviation added up, scaled.
  final int totalDeviation;

  /// Stage 3: family switches (rules 43 and 44).
  final int familySwitches;

  /// Stage 4: shifts worked against a doctor's own preference.
  final int preferenceMisses;

  const MonthStageValues({
    this.coverUnfilled = 0,
    this.numberGap = 0,
    this.otherBreaches = 0,
    this.largestDeviation = 0,
    this.totalDeviation = 0,
    this.familySwitches = 0,
    this.preferenceMisses = 0,
  });

  MonthStageValues withOtherBreaches(int breaches) => MonthStageValues(
        coverUnfilled: coverUnfilled,
        numberGap: numberGap,
        otherBreaches: breaches,
        largestDeviation: largestDeviation,
        totalDeviation: totalDeviation,
        familySwitches: familySwitches,
        preferenceMisses: preferenceMisses,
      );

  /// The stages as one comparison, best first. Used only to keep a bounded pool
  /// of candidates while the search runs - the choice itself is made stage by
  /// stage in [selectByStages], so no term here can pay for another.
  static int compare(MonthStageValues a, MonthStageValues b) {
    if (a.coverUnfilled != b.coverUnfilled) {
      return a.coverUnfilled.compareTo(b.coverUnfilled);
    }
    if (a.numberGap != b.numberGap) return a.numberGap.compareTo(b.numberGap);
    if (a.otherBreaches != b.otherBreaches) {
      return a.otherBreaches.compareTo(b.otherBreaches);
    }
    if (a.largestDeviation != b.largestDeviation) {
      return a.largestDeviation.compareTo(b.largestDeviation);
    }
    if (a.totalDeviation != b.totalDeviation) {
      return a.totalDeviation.compareTo(b.totalDeviation);
    }
    if (a.familySwitches != b.familySwitches) {
      return a.familySwitches.compareTo(b.familySwitches);
    }
    return a.preferenceMisses.compareTo(b.preferenceMisses);
  }

  /// The value a stage is judged on, by stage.
  int valueOf(FairnessStage stage) {
    switch (stage) {
      case FairnessStage.hardSet:
        // The hard set is three terms in rule 45's own order; they are applied
        // as three stages so that each optimum is fixed before the next.
        return coverUnfilled;
      case FairnessStage.numbers:
        return numberGap;
      case FairnessStage.otherHardRules:
        return otherBreaches;
      case FairnessStage.largestDeviation:
        return largestDeviation;
      case FairnessStage.totalDeviation:
        return totalDeviation;
      case FairnessStage.gathering:
        return familySwitches;
      case FairnessStage.preferences:
        return preferenceMisses;
    }
  }
}

/// The stages in the order they are applied. Rule 45's hard set is three of
/// them, in its own order, because "the cover, then the numbers, then leave,
/// allowed codes, rest, run and night" is an order and not one boolean.
enum FairnessStage {
  hardSet,
  numbers,
  otherHardRules,
  largestDeviation,
  totalDeviation,
  gathering,
  preferences,
}

/// What one stage did: the best value it reached and how many months were still
/// standing afterwards.
class StageStep {
  final FairnessStage stage;
  final int best;
  final int kept;

  const StageStep(this.stage, this.best, this.kept);

  String get name => stage.name;
}

/// The month the stages chose, and the record of how they chose it.
class StagedSelection<T> {
  final T chosen;

  /// Where the chosen month stood in the input. The tie-break is the input
  /// order, which is the seed's own order, so the same seed gives the same
  /// month however many candidates were equal.
  final int chosenIndex;

  /// The last stage that removed a candidate. [FairnessStage.preferences] means
  /// the preferences decided it; when every candidate was equal the value is
  /// [FairnessStage.hardSet] and [undecided] is true.
  final FairnessStage decidedBy;

  /// True when nothing separated the candidates and the first one was kept.
  final bool undecided;

  final List<StageStep> steps;

  const StagedSelection({
    required this.chosen,
    required this.chosenIndex,
    required this.decidedBy,
    required this.undecided,
    required this.steps,
  });
}

/// Apply the stages, in order, to the months the search found.
///
/// Each stage keeps only the candidates that reached its best value, so the
/// best value becomes a constraint on every stage after it - the plan's "each
/// stage fixes the previous optimum as a constraint", applied literally rather
/// than expressed as weights. The first candidate in the input order wins a
/// remaining tie, which keeps the result reproducible from the seed.
StagedSelection<T> selectByStages<T>(
    List<T> candidates, MonthStageValues Function(T) valueOf) {
  if (candidates.isEmpty) {
    throw ArgumentError('no candidate months to choose between');
  }
  var standing = <int>[for (var i = 0; i < candidates.length; i++) i];
  final steps = <StageStep>[];
  var decidedBy = FairnessStage.hardSet;
  var decided = false;
  for (final stage in FairnessStage.values) {
    var best = valueOf(candidates[standing.first]).valueOf(stage);
    for (final index in standing) {
      final value = valueOf(candidates[index]).valueOf(stage);
      if (value < best) best = value;
    }
    final kept = <int>[
      for (final index in standing)
        if (valueOf(candidates[index]).valueOf(stage) == best) index,
    ];
    steps.add(StageStep(stage, best, kept.length));
    if (kept.length < standing.length) {
      decidedBy = stage;
      decided = true;
    }
    standing = kept;
    if (standing.length == 1) break;
  }
  return StagedSelection<T>(
    chosen: candidates[standing.first],
    chosenIndex: standing.first,
    decidedBy: decidedBy,
    undecided: !decided,
    steps: steps,
  );
}

/// Rule 44, measured rather than enforced.
///
/// The rule asks for one stretch of each family in a doctor's month. His decision
/// of 23 December 18:44 («انا موافق رأيك») makes it measured-and-reported, the way
/// rules 4 and 9 became on «نرخي الاختبارين»: a month that leaves a doctor above
/// one stretch is a month the app TELLS him about, not a month it refuses.
///
/// The count is rule 44's own: walk the month in date order, skip the days the
/// doctor holds no code, and count a change of family against the last family he
/// worked. A code with no family is not a family and does not break a stretch.
/// That is the same count `analyse` writes into `DoctorAnalysis.familySwitches`,
/// and the two must never disagree - a month whose report says one number and
/// whose finding says another is worse than no finding at all, so the test beside
/// this file asserts they agree on every doctor of every month it builds.
class Rule44Finding {
  /// The doctor the month left above one stretch.
  final String doctorId;

  /// His name as the department spells it. Carried because the sentence the app
  /// shows names a doctor by his name and not by his id, and because the month's
  /// report is keyed by name today (see [doctorsAboveOneStretch]).
  final String doctorName;

  /// How many stretches of a family his month carries, counted the rule's way.
  final int switches;

  const Rule44Finding(this.doctorId, this.doctorName, this.switches);

  @override
  String toString() => '$doctorName=$switches';
}

/// Every doctor whose month carries more than one stretch of a family, worst
/// first, with the count. Empty means the rule is satisfied for every doctor -
/// which is the normal case and must not be reported as an absence of data.
///
/// [config] is needed for [familyOf] and for each doctor's name. A family is a
/// property of the code, and the month does not carry the department.
///
/// The finding is keyed by id. The month's own `report.analysis` is keyed by
/// NAME in this tree (`generator.dart` writes `out[doctor.name] = ...`), so a
/// reader comparing the two has to look up by name until that key is changed -
/// which is a separate line, and one this function does not depend on.
List<Rule44Finding> doctorsAboveOneStretch(
    DepartmentConfig config, MonthSchedule schedule) {
  final keys = schedule.days.keys.toList()..sort();
  final out = <Rule44Finding>[];
  for (final doctor in config.doctors) {
    var switches = 0;
    String? lastFamily;
    for (final key in keys) {
      String? code;
      for (final slot in schedule.days[key]!) {
        if (slot.doctorId == doctor.id) {
          code = slot.code;
          break;
        }
      }
      if (code == null) continue;
      final family = familyOf(config, code);
      if (family == null) continue;
      if (lastFamily != null && family != lastFamily) switches++;
      lastFamily = family;
    }
    if (switches > 1) out.add(Rule44Finding(doctor.id, doctor.name, switches));
  }
  // Worst first, then by id, so two runs of the same month print the same order
  // and a change in the order is a change in the month rather than in a map.
  out.sort((a, b) {
    final byCount = b.switches.compareTo(a.switches);
    return byCount != 0 ? byCount : a.doctorId.compareTo(b.doctorId);
  });
  return out;
}

/// The one sentence the app says when the list is not empty. It is here rather
/// than in the widget so the wording is testable and so the same sentence is
/// used wherever it is shown.
String rule44Sentence(List<Rule44Finding> findings) {
  if (findings.isEmpty) return '';
  final names = findings.map((f) => f.doctorName).join(', ');
  return findings.length == 1
      ? 'This month has one doctor I could not give one stretch: $names'
      : 'This month has ${findings.length} doctors I could not give one stretch: '
          '$names';
}
