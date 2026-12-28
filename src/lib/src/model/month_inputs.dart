import 'model.dart';

/// Rule 59: a month's own inputs are a file.
///
/// Rule 15 names the five inputs: the month itself, the doctors available, the
/// number each doctor must achieve, their leave and special requests, and the
/// last days of the month before. This class is those five, nothing more, so a
/// month can be handed to someone else - or reopened next year - and built again
/// from the same inputs rather than from whatever the department happens to say
/// today.
///
/// Rule 59 has a second half that decides the shape: *loading one never touches
/// another month*. So a loaded file is used to build that one month and is never
/// written back over the department. [configForBuild] returns the settings
/// snapshot as a config for the engine to read; saving it would move every other
/// month's rules under it, which is exactly what the rule forbids.
class MonthInputs {
  /// Rule 15 (1): the month itself.
  final int year;
  final int month;

  /// Rule 15 (2): the doctors available, as they stood - id, name, role, the
  /// codes each may work, and whether he works weekends. Frozen here because a
  /// doctor who leaves next month must not change a month already saved.
  final List<Map<String, dynamic>> doctors;

  /// Rule 15 (3): the number each doctor must achieve, by doctor id.
  final Map<String, int> numbers;

  /// Rule 15 (4): leave, by doctor id, as dates.
  final Map<String, List<String>> leave;

  /// Rule 15 (4): special requests as they stood, kept as written.
  final List<Map<String, dynamic>> requests;

  /// Rule 15 (5): the last days of the month before, as assignments.
  final List<Map<String, dynamic>> previousTail;

  /// The department settings the month was built under (rule 66), and their
  /// version. Null on a file written before the snapshot existed.
  final Map<String, dynamic>? settings;
  final int settingsVersion;
  final String? takenAt;

  const MonthInputs({
    required this.year,
    required this.month,
    this.doctors = const [],
    this.numbers = const {},
    this.leave = const {},
    this.requests = const [],
    this.previousTail = const [],
    this.settings,
    this.settingsVersion = 0,
    this.takenAt,
  });

  /// The month this file belongs to, as the store and the rest of the app key
  /// months: yyyy-mm.
  String get key =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';

  String get fileName => 'resus-rota-inputs-$key.json';

  /// How many of rule 15's five inputs this file actually carries, so a reader
  /// can say which one is missing instead of calling the file complete.
  Map<String, bool> get completeness => {
        'month': year >= 2000 && month >= 1 && month <= 12,
        'doctors': doctors.isNotEmpty,
        'numbers': numbers.isNotEmpty,
        'leaveAndRequests': leave.isNotEmpty || requests.isNotEmpty,
        'previousTail': previousTail.isNotEmpty,
      };

  bool get isComplete => completeness.values.every((present) => present);

  /// Take the inputs as they stand for one month.
  ///
  /// [numbers] is what the head set for this month when it differs from the
  /// doctors' own targets; [previous] is the month before, from which only its
  /// last days are kept.
  static MonthInputs capture({
    required DepartmentConfig config,
    required int year,
    required int month,
    MonthSchedule? previous,
    Map<String, int>? numbers,
    List<Map<String, dynamic>> requests = const [],
    String? takenAt,
  }) {
    // Item 9: the number recorded is the number the month will be built with,
    // which is the doctor's own number over the days his contract covers this
    // month. A doctor with no dates, or dates that span it, records his own
    // number to the shift, so a file written before this rule reads the same as
    // one written after it for every department that has no joiners or leavers.
    final byId = <String, int>{
      for (final d in config.doctors)
        d.id: numberForMonth(
            d, MonthTerms(numbers: numbers ?? const {}), year, month,
            prorate: config.prorateTarget),
    };
    final leave = <String, List<String>>{};
    for (final d in config.doctors) {
      if (d.unavailableDates.isNotEmpty) {
        leave[d.id] = [...d.unavailableDates]..sort();
      }
    }
    return MonthInputs(
      year: year,
      month: month,
      doctors: [for (final d in config.doctors) d.toJson()],
      numbers: byId,
      leave: leave,
      requests: requests,
      previousTail: _tail(previous),
      settings: config.toJson(),
      settingsVersion: config.settingsVersion,
      takenAt: takenAt ?? DateTime.now().toIso8601String(),
    );
  }

  /// Rule 15 (5): the last days of the month before. Three days is what the
  /// generator needs to judge a shift that runs across the boundary; a month
  /// with fewer days carries what it has.
  static List<Map<String, dynamic>> _tail(MonthSchedule? previous) {
    if (previous == null) return const [];
    final keys = previous.orderedDates;
    final take = keys.length <= 3 ? keys : keys.sublist(keys.length - 3);
    final out = <Map<String, dynamic>>[];
    for (final key in take) {
      for (final slot in previous.days[key] ?? const <Slot>[]) {
        out.add({
          'date': key,
          'code': slot.code,
          'doctorId': slot.doctorId,
        });
      }
    }
    return out;
  }

  Map<String, dynamic> toJson() => {
        'kind': 'resus-rota-month-inputs',
        'version': 1,
        'key': key,
        'year': year,
        'month': month,
        'doctors': doctors,
        'numbers': numbers,
        'leave': leave,
        'requests': requests,
        'previousTail': previousTail,
        'settings': settings,
        'settingsVersion': settingsVersion,
        'takenAt': takenAt,
      };

  static MonthInputs fromJson(Map<String, dynamic> j) {
    List<Map<String, dynamic>> maps(Object? value) =>
        ((value as List?) ?? const [])
            .map((e) => (e as Map).cast<String, dynamic>())
            .toList();
    return MonthInputs(
      year: (j['year'] as num).toInt(),
      month: (j['month'] as num).toInt(),
      doctors: maps(j['doctors']),
      numbers: ((j['numbers'] as Map?) ?? const {})
          .map((k, v) => MapEntry(k.toString(), (v as num).toInt())),
      leave: ((j['leave'] as Map?) ?? const {}).map((k, v) => MapEntry(
          k.toString(), ((v as List?) ?? const []).map((e) => e.toString()).toList())),
      requests: maps(j['requests']),
      previousTail: maps(j['previousTail']),
      settings: (j['settings'] as Map?)?.cast<String, dynamic>(),
      settingsVersion: (j['settingsVersion'] as num?)?.toInt() ?? 0,
      takenAt: j['takenAt'] as String?,
    );
  }

  /// The settings this month was built under, as a config for the engine.
  ///
  /// Hand it to a build for this month only. Do not save it: writing it back
  /// would change the rules under every other month (rule 59).
  DepartmentConfig? configForBuild() {
    final snapshot = settings;
    if (snapshot == null) return null;
    return DepartmentConfig.fromJson(snapshot);
  }

  /// The numbers as a map the generator can use, restricted to the doctors this
  /// file names - a number for a doctor who is not in it is not this month's.
  Map<String, int> numbersFor(DepartmentConfig config) {
    final ids = {for (final d in config.doctors) d.id};
    return {
      for (final entry in numbers.entries)
        if (ids.contains(entry.key)) entry.key: entry.value,
    };
  }

  /// Rule 59, the isolation half: true when this file names the same month as
  /// [other]. Loading a file may only ever replace the month it names.
  bool belongsTo(MonthSchedule other) =>
      other.year == year && other.month == month;
}
