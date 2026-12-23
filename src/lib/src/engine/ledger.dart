import '../model/model.dart';

/// One doctor's year so far: what he has worked, counted the ways the rules care
/// about, and - since item 3 - the opportunity he had to work it. Two doctors
/// with the same nights are not equal if one of them was on leave for a third of
/// the month, so every count carries its own denominator.
class DoctorLedger {
  final String doctorId;
  final Map<String, int> byCode;
  final int weekends;
  final int holidays;
  final int nights;
  final int total;

  /// The opportunity behind the counts: the days he could be given, the posts
  /// that existed on those days, and how many of them were nights.
  final int availableDays;
  final int availableNights;
  final int availableTotal;
  final Map<String, int> availableByCode;

  const DoctorLedger({
    required this.doctorId,
    this.byCode = const {},
    this.weekends = 0,
    this.holidays = 0,
    this.nights = 0,
    this.total = 0,
    this.availableDays = 0,
    this.availableNights = 0,
    this.availableTotal = 0,
    this.availableByCode = const {},
  });

  /// Nothing divides by zero: a doctor with no opportunity has a share of zero,
  /// which is a statement about the denominator and not about him.
  double get nightShare =>
      availableNights <= 0 ? 0.0 : nights / availableNights;

  double get totalShare => availableTotal <= 0 ? 0.0 : total / availableTotal;

  double shareOf(String code) {
    final available = availableByCode[code] ?? 0;
    if (available <= 0) return 0.0;
    return (byCode[code] ?? 0) / available;
  }

  Map<String, dynamic> toJson() => {
        'doctorId': doctorId,
        'byCode': byCode,
        'weekends': weekends,
        'holidays': holidays,
        'nights': nights,
        'total': total,
        'availableDays': availableDays,
        'availableNights': availableNights,
        'availableTotal': availableTotal,
        'availableByCode': availableByCode,
      };

  static DoctorLedger fromJson(Map<String, dynamic> j) => DoctorLedger(
        doctorId: j['doctorId'] as String,
        byCode: (j['byCode'] as Map?)?.map(
                (k, v) => MapEntry(k.toString(), (v as num).toInt())) ??
            const {},
        weekends: (j['weekends'] as num?)?.toInt() ?? 0,
        holidays: (j['holidays'] as num?)?.toInt() ?? 0,
        nights: (j['nights'] as num?)?.toInt() ?? 0,
        total: (j['total'] as num?)?.toInt() ?? 0,
        availableDays: (j['availableDays'] as num?)?.toInt() ?? 0,
        availableNights: (j['availableNights'] as num?)?.toInt() ?? 0,
        availableTotal: (j['availableTotal'] as num?)?.toInt() ?? 0,
        availableByCode: (j['availableByCode'] as Map?)?.map(
                (k, v) => MapEntry(k.toString(), (v as num).toInt())) ??
            const {},
      );

  DoctorLedger plus(String code,
          {required bool weekend,
          required bool holiday,
          required bool night}) =>
      DoctorLedger(
        doctorId: doctorId,
        byCode: {...byCode, code: (byCode[code] ?? 0) + 1},
        weekends: weekends + (weekend ? 1 : 0),
        holidays: holidays + (holiday ? 1 : 0),
        nights: nights + (night ? 1 : 0),
        total: total + 1,
        availableDays: availableDays,
        availableNights: availableNights,
        availableTotal: availableTotal,
        availableByCode: availableByCode,
      );

  /// The month's opportunity, added to the year's running total. It is counted
  /// from the department's own settings and the month's own days, never from
  /// what the month happened to place: the denominator is what he could have
  /// been given, and a month that placed him nothing still gave him the days.
  DoctorLedger withOpportunity({
    required int days,
    required int nightPosts,
    required int totalPosts,
    required Map<String, int> byCodePosts,
  }) =>
      DoctorLedger(
        doctorId: doctorId,
        byCode: byCode,
        weekends: weekends,
        holidays: holidays,
        nights: nights,
        total: total,
        availableDays: availableDays + days,
        availableNights: availableNights + nightPosts,
        availableTotal: availableTotal + totalPosts,
        availableByCode: {
          for (final e in {...availableByCode}.entries) e.key: e.value,
          for (final e in byCodePosts.entries)
            e.key: (availableByCode[e.key] ?? 0) + e.value,
        },
      );
}

/// A month that was offered to the year and not counted, with the reason. It is
/// on the record so a caller can tell "nothing was offered" from "something was
/// offered and turned away".
class LedgerRefusal {
  final String monthKey;
  final String reason;

  const LedgerRefusal({required this.monthKey, required this.reason});

  Map<String, dynamic> toJson() => {'monthKey': monthKey, 'reason': reason};

  static LedgerRefusal fromJson(Map<String, dynamic> j) => LedgerRefusal(
        monthKey: j['monthKey'] as String,
        reason: j['reason'] as String,
      );
}

/// A department's year: every doctor's counts, the department's mean, each
/// doctor's distance from it, and the months it refused. This is what "fair over
/// the year" means in numbers, and it is carried into the next month rather than
/// reset.
class YearLedger {
  final int year;
  final Map<String, DoctorLedger> doctors;
  final List<LedgerRefusal> refused;

