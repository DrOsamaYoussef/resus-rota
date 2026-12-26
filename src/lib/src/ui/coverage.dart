import '../model/model.dart';

/// Coverage counted per shift code, never as one number a day.
///
/// The plan's decision 18, in its own words: each shift code carries its own
/// minimum in the panel; a day is short only when a code that has a minimum has
/// nobody on it; a code with no minimum set being empty is not a shortfall; and
/// extra shifts above the core are counted on their own and never cover another
/// code's gap.
///
/// The panel's own cover for a day is where that minimum lives: a code the day
/// asks for at least once has a minimum on that day, a code it does not ask for
/// has none. So the day's requirement is the set of codes the cover names, and
/// what is filled is how many of those codes have somebody on them. A second
/// doctor on the same code is an extra shift: it counts as a shift worked, and
/// it never fills another code's gap.
class DayCoreCoverage {
  final String key;
  final DateTime date;

  /// The codes the panel asks for on this day, once each, in the panel's order.
  final List<String> required;

  /// How many doctors stand on each code that day.
  final Map<String, int> placed;

  const DayCoreCoverage({
    required this.key,
    required this.date,
    required this.required,
    required this.placed,
  });

  /// How many of the core codes have somebody on them.
  int get filled => required.where((c) => (placed[c] ?? 0) > 0).length;

  /// How many core codes the day asks for.
  int get needed => required.length;

  /// The core codes with nobody on them: the day's shortfall, by name.
  List<String> get missing =>
      [for (final c in required) if ((placed[c] ?? 0) == 0) c];

  bool get isShort => missing.isNotEmpty;

  int placedOn(String code) => placed[code] ?? 0;
}

/// A month's worth of [DayCoreCoverage], and the totals the card reads.
class CoreCoverage {
  final List<DayCoreCoverage> days;

  /// Every core code the month asks for, in the department's own code order.
  final List<String> codes;

  const CoreCoverage(this.days, this.codes);

  factory CoreCoverage.of(DepartmentConfig? config, MonthSchedule schedule) {
    final out = <DayCoreCoverage>[];
    final seen = <String>[];
    final lastDay = DateTime(schedule.year, schedule.month + 1, 0).day;
    for (var d = 1; d <= lastDay; d++) {
      final date = DateTime(schedule.year, schedule.month, d);
      final key = dateKey(date);
      final slots = schedule.days[key] ?? const <Slot>[];
      final required = <String>[];
      if (config != null) {
        for (final code in config.postsFor(date)) {
          if (!required.contains(code)) required.add(code);
        }
      } else {
        // No department in hand: the month's own posts are the only statement
        // of what the day asks for.
        for (final slot in slots) {
          if (!required.contains(slot.code)) required.add(slot.code);
        }
      }
      final placed = <String, int>{};
      for (final slot in slots) {
        if (slot.doctorId == null) continue;
        placed[slot.code] = (placed[slot.code] ?? 0) + 1;
      }
      for (final code in required) {
        if (!seen.contains(code)) seen.add(code);
      }
      out.add(DayCoreCoverage(
          key: key, date: date, required: required, placed: placed));
    }
    if (config != null) {
      final order = [for (final s in config.shiftCodes) s.code];
      int rank(String c) {
        final i = order.indexOf(c);
        return i < 0 ? order.length + seen.indexOf(c) : i;
      }

      seen.sort((a, b) => rank(a).compareTo(rank(b)));
    }
    return CoreCoverage(out, seen);
  }

  /// Core shifts the month asks for, summed over its days.
  int get needed => days.fold(0, (a, d) => a + d.needed);

  /// Core shifts filled, summed over its days.
  int get filled => days.fold(0, (a, d) => a + d.filled);

  /// Days on which at least one core code has nobody.
  int get daysShort => days.where((d) => d.isShort).length;

  /// Days on which this code is asked for.
  int daysAsking(String code) =>
      days.where((d) => d.required.contains(code)).length;

  /// Days on which this code is asked for and nobody stands on it.
  int daysShortOf(String code) => days
      .where((d) => d.required.contains(code) && (d.placed[code] ?? 0) == 0)
      .length;

  DayCoreCoverage? forDate(DateTime date) {
    final key = dateKey(date);
    for (final d in days) {
      if (d.key == key) return d;
    }
    return null;
  }

  /// The same coverage over a run of days, for the week view.
  CoreCoverage window(DateTime from, DateTime to) {
    final start = dateKey(DateTime(from.year, from.month, from.day));
    final end = dateKey(DateTime(to.year, to.month, to.day));
    return CoreCoverage(
        [for (final d in days) if (d.key.compareTo(start) >= 0 && d.key.compareTo(end) <= 0) d],
        codes);
  }
}
