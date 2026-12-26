/// The check that runs before a month is built.
///
/// It never changes a number a person typed. It answers one question: with these
/// numbers, this cover and this leave, can every post be covered and every
/// number met? When the answer is no it names what is short and by how much,
/// and offers the smallest change that would make it possible.
library;

import '../model/model.dart';

class FeasibilityIssue {
  final String kind; // capacity | day | code | leave
  final String detail;
  final int shortfall;
  final String? date;
  final String? doctor;
  const FeasibilityIssue({
    required this.kind,
    required this.detail,
    this.shortfall = 0,
    this.date,
    this.doctor,
  });
}

class FeasibilityReport {
  final int capacity;
  final int requirement;
  final List<FeasibilityIssue> issues;
  final List<String> suggestions;

  const FeasibilityReport({
    required this.capacity,
    required this.requirement,
    this.issues = const [],
    this.suggestions = const [],
  });

  bool get feasible => issues.isEmpty;
}

class Feasibility {
  final DepartmentConfig config;

  /// Rules 67 and 68: the month's absences and the day each contract starts.
  /// The pre-build check has to know both, or it promises a month the engine
  /// cannot build: capacity is over the remaining days and the minimum is
  /// checked day by day (rule 67 item 3).
  final List<MonthAbsence> absences;
  final Map<String, String> startDates;

  const Feasibility(this.config,
      {this.absences = const [], this.startDates = const {}});

  bool _away(String doctorId, String key) {
    for (final absence in absences) {
      if (absence.doctorId == doctorId && absence.covers(key)) return true;
    }
    return false;
  }

  bool _beforeStart(String doctorId, String key) {
    final start = startDates[doctorId] ?? config.doctorById(doctorId)?.startDate;
    if (start == null || start.isEmpty) return false;
    return key.compareTo(start) < 0;
  }

  FeasibilityReport check(int year, int month) {
    final dates = <DateTime>[];
    for (var d = DateTime(year, month, 1);
        d.month == month;
        d = DateTime(year, month, d.day + 1)) {
      dates.add(d);
    }

    final capacity =
        config.doctors.fold<int>(0, (sum, d) => sum + d.targetShifts);
    final requirement =
        dates.fold<int>(0, (sum, d) => sum + config.postsFor(d).length);
    final issues = <FeasibilityIssue>[];
    final suggestions = <String>[];

    if (capacity < requirement) {
      final gap = requirement - capacity;
      issues.add(FeasibilityIssue(
        kind: 'capacity',
        detail: 'the cover needs $requirement shifts and the numbers add up to '
            '$capacity',
        shortfall: gap,
      ));
      suggestions.add('raise the numbers by $gap in total, or lower the cover '
          'by $gap posts');
    }

    for (final date in dates) {
      final key = dateKey(date);
      final posts = config.postsFor(date);
      if (posts.isEmpty) continue;

      // Who can work at all that day.
      final available = config.doctors.where((doctor) {
        if (doctor.unavailableDates.contains(key)) return false;
        if (_away(doctor.id, key)) return false;
        if (_beforeStart(doctor.id, key)) return false;
        if (!doctor.worksWeekends && config.weekendDays.contains(date.weekday)) {
          return false;
        }
        return true;
      }).toList();

      if (available.length < posts.length) {
        final gap = posts.length - available.length;
        issues.add(FeasibilityIssue(
          kind: 'day',
          date: key,
          shortfall: gap,
          detail: '$gap more doctor${gap == 1 ? '' : 's'} needed: '
              '${posts.length} posts and ${available.length} available',
        ));
      }

      final demanded = <String, int>{};
      for (final code in posts) {
        demanded[code] = (demanded[code] ?? 0) + 1;
      }
      demanded.forEach((code, want) {
        final canTake = available.where((d) => d.allows(code)).length;
        if (canTake < want) {
          issues.add(FeasibilityIssue(
            kind: 'code',
            date: key,
            shortfall: want - canTake,
            detail: '$code needs $want and only $canTake can take it',
          ));
        }
      });
    }

    if (issues.isNotEmpty && issues.every((i) => i.kind == 'capacity')) {
      suggestions.add('or give one doctor ${issues.first.shortfall} more '
          'shifts for this month');
    }
    return FeasibilityReport(
      capacity: capacity,
      requirement: requirement,
      issues: issues,
      suggestions: suggestions,
    );
  }

  /// The smallest single change that would let the post at [date], [code] be
  /// filled, or null when the thing in the way is a rest or run limit rather
  /// than availability, an allowed code or a number.
  ///
  /// [remaining] is each doctor's number for the month minus what he already
  /// holds; [busy] is the doctors already working that day. Both come from the
  /// month that was built, so the answer is about that month and not about a
  /// hypothetical one.
  ///
  /// A rest or run limit is deliberately not answered here. A doctor who is
  /// free, allowed the code and short of his number could not take this post
  /// because of the gap around it, and telling the head "give him one more
  /// shift" would be advice that does not work. The post's own reason line
  /// already names that case (rule 51), and this returns null for it.
  SmallestChange? smallestChangeFor(
    DateTime date,
    String code, {
    Map<String, int>? remaining,
    Set<String> busy = const {},
  }) {
    final key = dateKey(date);
    final weekend = config.weekendDays.contains(date.weekday);

    // A doctor who is there, may take the code, and is not already working:
    // if his number is used up, one more shift is the smallest change.
    for (final doctor in config.doctors) {
      if (busy.contains(doctor.id)) continue;
      if (doctor.unavailableDates.contains(key)) continue;
      if (!doctor.worksWeekends && weekend) continue;
      if (!doctor.allows(code)) continue;
      final left = remaining == null ? 0 : (remaining[doctor.id] ?? 0);
      if (left > 0) {
        // He could have taken it: what stopped him is a rest or run limit, and
        // that is not a change to a number.
        return null;
      }
      return SmallestChange(SmallestChange.addShift, key, code,
          doctorId: doctor.id);
    }

    // Nobody free may take the code: the next smallest change is to allow it to
    // someone who is there.
    for (final doctor in config.doctors) {
      if (busy.contains(doctor.id)) continue;
      if (doctor.unavailableDates.contains(key)) continue;
      if (!doctor.worksWeekends && weekend) continue;
      return SmallestChange(SmallestChange.allowCode, key, code,
          doctorId: doctor.id);
    }

    // Nobody at all: the post itself has to go.
    return SmallestChange(SmallestChange.lowerCover, key, code);
  }
}