  const YearLedger({
    required this.year,
    this.doctors = const {},
    this.refused = const [],
  });

  DoctorLedger of(String doctorId) =>
      doctors[doctorId] ?? DoctorLedger(doctorId: doctorId);

  double get meanNights {
    if (doctors.isEmpty) return 0;
    final total = doctors.values.fold<int>(0, (s, d) => s + d.nights);
    return total / doctors.length;
  }

  /// Positive means the doctor has carried more nights than his share.
  double deviationNights(String doctorId) => of(doctorId).nights - meanNights;

  /// Only an approved month moves the year. A draft or a saved month is offered
  /// and refused by name, so a caller can see that it was not counted; an
  /// imported record is counted because the caller says it is a record
  /// (`asRecord`), not a proposal.
  YearLedger add(DepartmentConfig config, MonthSchedule schedule,
      {bool asRecord = false}) {
    final dates = schedule.orderedDates;
    final monthKey = dates.isEmpty
        ? '${config.id}|'
        : '${config.id}|${dates.first.substring(0, 7)}';
    if (!asRecord && schedule.state != MonthState.approved) {
      return YearLedger(
        year: year,
        doctors: doctors,
        refused: [
          ...refused,
          LedgerRefusal(monthKey: monthKey, reason: 'not approved'),
        ],
      );
    }
    final next = {for (final e in doctors.entries) e.key: e.value};
    for (final doctor in config.doctors) {
      next[doctor.id] ??= DoctorLedger(doctorId: doctor.id);
    }
    // The opportunity each doctor had, counted from the department's settings:
    // a day he is on leave is a day that could not be given to him, and a post
    // that exists on a day he could work is a post he could have been given.
    final opportunity = <String, Map<String, int>>{};
    final daysAvailable = <String, int>{};
    for (final doctor in config.doctors) {
      final away = <String>{
        ...doctor.unavailableDates,
        for (final range in doctor.leave) ...range.dates,
      };
      var days = 0;
      final posts = <String, int>{};
      for (final key in dates) {
        if (away.contains(key)) continue;
        days++;
        final date = parseDateKey(key);
        final codes = config.coverage[date.weekday] ?? const <String>[];
        for (final code in codes) {
          posts[code] = (posts[code] ?? 0) + 1;
        }
      }
      daysAvailable[doctor.id] = days;
      opportunity[doctor.id] = posts;
    }
    for (final key in dates) {
      final date = parseDateKey(key);
      final weekend = config.weekendDays.contains(date.weekday);
      final holiday = config.holidays.contains(key);
      for (final slot in schedule.days[key]!) {
        final id = slot.doctorId;
        if (id == null) continue;
        // Rule 19 and rule 42: night is the department's setting, and the
        // wrap-aware test lives in one place. The inline form below only
        // agreed with it while the window crossed midnight; for a window like
        // 07:00-15:00 it called a 19:00 shift a night, so the ledger's night
        // count and the fairness night share were answers to a different
        // question from the one the engine asks.
        final night = config.isNightShift(slot.code);
        final current = next[id] ?? DoctorLedger(doctorId: id);
        next[id] = current.plus(slot.code,
            weekend: weekend, holiday: holiday, night: night);
      }
    }
    for (final doctor in config.doctors) {
      final posts = opportunity[doctor.id] ?? const <String, int>{};
      var nightPosts = 0;
      for (final e in posts.entries) {
        // Rule 19 and rule 42: night is the department's setting, and the
        // wrap-aware test lives in one place. The inline form below only
        // agreed with it while the window crossed midnight; for a window like
        // 07:00-15:00 it called a 19:00 shift a night, so the ledger's night
        // count and the fairness night share were answers to a different
        // question from the one the engine asks.
        final night = config.isNightShift(e.key);
        if (night) nightPosts += e.value;
      }
      final totalPosts = posts.values.fold<int>(0, (s, v) => s + v);
      final current = next[doctor.id] ?? DoctorLedger(doctorId: doctor.id);
      next[doctor.id] = current.withOpportunity(
        days: daysAvailable[doctor.id] ?? 0,
        nightPosts: nightPosts,
        totalPosts: totalPosts,
        byCodePosts: posts,
      );
    }
    return YearLedger(year: year, doctors: next, refused: refused);
  }

  Map<String, dynamic> toJson() => {
        'year': year,
        'doctors': doctors.values.map((d) => d.toJson()).toList(),
        'refused': refused.map((r) => r.toJson()).toList(),
      };

  static YearLedger fromJson(Map<String, dynamic> j) => YearLedger(
        year: (j['year'] as num).toInt(),
        doctors: {
          for (final d in (j['doctors'] as List? ?? const []))
            (d as Map<String, dynamic>)['doctorId'] as String:
                DoctorLedger.fromJson(d),
        },
        refused: [
          for (final r in (j['refused'] as List? ?? const []))
            LedgerRefusal.fromJson(r as Map<String, dynamic>),
        ],
      );
}
