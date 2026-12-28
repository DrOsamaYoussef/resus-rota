import '../model/model.dart';

/// A number on the month board that the calendar cannot hold.
///
/// The board takes a written number literally - that is the head's decision and
/// it is not rounded or capped (`numberForMonth`). What it must not do is stay
/// silent when the number is larger than the days the doctor can work: the
/// engine then builds a month that ends short and reports a breach the head
/// could have been told about before a single shift was placed.
///
/// Measured 28 December 2026: a doctor with a number of 8 who left on 8 January
/// has 8 calendar days, so 8 was reachable only by working every one of them;
/// the month ended 7/8 with a breach beside it. A doctor whose number is 18 and
/// who is away for seventeen days is the same defect with a bigger gap.
class NumberWarning {
  /// The doctor the number belongs to.
  final String doctorId;
  final String doctorName;

  /// The number written for him in this month (or his own target when the month
  /// carries none).
  final int number;

  /// The days he can actually be given a shift on: inside his contract, inside
  /// the month, not on leave, and on a weekday his contract lets him work.
  final int availableDays;

  const NumberWarning({
    required this.doctorId,
    required this.doctorName,
    required this.number,
    required this.availableDays,
  });

  /// The most he could reach: one shift a day, and never more than his number.
  int get maxPossible => number < availableDays ? number : availableDays;

  /// How far the number is beyond the calendar.
  int get beyond => number - availableDays;
}

/// The doctors whose written number is more than the days they can work, and
/// the department's own total when it is more than the days can carry.
class NumberCheck {
  final List<NumberWarning> doctors;
  final int numbersTotal;
  final int daysTotal;

  const NumberCheck({
    this.doctors = const [],
    this.numbersTotal = 0,
    this.daysTotal = 0,
  });

  bool get isEmpty => doctors.isEmpty && numbersTotal <= daysTotal;

  /// True when the department's numbers add up to more than the days can hold,
  /// even with every doctor working every day he has.
  bool get totalBeyond => numbersTotal > daysTotal;
}

/// Reads one month's numbers against its own calendar.
///
/// `prorate` is the department's switch: with it on, a doctor with no written
/// number has his target pro-rated over the days he is here, and that number
/// cannot exceed them by construction. A written number is taken as written, so
/// it is the one that can be impossible - and it is checked the same way.
NumberCheck numberCheck(
  DepartmentConfig config,
  int year,
  int month, {
  MonthTerms? terms,
}) {
  final daysInMonth = DateTime(year, month + 1, 0).day;
  final monthStart = DateTime(year, month, 1);
  final monthEnd = DateTime(year, month, daysInMonth);
  final warnings = <NumberWarning>[];
  var numbersTotal = 0;
  var daysTotal = 0;
  for (final doctor in config.doctors) {
    final number = numberForMonth(doctor, terms, year, month,
        prorate: config.prorateTarget);
    numbersTotal += number;
    var from = monthStart;
    var to = monthEnd;
    final start = doctor.startDate == null
        ? null
        : DateTime.tryParse(doctor.startDate!);
    final left =
        doctor.leftDate == null ? null : DateTime.tryParse(doctor.leftDate!);
    if (start != null && start.isAfter(from)) from = start;
    if (left != null && left.isBefore(to)) to = left;
    // A leave range's days are meant to be mirrored into `unavailableDates`,
    // but the check does not lean on that: the ranges are read here too, so a
    // day the head set as leave is never counted as a day the number can be
    // reached on.
    final away = <String>{...doctor.unavailableDates};
    for (final range in doctor.leave) {
      away.addAll(range.dates);
    }
    var available = 0;
    for (var d = from;
        !d.isAfter(to);
        d = DateTime(d.year, d.month, d.day + 1)) {
      if (d.month != month) continue;
      if (away.contains(dateKey(d))) continue;
      if (!doctor.worksOn(d.weekday, config.weekendDays)) continue;
      available++;
    }
    daysTotal += available;
    if (number > available) {
      warnings.add(NumberWarning(
        doctorId: doctor.id,
        doctorName: doctor.name,
        number: number,
        availableDays: available,
      ));
    }
  }
  return NumberCheck(
      doctors: warnings, numbersTotal: numbersTotal, daysTotal: daysTotal);
}
