import 'dart:convert';

import '../export/sheet_launcher.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';
import '../engine/background.dart';
import '../engine/month_engine.dart';
import '../engine/generator.dart';
import '../engine/ledger.dart';
import '../model/model.dart';
import '../model/review.dart';
import '../validation/validator.dart';
import 'roster_store.dart';

/// Everything the app keeps, on the device, with no network at any point.
///
/// It holds a collection of departments, not one: a department is keyed by its
/// id, and a month is keyed by its department and its month, so two departments
/// never overwrite each other. The account-backed store will implement the same
/// [RosterStore] surface without the engine or the screens changing.
/// What a backup file holds, read and checked but not applied.
class BackupPreview {
  final List<String> problems;
  final List<DepartmentConfig> departments;
  final Map<String, MonthSchedule> months;
  final Map<String, YearLedger> ledgers;
  final List<dynamic> requests;

  const BackupPreview({
    this.problems = const [],
    this.departments = const [],
    this.months = const {},
    this.ledgers = const {},
    this.requests = const [],
  });

  bool get isEmpty =>
      departments.isEmpty &&
      months.isEmpty &&
      ledgers.isEmpty &&
      requests.isEmpty;

  int get doctorCount =>
      departments.fold<int>(0, (sum, d) => sum + d.doctors.length);

  List<MonthSchedule> monthsFor(String departmentId) => [
        for (final entry in months.entries)
          if (entry.key.startsWith('$departmentId|')) entry.value,
      ];
}

class AppStore extends ChangeNotifier implements RosterStore {
  static const _kDepartments = 'resusrota.departments';
  static const _kActive = 'resusrota.active';
  static const _kMonths = 'resusrota.months';
  static const _kRequests = 'resusrota.requests';
  static const _kLocale = 'resusrota.locale';
  static const _kTheme = 'resusrota.theme';

  /// The old single-department key, read once so nothing already on a device is
  /// lost when the store became a collection.
  static const _kLegacyConfig = 'resusrota.config';

  /// The build this binary came from. The CI passes the commit and the build
  /// minute as a define, and this constant is written to storage on load: a
  /// string nothing reads is dropped from a release build, and a bundle that
  /// cannot say which build it is has to be identified from outside, which is
  /// how two deploys in one night became indistinguishable.
  static const String buildStamp =
      String.fromEnvironment('BUILD_STAMP', defaultValue: 'unstamped');
  static const _kBuild = 'resusrota.build';

  final List<DepartmentConfig> _departments = [];
  String? _activeId;
  final Map<String, MonthSchedule> _months = {};

  /// Each department's year, keyed "deptId|yyyy": what every doctor has already
  /// worked, so the next month is judged over the year rather than alone.
  final Map<String, YearLedger> _ledgers = {};

  /// Rule 66: every version of a department's settings, oldest first, keyed by
  /// department id. A month names the version it was built under, and this is
  /// where that version can be read back: the codes, the cover, the limits and
  /// the doctors as they stood on the day.
  final Map<String, List<Map<String, dynamic>>> _settingsHistory = {};

  /// A month that has been generated and is on screen but not yet saved
  /// (rules 13 and 14: it is a preview, and a draft until saved or approved).
  MonthSchedule? preview;

  String languageCode = 'en';
  String themeId = 'clinical_navy';

  /// The engine that builds a month. It runs off the screen's thread so the
  /// screen keeps painting while a big department is built; a test swaps this
  /// for a slow stand-in to prove the frame gets through.
  BackgroundGeneration generation = BackgroundGeneration();
  bool ready = false;

  @override
  List<DepartmentConfig> get departments => List.unmodifiable(_departments);

  String? get activeId => _activeId;

  @override
  DepartmentConfig? get activeDepartment {
    if (_activeId == null) return _departments.isEmpty ? null : _departments.first;
    for (final d in _departments) {
      if (d.id == _activeId) return d;
    }
    return _departments.isEmpty ? null : _departments.first;
  }

  /// The department the screens are showing. Kept as `config` because every
  /// screen already reads it, and it means exactly that: the active one.
  DepartmentConfig? get config => activeDepartment;

  /// Months of the active department, keyed by "yyyy-mm", for the screens that
  /// only ask "is there a month for this one".
  Map<String, MonthSchedule> get months {
    final id = activeDepartment?.id;
    final out = <String, MonthSchedule>{};
    if (id == null) return out;
    _months.forEach((key, value) {
      final parts = key.split('|');
      if (parts.length == 2 && parts[0] == id) out[parts[1]] = value;
    });
    return out;
  }

  static const String _kLedgers = 'ledgers_v1';
  static const String _kSettingsHistory = 'settings_history_v1';

  YearLedger ledgerFor(String departmentId, int year) =>
      _ledgers['$departmentId|$year'] ?? YearLedger(year: year);

  /// Records an approved month in the year. Approval is what makes a month the
  /// department's record, so that is when the year moves.
  Future<void> recordInLedger(
      DepartmentConfig config, MonthSchedule schedule) async {
    final key = '${config.id}|${schedule.year}';
    final current = _ledgers[key] ?? YearLedger(year: schedule.year);
    _ledgers[key] = current.add(config, schedule);
    notifyListeners();
    await _persist();
  }

  static String monthKeyFor(String departmentId, int year, int month) =>
      '$departmentId|$year-${month.toString().padLeft(2, '0')}';

  static String monthKey(int year, int month) =>
      '$year-${month.toString().padLeft(2, '0')}';

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();

    final rawDepartments = prefs.getString(_kDepartments);
    if (rawDepartments != null && rawDepartments.isNotEmpty) {
      try {
        for (final entry in jsonDecode(rawDepartments) as List) {
          _departments.add(
              DepartmentConfig.fromJson((entry as Map).cast<String, dynamic>()));
        }
      } catch (_) {
        _departments.clear();
      }
    } else {
      // Migrate a device that still holds the single department of the first
      // build. It becomes one department in the collection, not a special case.
      final legacy = prefs.getString(_kLegacyConfig);
      if (legacy != null && legacy.isNotEmpty) {
        try {
          _departments.add(
              DepartmentConfig.fromJson(jsonDecode(legacy) as Map<String, dynamic>));
        } catch (_) {
          // an unreadable old config is dropped rather than half-read
        }
      }
    }

    _activeId = prefs.getString(_kActive) ?? _departments.firstOrNull?.id;

    final rawMonths = prefs.getString(_kMonths);
    if (rawMonths != null && rawMonths.isNotEmpty) {
      try {
        final map = jsonDecode(rawMonths) as Map<String, dynamic>;
        map.forEach((k, v) {
          _months[k] = MonthSchedule.fromJson((v as Map).cast<String, dynamic>());
        });
      } catch (_) {
        _months.clear();
      }
    }

    final rawLedgers = prefs.getString(_kLedgers);
    if (rawLedgers != null && rawLedgers.isNotEmpty) {
      try {
        final map = jsonDecode(rawLedgers) as Map<String, dynamic>;
        map.forEach((k, v) {
          _ledgers[k] = YearLedger.fromJson((v as Map).cast<String, dynamic>());
        });
      } catch (_) {
        _ledgers.clear();
      }
    }

    final rawHistory = prefs.getString(_kSettingsHistory);
    if (rawHistory != null && rawHistory.isNotEmpty) {
      try {
        final map = jsonDecode(rawHistory) as Map<String, dynamic>;
        map.forEach((k, v) {
          _settingsHistory[k] = [
            for (final e in (v as List)) (e as Map).cast<String, dynamic>(),
          ];
        });
      } catch (_) {
        _settingsHistory.clear();
      }
    }

    final rawRequests = prefs.getString(_kRequests);
    if (rawRequests != null && rawRequests.isNotEmpty) {
      try {
        for (final entry in jsonDecode(rawRequests) as List) {
          _requests.add(
              RosterRequest.fromJson((entry as Map).cast<String, dynamic>()));
        }
      } catch (_) {
        _requests.clear();
      }
    }

    languageCode = prefs.getString(_kLocale) ?? 'en';
    themeId = prefs.getString(_kTheme) ?? 'clinical_navy';
    // The binary carries the commit it was built from, on the device too.
    await prefs.setString(_kBuild, buildStamp);
    ready = true;
    notifyListeners();
  }

  /// A backup file, read and understood but NOT applied. Reading a backup is
  /// not restoring it: nothing on the device changes until the caller chooses.
  static BackupPreview readBackup(String text) {
    final problems = <String>[];
    Map<String, dynamic>? doc;
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) doc = decoded;
    } catch (_) {
      return const BackupPreview(problems: ['not a backup document']);
    }
    if (doc == null ||
        (!doc.containsKey('departments') &&
            !doc.containsKey('months') &&
            !doc.containsKey('ledgers'))) {
      return const BackupPreview(problems: ['not a resus-rota backup']);
    }
    final departments = <DepartmentConfig>[];
    for (final d in (doc['departments'] as List? ?? const [])) {
      try {
        departments.add(DepartmentConfig.fromJson((d as Map).cast<String, dynamic>()));
      } catch (e) {
        problems.add('a department could not be read: $e');
      }
    }
    final months = <String, MonthSchedule>{};
    final rawMonths = doc['months'];
    if (rawMonths is Map) {
      rawMonths.forEach((k, v) {
        try {
          months[k.toString()] =
              MonthSchedule.fromJson((v as Map).cast<String, dynamic>());
        } catch (e) {
          problems.add('month $k could not be read: $e');
        }
      });
    }
    final ledgers = <String, YearLedger>{};
    final rawLedgers = doc['ledgers'];
    if (rawLedgers is Map) {
      rawLedgers.forEach((k, v) {
        try {
          ledgers[k.toString()] =
              YearLedger.fromJson((v as Map).cast<String, dynamic>());
        } catch (e) {
          problems.add('ledger $k could not be read: $e');
        }
      });
    }
    final requests = <dynamic>[
      ...(doc['requests'] as List? ?? const []),
    ];
    return BackupPreview(
      problems: problems,
      departments: departments,
      months: months,
      ledgers: ledgers,
      requests: requests,
    );
  }

  /// Applies a preview. With `replace` the device's data becomes the file's;
  /// without it the file is ADDED and nothing on the device is taken away. If
  /// that cannot be honoured for a given case this refuses and writes nothing -
  /// a restore that quietly replaces when it was told to add is the worst
  /// failure a backup feature can have.
  /// Applies a preview. With `replace` the device's data becomes the file's;
  /// without it the file is ADDED and nothing on the device is taken away or
  /// overwritten: an entry the device already holds is kept as it is, an entry
  /// it lacks is added. A restore that quietly replaces when it was told to add
  /// is the worst failure a backup feature can have, so the merge never writes
  /// over an existing key - it keeps it - and nothing here can remove one.
  /// Applies a preview. With `replace` the device's data becomes the file's.
  ///
  /// Without it the file is ADDED and the restore refuses rather than replace:
  /// an entry the device lacks is added, an entry the device holds with the
  /// same content is kept silently (restoring the same thing twice is not a
  /// fault), and an entry the device holds with DIFFERENT content refuses the
  /// whole restore and writes nothing. Rule 55: "restoring replaces nothing
  /// until it is chosen" - so the guard fires exactly where a replacement would
  /// happen and nowhere else. Comparison is at the granularity of what lands: a
  /// month by its name, a department by its id, each against its own content.
  Future<void> restoreBackup(BackupPreview preview,
      {required bool replace}) async {
    if (preview.isEmpty) return;
    if (replace) {
      _departments.clear();
      _months.clear();
      _ledgers.clear();
      _requests.clear();
    } else {
      final clashes = <String>[];
      final heldDepartments = {for (final d in _departments) d.id: d};
      for (final d in preview.departments) {
        final held = heldDepartments[d.id];
        if (held != null &&
            _canonical(_contentOf(held)) != _canonical(_contentOf(d))) {
          clashes.add('department ${d.id}');
        }
      }
      for (final entry in preview.months.entries) {
        final held = _months[entry.key];
        if (held != null &&
            _canonical(_contentOf(held)) !=
                _canonical(_contentOf(entry.value))) {
          clashes.add('month ${entry.key}');
        }
      }
      for (final entry in preview.ledgers.entries) {
        final held = _ledgers[entry.key];
        if (held != null &&
            _canonical(held.toJson()) != _canonical(entry.value.toJson())) {
          clashes.add('ledger ${entry.key}');
        }
      }
      if (clashes.isNotEmpty) {
        throw StateError('a restore that adds cannot replace what is already '
            'here: ${clashes.join(', ')}. Use replace, or restore onto a device '
            'that does not carry them.');
      }
    }
    final heldIds = {for (final d in _departments) d.id};
    for (final d in preview.departments) {
      if (heldIds.contains(d.id)) continue; // same content, already held
      _departments.add(d);
      heldIds.add(d.id);
    }
    for (final entry in preview.months.entries) {
      _months.putIfAbsent(entry.key, () => entry.value);
    }
    for (final entry in preview.ledgers.entries) {
      _ledgers.putIfAbsent(entry.key, () => entry.value);
    }
    for (final r in preview.requests) {
      _requests.add(r);
    }
    if (_activeId == null && _departments.isNotEmpty) {
      _activeId = _departments.first.id;
    }
    await _persist();
    notifyListeners();
  }

  /// Two records with the same content are the same record, whatever order
  /// their keys were written in. `jsonEncode` is order-sensitive, so comparing
  /// encoded strings directly called a department that round-tripped through a
  /// file a "clash" with itself - which is what made the restore guard refuse
  /// an add that replaced nothing. Keys are sorted at every level before
  /// encoding; lists keep their order, because a list's order is content.
  String _canonical(Object? value) => jsonEncode(_sorted(value));

  /// What a restore compares: the record's own content, without the bookkeeping
  /// the store mints for itself on every save.
  ///
  /// `revision`, `updatedAt` and `settingsVersion` are written by
  /// [saveDepartment], not by the department: a device that has saved a
  /// department once holds revision 1 with today's timestamp, and the same
  /// department coming back from another device holds whatever it was written
  /// with. Comparing them made the guard refuse the ordinary restore - the same
  /// department, the same settings - and print the message written for a real
  /// clash. A difference in what the department IS still refuses; rule 55 is
  /// untouched, because an allowed restore still replaces nothing.
  Map<String, dynamic> _contentOf(Object record) {
    final json = switch (record) {
      DepartmentConfig d => d.toJson(),
      MonthSchedule m => m.toJson(),
      _ => <String, dynamic>{},
    };
    json.remove('revision');
    json.remove('updatedAt');
    json.remove('settingsVersion');
    return json;
  }

  Object? _sorted(Object? value) {
    if (value is Map) {
      final keys = value.keys.map((k) => k.toString()).toList()..sort();
      return {for (final k in keys) k: _sorted(value[k])};
    }
    if (value is List) return [for (final v in value) _sorted(v)];
    return value;
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kDepartments,
        jsonEncode(_departments.map((d) => d.toJson()).toList()));
    await prefs.setString(
        _kMonths, jsonEncode(_months.map((k, v) => MapEntry(k, v.toJson()))));
    await prefs.setString(
        _kLedgers, jsonEncode(_ledgers.map((k, v) => MapEntry(k, v.toJson()))));
    await prefs.setString(
        _kSettingsHistory, jsonEncode(_settingsHistory));
    await prefs.setString(_kRequests,
        jsonEncode(_requests.map((r) => r.toJson()).toList()));
    if (_activeId != null) await prefs.setString(_kActive, _activeId!);
  }

  /// What a reset is about to delete, as one document, written to a file
  /// before anything is deleted. It carries the raw stored shapes, so it can be
  /// read back by the same fromJson that reads the device.
  ///
  /// The two resets differ in exactly one thing, and the document follows the
  /// same line: clearing rosters keeps the departments (doctors, shift types and
  /// settings) and takes the months and the fairness history; a factory reset
  /// takes the departments and the settings too, and says so in the file.
  Map<String, dynamic> backupDocument({required bool includeDepartments}) {
    final months = <String, dynamic>{};
    _months.forEach((key, value) {
      final parts = key.split('|');
      if (!includeDepartments &&
          activeDepartment != null &&
          parts.isNotEmpty &&
          parts.first != activeDepartment!.id) {
        return;
      }
      months[key] = value.toJson();
    });
    return {
      'app': 'resus-rota',
      'backupVersion': 1,
      'writtenAt': DateTime.now().toIso8601String(),
      'scope': includeDepartments ? 'factory-reset' : 'clear-rosters',
      'deletes': includeDepartments
          ? 'departments, doctors, shift types, settings, months and rosters'
          : 'months and rosters, keeping departments, doctors, shift types '
              'and settings',
      if (includeDepartments) 'departments': [
        for (final d in _departments) d.toJson(),
      ],
      if (includeDepartments) 'settings': {
        'language': languageCode,
        'theme': themeId,
        'activeDepartment': _activeId,
      },
      'months': months,
      'ledgers': {
        for (final entry in _ledgers.entries) entry.key: entry.value.toJson(),
      },
      'requests': [for (final r in _requests) r.toJson()],
    };
  }

  /// How a backup leaves the app. The app uses the platform launcher; a test
  /// swaps in a recorder, so the reset paths can be checked without a device.
  static Future<String?> Function(String filename, String contents)?
      backupWriter;

  /// Writes the backup before a reset and returns where it landed, or null when
  /// it could not be written - in which case nothing may be deleted.
  Future<String?> writeBackup({required bool includeDepartments}) async {
    final doc = backupDocument(includeDepartments: includeDepartments);
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp = '${now.year}${two(now.month)}${two(now.day)}-'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}';
    final name = includeDepartments
        ? 'resus-rota-before-factory-reset-$stamp.json'
        : 'resus-rota-before-clearing-rosters-$stamp.json';
    final body = const JsonEncoder.withIndent('  ').convert(doc);
    final writer = backupWriter ?? deliverBackup;
    return writer(name, body);
  }

  /// Button one: every month and every roster goes, for every department.
  /// Doctors, shift types and settings stay exactly as they are. The months
  /// carry their own approvals, so an approved month goes with the rest - there
  /// is no half-cleared month left behind pointing at a roster that is gone.
  Future<void> clearRosters() async {
    _months.clear();
    _ledgers.clear();
    preview = null;
    notifyListeners();
    await _persist();
  }

  /// Button two: the app back to how it shipped. Departments go - with their
  /// doctors, shift types and settings - and so do the months, the fairness
  /// history, the inbox, the language and the theme.
  Future<void> factoryReset() async {
    _months.clear();
    _ledgers.clear();
    _requests.clear();
    _departments.clear();
    _activeId = null;
    preview = null;
    languageCode = 'en';
    themeId = 'clinical_navy';
    notifyListeners();
    await _persist();
    final prefs = await SharedPreferences.getInstance();
    // The settings are written as their own keys, so clearing the collections
    // is not enough: a reset that leaves the language behind is the exact
    // failure this button must not have.
    await prefs.remove(_kLocale);
    await prefs.remove(_kTheme);
    await prefs.remove(_kActive);
    await prefs.remove(_kLegacyConfig);
  }

  /// The head's inbox: what doctors sent him, kept until he answers it. Nothing
  /// here has touched a month.
  final List<RosterRequest> _requests = [];
  List<RosterRequest> get requests => List.unmodifiable(_requests);
  List<RosterRequest> requestsFor(String departmentId) => _requests
      .where((r) => r.state == RequestState.awaitingHead)
      .toList();

  /// A doctor's message becomes a request in the inbox. The same code twice is
  /// one request, not two.
  Future<RosterRequest> addRequest(RosterRequest request) async {
    final existing = _requests.indexWhere((r) => r.id == request.id);
    if (existing >= 0) return _requests[existing];
    _requests.add(request);
    notifyListeners();
    await _persist();
    return request;
  }

  /// The colleague answers the swap, before the head is asked. Until it is in,
  /// the head has nothing to decide: the two doctors settle it between
  /// themselves, and the head reads both answers before his own.
  Future<RosterRequest?> answerSwap(String id,
      {required bool accepted, required String reason}) async {
    final index = _requests.indexWhere((r) => r.id == id);
    if (index < 0) return null;
    final request = _requests[index];
    if (!request.needsColleague) return request;
    final at = DateTime.now().toIso8601String();
    _requests[index] = accepted
        ? request.copyWith(state: RequestState.awaitingHead, colleagueAt: at)
        : request.copyWith(
            state: RequestState.refusedByColleague,
            colleagueAt: at,
            decisionNote: reason.isEmpty ? null : reason);
    notifyListeners();
    await _persist();
    return _requests[index];
  }

  /// The head's third answer, and not a refusal: the request stays open, the
  /// next move is the doctor's, and the note says what to change. The doctor's
  /// own words stay where he wrote them, in [RosterRequest.reason]; the head's
  /// note is kept beside them, so a request that comes back still shows what he
  /// asked for.
  Future<RosterRequest?> returnRequest(String id, {required String note}) async {
    final index = _requests.indexWhere((r) => r.id == id);
    if (index < 0) return null;
    final request = _requests[index];
    if (!request.canHeadDecide) return request;
    _requests[index] = request.copyWith(
      state: RequestState.returnedForAmendment,
      headAt: DateTime.now().toIso8601String(),
      headId: config?.headSignature ?? '',
      decisionNote: note.isEmpty ? null : note,
    );
    notifyListeners();
    await _persist();
    return _requests[index];
  }

  /// Applies an accepted swap to the month, through the validator. Returns null
  /// when it was applied, or the rule numbers that refuse it.
  Future<List<String>?> _applySwap(RosterRequest request) async {
    final department = config;
    if (department == null) return const ['no department'];
    final parts = request.month.split('-');
    if (parts.length != 2) return const ['the request names no month'];
    final year = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    if (year == null || month == null) return const ['the request names no month'];
    final standing = monthForDepartment(department.id, year, month);
    if (standing == null) return const ['that month is not on this device'];
    if (standing.isApproved) return const ['that month is approved and locked'];

    final days = <String, List<Slot>>{
      for (final e in standing.days.entries)
        e.key: [for (final slot in e.value) slot.copy()],
    };
    final gives = request.legs.isNotEmpty ? request.legs.first.dates : const <String>[];
    final wants = request.legs.length > 1 ? request.legs[1].dates : const <String>[];
    String? codeGiven;
    for (final key in gives) {
      for (final slot in days[key] ?? const <Slot>[]) {
        if (slot.doctorId == request.byDoctorId) {
          codeGiven = slot.code;
          slot.doctorId = null;
        }
      }
    }
    for (final key in wants) {
      final slots = days[key] ?? const <Slot>[];
      // He takes the same code he gave up, on the day he asked for, if it is
      // open; otherwise the first open post of that day.
      Slot? target;
      for (final slot in slots) {
        if (slot.doctorId == null && slot.code == codeGiven) target = slot;
      }
      for (final slot in slots) {
        if (target == null && slot.doctorId == null) target = slot;
      }
      if (target == null) return ['there is no open post on $key to take'];
      target.doctorId = request.byDoctorId;
    }
    final candidate = standing.copyWith(
      days: days,
      revision: standing.revision + 1,
      state: MonthState.draft,
      updatedAt: DateTime.now().toIso8601String(),
    );
    final verdict = Validator(department).run(candidate);
    if (verdict.hardFailures.isNotEmpty) {
      return [
        for (final rule in verdict.hardFailures.take(4))
          'rule ${rule.rule}: ${rule.breaches.first.detail}'
      ];
    }
    await saveMonth(department.id, candidate);
    return null;
  }

  /// The head answers. An accepted leave adds the days to the doctor's own
  /// record, because leave is his, not the table's; the month itself is rebuilt
  /// by the head so the change goes through the same rules as any other.
  Future<LeaveAnswer?> answerRequest(String id,
      {required bool accepted, required String reason}) async {
    final index = _requests.indexWhere((r) => r.id == id);
    if (index < 0) return null;
    final request = _requests[index];
    // A swap still with the other doctor is not the head's to decide: the two
    // doctors answer each other first, and he reads both answers before his own.
    if (!request.canHeadDecide) return null;
    final head = config?.headSignature ?? '';
    final at = DateTime.now().toIso8601String();
    _requests[index] = accepted
        ? request.copyWith(
            state: RequestState.approved,
            headAt: at,
            headId: head,
            reason: reason)
        : request.copyWith(
            state: RequestState.refusedByHead,
            headAt: at,
            headId: head,
            reason: reason);
    // An accepted swap is applied, not left to the head's hands: the two days
    // move through the same rule check as any hand edit, and a swap that breaks
    // a hard rule is refused with the rule named.
    if (accepted && request.kind == RequestKind.swap) {
      final applied = await _applySwap(request);
      if (applied != null) {
        _requests[index] = _requests[index].copyWith(
          state: RequestState.failedRules,
          headAt: at,
          headId: head,
          reason: reason,
          ruleFailures: applied,
        );
        notifyListeners();
        await _persist();
        return null;
      }
    }
    LeaveAnswer? leaveAnswer;
    if (accepted && request.kind == RequestKind.leave) {
      final doctor = config?.doctorById(request.byDoctorId);
      final from = request.targetFrom;
      final to = request.targetTo ?? request.targetFrom;
      if (doctor != null && from != null && to != null) {
        // 26 Dec 2026, at his word: a leave added retrospectively is the days he
        // was away, and the past is exactly the part of it that matters. The
        // days used to be cut at today - a leave entered today that began
        // yesterday became one day - which left the month showing him working a
        // day he was not there. Every day of the accepted range is taken; the
        // cell the month draws for a past day is the design lane's shaded leave
        // cell.
        final whole = <String>[];
        for (var d = parseDateKey(from);
            !d.isAfter(parseDateKey(to));
            d = d.add(const Duration(days: 1))) {
          whole.add(dateKey(d));
        }
        // The whole accepted range is taken, retrospective or not: that is his
        // word of 26 Dec, and the month shows the leave rather than cutting it
        // at today.
        final movable = whole;
        const past = 0;
        var months = const <LeaveMonth>[];
        if (movable.isNotEmpty) {
          final dates = <String>{...doctor.unavailableDates, ...movable};
          final current = config!;
          final updated = current.copyWith(doctors: [
            for (final doc in current.doctors)
              if (doc.id == doctor.id)
                doc.copyWith(
                  leave: [
                    ...doc.leave,
                    LeaveRange(
                        from: movable.first, to: movable.last, type: 'annual'),
                  ],
                  unavailableDates: dates.toList()..sort(),
                )
              else
                doc,
          ]);
          await saveDepartment(updated);
          // The leave is the doctor's now, and the table follows it without
          // anyone typing the days in.
          months = await _enterLeaveInMonths(doctor.id, movable);
        }
        leaveAnswer = LeaveAnswer(
            moved: movable.length,
            past: past,
            from: from,
            to: to,
            months: months);
      }
    }
    notifyListeners();
    await _persist();
    return leaveAnswer;
  }

  /// The accepted leave enters the table by itself: every month the range
  /// touches that is still the head's to rebuild is rebuilt with the same
  /// engine his own button calls, so the days come out of the same rules as
  /// any other change.
  ///
  /// A month already approved, or one sent to the doctors, is a record and is
  /// not touched; a month carrying hand edits is the head's own work and
  /// rebuilding it would throw that away without asking. Each of those comes
  /// back named, so the answer says what happened instead of calling it done.
  Future<List<LeaveMonth>> _enterLeaveInMonths(
      String doctorId, List<String> dates) async {
    final department = config;
    if (department == null) return const [];
    final now = DateTime.now();
    final today = dateKey(DateTime(now.year, now.month, now.day));
    final keys = <String>{for (final day in dates) day.substring(0, 7)};
    final sorted = keys.toList()..sort();
    final out = <LeaveMonth>[];
    for (final key in sorted) {
      final parts = key.split('-');
      final year = int.tryParse(parts.first);
      final month = parts.length > 1 ? int.tryParse(parts[1]) : null;
      if (year == null || month == null) continue;
      // A month that has already ended is the record of what was worked, not a
      // table to rebuild: the leave is on the doctor, and the sheet prints it in
      // the leave block, but nobody's finished month is rewritten here.
      if (dateKey(DateTime(year, month + 1, 0)).compareTo(today) < 0) {
        out.add(LeaveMonth(year, month, LeaveMonthState.pastMonth));
        continue;
      }
      final standing = monthForDepartment(department.id, year, month);
      if (standing == null || standing.days.isEmpty) {
        out.add(LeaveMonth(year, month, LeaveMonthState.notBuilt));
        continue;
      }
      if (standing.isApproved) {
        out.add(LeaveMonth(year, month, LeaveMonthState.approved));
        continue;
      }
      if (standing.state == MonthState.inReview) {
        out.add(LeaveMonth(year, month, LeaveMonthState.inReview));
        continue;
      }
      if (standing.audit.isNotEmpty) {
        out.add(LeaveMonth(year, month, LeaveMonthState.keptEdits));
        continue;
      }
      final built = await generateMonth(year: year, month: month);
      if (!built.ok) {
        out.add(LeaveMonth(year, month, LeaveMonthState.failed,
            failureKey: built.blockedKey ?? built.errorKey));
        continue;
      }
      // The engine is asked to build around the leave; whatever it still puts
      // him on is cleared here, because a day the head approved as leave cannot
      // carry his shift (rule 25) and the app would otherwise report itself.
      final settled = await _clearLeaveDays(
          department.id, year, month, doctorId, dates);
      out.add(LeaveMonth(year, month, LeaveMonthState.rebuilt,
          openPosts: _openPosts(settled ?? built.schedule!)));
    }
    return out;
  }

  /// Takes the doctor off the leave days in a stored month, and returns the
  /// month as it now stands. Only his own posts are cleared: the rest of the
  /// table is the head's, and this is not a place to move anyone else.
  Future<MonthSchedule?> _clearLeaveDays(String departmentId, int year,
      int month, String doctorId, List<String> dates) async {
    final schedule = monthForDepartment(departmentId, year, month);
    if (schedule == null) return null;
    final prefix = '$year-${month.toString().padLeft(2, '0')}-';
    final now = DateTime.now();
    final today = dateKey(DateTime(now.year, now.month, now.day));
    // A day that has already been worked keeps whoever worked it (rule 27): the
    // leave still shows on the sheet, but the roster is not rewritten behind
    // the people who were there.
    final wanted = <String>{
      for (final day in dates)
        if (day.startsWith(prefix) && day.compareTo(today) >= 0) day
    };
    if (wanted.isEmpty) return schedule;
    var changed = false;
    final days = <String, List<Slot>>{};
    for (final entry in schedule.days.entries) {
      final slots = [for (final slot in entry.value) slot.copy()];
      if (wanted.contains(entry.key)) {
        for (final slot in slots) {
          if (slot.doctorId == doctorId) {
            slot.doctorId = null;
            changed = true;
          }
        }
      }
      days[entry.key] = slots;
    }
    if (!changed) return schedule;
    final updated = schedule.copyWith(
        days: days, updatedAt: DateTime.now().toIso8601String());
    await saveMonth(departmentId, updated);
    return updated;
  }

  /// Posts a rebuilt month could not fill. A leave that costs the table a
  /// shift is the head's to decide about, so the count travels with the answer.
  static int _openPosts(MonthSchedule schedule) {
    var open = 0;
    for (final slots in schedule.days.values) {
      for (final slot in slots) {
        if (slot.doctorId == null) open++;
      }
    }
    return open;
  }

  /// True when two configs differ in anything a month is judged by. The
  /// revision and the timestamp are excluded on purpose: they move on every
  /// save and would make every save look like a new settings version.
  static bool _settingsDiffer(DepartmentConfig a, DepartmentConfig b) {
    Map<String, dynamic> bare(DepartmentConfig c) {
      final j = c.toJson();
      j.remove('revision');
      j.remove('updatedAt');
      j.remove('settingsVersion');
      return j;
    }

    return jsonEncode(bare(a)) != jsonEncode(bare(b));
  }

  /// The settings versions of a department, oldest first (rule 66). Each entry
  /// is {version, at, settings}, and the settings are the full config as it
  /// stood, so a month can be read against the numbers that produced it.
  List<Map<String, dynamic>> settingsHistoryFor(String departmentId) =>
      List.unmodifiable(_settingsHistory[departmentId] ?? const []);

  /// The settings as they stood at a given version, or null when that version
  /// is not held any more.
  Map<String, dynamic>? settingsAt(String departmentId, int version) {
    for (final entry in _settingsHistory[departmentId] ?? const []) {
      if ((entry['version'] as num?)?.toInt() == version) {
        return (entry['settings'] as Map?)?.cast<String, dynamic>();
      }
    }
    return null;
  }

  Future<void> saveDepartment(DepartmentConfig department) async {
    final index0 = _departments.indexWhere((d) => d.id == department.id);
    final before = index0 >= 0 ? _departments[index0] : null;

    // Rule 66: a save that changes the settings is a new version. A save that
    // changes only the revision or the timestamp is not, or every save would
    // mint a version and the history would say nothing.
    final changed = before == null || _settingsDiffer(before, department);
    final version = changed
        ? (before?.settingsVersion ?? 0) + 1
        : (before?.settingsVersion ?? 1);

    final saved = department.copyWith(
      revision: department.revision + 1,
      updatedAt: DateTime.now().toIso8601String(),
      settingsVersion: version,
    );
    if (changed) {
      final history = _settingsHistory.putIfAbsent(saved.id, () => []);
      history.add({
        'version': version,
        'at': saved.updatedAt,
        'settings': saved.toJson(),
      });
      // Fifty versions is more than any department needs to answer "what were
      // the settings in March", and it keeps the device file bounded.
      while (history.length > 50) {
        history.removeAt(0);
      }
    }
    final index = _departments.indexWhere((d) => d.id == saved.id);
    final previous = index >= 0 ? _departments[index] : null;
    if (index >= 0) {
      _departments[index] = saved;
    } else {
      _departments.add(saved);
    }
    _activeId = saved.id;
    // A doctor who is no longer in the department keeps his cells in every
    // month of it, signed or not: a day he worked is a fact about that month,
    // and the card names him as no longer in the department rather than the
    // month pretending nobody worked it.
    _pruneRemovedDoctors(saved, previous);
    notifyListeners();
    await _persist();
  }

  /// Names the doctors the department no longer has, in every month of it, and
  /// changes no cell. The cells stay because they are the record of what
  /// happened; the name is kept so the grid can draw his row and mark it, and
  /// so a month never reports a day he worked as uncovered.
  void _pruneRemovedDoctors(DepartmentConfig department,
      DepartmentConfig? previous) {
    final ids = {for (final d in department.doctors) d.id};
    for (final entry in _months.entries.toList()) {
      if (!entry.key.startsWith('${department.id}|')) continue;
      final schedule = entry.value;
      if (schedule.state == MonthState.approved) {
        // A signed month keeps his entries: it is a record, and dropping them
        // would falsify it. His name is kept with them so the grid can draw his
        // row and mark it, instead of counting a person it cannot show.
        final gone = <String, String>{};
        for (final day in schedule.days.values) {
          for (final slot in day) {
            final id = slot.doctorId;
            if (id == null || ids.contains(id)) continue;
            gone[id] = previous?.doctorById(id)?.name ??
                schedule.departedNames[id] ??
                id;
          }
        }
        if (gone.isNotEmpty) {
          _months[entry.key] = schedule.copyWith(
              departedNames: {...schedule.departedNames, ...gone});
        }
        continue;
      }
      // A draft keeps his cells too. Erasing a slot because the doctor left
      // the department turns a day he actually worked into an empty post and
      // then recounts it as uncovered - the month stops being a record of what
      // happened and starts being a guess about who is still employed. His name
      // is kept with the cells so the grid can draw his row and mark it.
      //
      // Rule 72, in the words the generator uses (generator.dart:152): a doctor
      // whose contract ended BEFORE this month began is not shown in it at all,
      // because he cannot have worked a month that starts after he left. The
      // date is Doctor.leftDate, the field the engine reads, so the store and
      // the engine cannot disagree about who was here. In the month he left he
      // is still named: he worked part of it, and that part is a fact.
      final firstDay = dateKey(DateTime(schedule.year, schedule.month, 1));
      final gone = <String, String>{};
      for (final day in schedule.days.values) {
        for (final slot in day) {
          final id = slot.doctorId;
          if (id == null || ids.contains(id)) continue;
          final left = previous?.doctorById(id)?.leftDate;
          if (left != null && left.isNotEmpty && left.compareTo(firstDay) < 0) {
            continue;
          }
          gone[id] = previous?.doctorById(id)?.name ??
              schedule.departedNames[id] ??
              id;
        }
      }
      if (gone.isEmpty) continue;
      _months[entry.key] = schedule.copyWith(
          departedNames: {...schedule.departedNames, ...gone});
    }
  }

  /// The name every screen already calls.
  Future<void> saveConfig(DepartmentConfig next) => saveDepartment(next);

  Future<void> setActiveDepartment(String id) async {
    if (_departments.any((d) => d.id == id)) {
      _activeId = id;
      notifyListeners();
      await _persist();
    }
  }

  MonthSchedule? previewForDepartment(String departmentId, int year, int month) {
    final p = preview;
    if (p == null || p.year != year || p.month != month) return null;
    if (activeDepartment?.id != departmentId) return null;
    return p;
  }

  MonthSchedule? previewFor(int year, int month) {
    final id = activeDepartment?.id;
    if (id == null) return null;
    return previewForDepartment(id, year, month);
  }

  @override
  void setPreview(MonthSchedule schedule) {
    preview = schedule;
    notifyListeners();
  }

  @override
  void clearPreview() {
    preview = null;
    notifyListeners();
  }

  /// Saving keeps the month editable (rule 13).
  @override
  Future<void> saveMonth(String departmentId, MonthSchedule schedule) async {
    final key = monthKeyFor(departmentId, schedule.year, schedule.month);
    final existing = _months[key];
    if (existing != null && existing.isApproved) return;
    _months[key] = schedule.copyWith(
      state: MonthState.saved,
      updatedAt: DateTime.now().toIso8601String(),
    );
    notifyListeners();
    await _persist();
  }

  Future<void> saveMonthForActive(MonthSchedule schedule) async {
    final id = activeDepartment?.id;
    if (id == null) return;
    await saveMonth(id, schedule);
  }

  /// Sends a month to the doctors for review.
  ///
  /// This writes the record the doctor side will read - the same `MonthReview`,
  /// with the same keys - and moves the month. The recipients are every doctor
  /// who has a number in this month, and their names are written now, because a
  /// notice names people as they were when it went out: a doctor renamed or
  /// departed later keeps the name he was sent under.
  ///
  /// Nothing is sent anywhere. The app has no channel that could reach a doctor:
  /// this writes to storage and stops. A month sent here cannot be answered
  /// until the doctor side exists, and the panel says so plainly rather than
  /// pretending a window is running for nobody.
  ///
  /// Returns null when it sent, or the key of the reason it refused.
  Future<String?> sendMonthForReview(String departmentId, MonthSchedule month,
      {String? at}) async {
    DepartmentConfig? department;
    for (final d in _departments) {
      if (d.id == departmentId) department = d;
    }
    if (department == null) return 'needHead';
    final key = monthKeyFor(departmentId, month.year, month.month);
    final existing = _months[key] ?? month;
    if (existing.state == MonthState.approved) return 'sendRefusedApproved';
    final open = existing.review;
    if (open != null && open.status == MonthStatus.inReview) {
      return 'sendRefusedAlreadySent';
    }
    final head = department.headSignature;
    if (head.isEmpty) return 'needHead';
    // A doctor has a number in this month when the month's own terms give him
    // one, or when his standing number is above zero. A doctor with no number is
    // not asked to answer for a month he is not in.
    final to = <String>[];
    for (final doctor in department.doctors) {
      final number = existing.terms.numberFor(doctor.id) ?? doctor.targetShifts;
      if (number > 0) to.add(doctor.id);
    }
    if (to.isEmpty) return 'sendRefusedNoDoctors';
    final sentAt = at ?? DateTime.now().toIso8601String();
    final review = (existing.review ?? const MonthReview(revision: 0))
        .sendForReview(
      headId: head,
      at: sentAt,
      hours: department.reviewHours,
      to: to,
      names: {
        for (final id in to) id: department.doctorById(id)?.name ?? id,
      },
    );
    _months[key] = existing.copyWith(
      state: MonthState.inReview,
      review: review,
      revision: existing.revision + 1,
      updatedAt: sentAt,
    );
    notifyListeners();
    await _persist();
    return null;
  }

  Future<String?> sendActiveForReview(MonthSchedule month, {String? at}) async {
    final id = activeDepartment?.id;
    if (id == null) return 'needHead';
    return sendMonthForReview(id, month, at: at);
  }

  /// Approval makes the month official and locks it (rule 13), but only after
  /// the rules are checked again, and only under the department's own head
  /// identity: an approval never names a doctor who did not approve.
  @override
  Future<ApprovalOutcome> approveMonth(
      String departmentId, MonthSchedule schedule,
      {String overrideReason = ''}) async {
    DepartmentConfig? department;
    for (final d in _departments) {
      if (d.id == departmentId) department = d;
    }
    final signature = department?.headSignature ?? '';
    if (signature.isEmpty) return const ApprovalOutcome.needsHead();

    // The independent validator decides, not the generator's own report; the
    // report's own short days and reported ceilings are warnings too, because
    // they are on the screen the head approves from.
    final verdict = Validator(department!).run(schedule);
    final warnings = <ApprovalWarning>[];
    for (final rule in [
      ...verdict.hardFailures,
      ...verdict.soft.where((r) => r.breaches.isNotEmpty),
    ]) {
      for (final breach in rule.breaches) {
        warnings.add(ApprovalWarning(breach.detail,
            rule: rule.rule,
            doctor: breach.doctor,
            date: breach.date,
            key: breach.key,
            args: breach.args));
      }
    }
    final breaches = BreachReport.of(department, schedule);
    for (final post in breaches.unfilledPosts) {
      warnings.add(ApprovalWarning(
          '${post.date} ${post.code} has no doctor',
          key: 'coverShort',
          args: {
            'n': '${post.count}',
            'code': post.code,
            'date': post.date,
            'placed': '0',
            'want': '${post.count}',
          }));
    }
    // Rule 23 is already in the list above, from the validator, one line per
    // doctor. Adding the same doctor again from the month's own report put the
    // whole list in twice, so a doctor the validator named is not named here.
    final alreadyNumbered = <String>{
      for (final w in warnings)
        if (w.rule == 23 && w.doctor != null) w.doctor!,
    };
    for (final gap in breaches.numberGaps) {
      final name = department.doctorById(gap.doctorId)?.name ?? gap.doctorId;
      if (alreadyNumbered.contains(name)) continue;
      // The doctor and the rule travel with the line: a warning that names
      // neither is a fragment the head cannot check against the list above.
      warnings.add(ApprovalWarning(
          '${gap.actual} shifts against a number of ${gap.target}',
          rule: 23,
          doctor: name,
          key: 'numberOff',
          args: {'got': '${gap.actual}', 'target': '${gap.target}'}));
    }
    // A reported ceiling the validator already named is not added again: the
    // same breach twice is what put unnamed fragments under a named list.
    final namedDoctors = <String>{
      for (final w in warnings)
        if (w.doctor != null) w.doctor!,
    };
    for (final note in schedule.report.notes) {
      if (note.code != 'overCeiling') continue;
      final doctor = '${note.params['doctor']}';
      if (namedDoctors.contains(doctor)) continue;
      warnings.add(ApprovalWarning(
          '$doctor ${note.params['measure']} ${note.params['value']} over a ceiling of ${note.params['cap']}',
          doctor: doctor,
          key: 'ceiling',
          args: {
            'measure': '${note.params['measure']}',
            'value': '${note.params['value']}',
            'cap': '${note.params['cap']}',
          }));
    }

    // The same warning twice is one warning: the head accepted what the list
    // named, and a count larger than the distinct lines overstates what he
    // accepted. The list and the count come from the same deduplicated set.
    final seen = <String>{};
    warnings.removeWhere((w) => !seen.add(
        '${w.rule}|${w.doctor}|${w.date}|${w.key}|${w.detail}'));

    final reason = overrideReason.trim();
    if (warnings.isNotEmpty && reason.isEmpty) {
      return ApprovalOutcome.refused(warnings);
    }
    // The head may go ahead anyway, with a reason. That is one decision, so it
    // is recorded as one override - never one per breach, which would count ten
    // overrides for a month nobody touched by hand. What he was shown is in the
    // record with it.
    final overrides = <OverrideRecord>[];
    if (warnings.isNotEmpty) {
      final rules = <int>{for (final w in warnings) if (w.rule != null) w.rule!};
      overrides.add(OverrideRecord(
        at: DateTime.now().toIso8601String(),
        by: signature,
        rule: rules.isEmpty ? 0 : rules.reduce((a, b) => a < b ? a : b),
        doctorId: null,
        date: null,
        detail: '${warnings.length} warnings accepted on approval: '
            '${warnings.map((w) => '${w.doctor == null ? '' : '${w.doctor}: '}${w.detail}').join('; ')}',
        // The same lines as parts, so the screen can say them in the app's own
        // words instead of showing the engine's field names.
        lines: [
          for (final w in warnings)
            {
              if (w.rule != null) 'rule': w.rule,
              if (w.doctor != null) 'doctor': w.doctor,
              if (w.date != null) 'date': w.date,
              if (w.key != null) 'key': w.key,
              if (w.args.isNotEmpty) 'args': w.args,
              'detail': w.detail,
            },
        ],
        reason: reason,
        action: 'approve',
      ));
    }
    final key = monthKeyFor(departmentId, schedule.year, schedule.month);
    _months[key] = schedule.copyWith(
      state: MonthState.approved,
      approvedBy: signature,
      approvedAt: DateTime.now().toIso8601String(),
      updatedAt: DateTime.now().toIso8601String(),
      revision: schedule.revision + 1,
      exportSuperseded: schedule.exportCount > 0,
      overrides: [...schedule.overrides, ...overrides],
    );
    if (preview != null &&
        preview!.year == schedule.year &&
        preview!.month == schedule.month) {
      preview = null;
    }
    notifyListeners();
    await _persist();
    await recordInLedger(department, _months[key]!);
    return const ApprovalOutcome.approved();
  }

  Future<ApprovalOutcome> approveActive(MonthSchedule schedule,
      {String overrideReason = ''}) async {
    final id = activeDepartment?.id;
    if (id == null) return const ApprovalOutcome.needsHead();
    return approveMonth(id, schedule, overrideReason: overrideReason);
  }

  /// Reverting an approval is a decision, not a deletion (rule 13).
  @override
  Future<void> revertToDraft(String departmentId, MonthSchedule schedule) async {
    final key = monthKeyFor(departmentId, schedule.year, schedule.month);
    _months[key] = MonthSchedule(
      year: schedule.year,
      month: schedule.month,
      days: schedule.days,
      report: schedule.report,
      state: MonthState.draft,
      approvedBy: null,
      approvedAt: null,
      // Every edit is a new revision: the number on screen moves with it.
      revision: schedule.revision + 1,
      exportCount: schedule.exportCount,
      exportSuperseded: schedule.exportCount > 0,
      updatedAt: DateTime.now().toIso8601String(),
      terms: schedule.terms,
      seed: schedule.seed,
    );
    notifyListeners();
    await _persist();
  }

  Future<void> revertActive(MonthSchedule schedule) async {
    final id = activeDepartment?.id;
    if (id == null) return;
    await revertToDraft(id, schedule);
  }

  /// Rule 57: a cell is changed by hand and the check decides. The change is
  /// applied, the hard rules are re-run, and the attempt is logged either way.
  /// An approved month is locked: it has to go back to draft first (rule 13).
  Future<String?> editSlot({
    required MonthSchedule schedule,
    required String date,
    required int slotIndex,
    required String? newDoctorId,
    required String by,
    String? newCode,
  }) async {
    final department = activeDepartment;
    if (department == null) return 'no department';
    if (schedule.isApproved) return 'approved months are locked';

    // A day already worked does not move, for anyone, including the head: the
    // sheet may be printed and the doctors may have worked it (rules 27, 57).
    final today = DateTime.now();
    final day = parseDateKey(date);
    if (day.isBefore(DateTime(today.year, today.month, today.day))) {
      return 'past day: $date has been worked and may already be printed, so it '
          'does not move';
    }

    final slots = schedule.days[date];
    if (slots == null || slotIndex >= slots.length) return 'no such cell';
    var slot = slots[slotIndex];
    final from = slot.doctorId;
    final fromCode = slot.code;
    // The hand may change what the cell is as well as who is in it, and the
    // code it sets is any of the department's codes. A code that costs this
    // doctor is accepted and named by the check below, never refused here:
    // the settings decide what the generator may do, the hand what the head
    // does.
    if (newCode != null && newCode != slot.code) {
      slot = slot.withCode(newCode);
      slots[slotIndex] = slot;
    }
    slot.doctorId = newDoctorId;

    // The independent validator, not the generator's own report. The line
    // returned to the sheet is the one about this edit - this day, this
    // doctor - so the head reads the consequence of the tap he just made
    // rather than an unrelated breach that happens to be first in the list.
    final failures = Validator(department).run(schedule).hardFailures;
    final editedName =
        newDoctorId == null ? null : department.doctorById(newDoctorId)?.name;
    String? own;
    for (final failure in failures) {
      for (final b in failure.breaches) {
        if (b.date != date) continue;
        if (editedName != null && b.doctor != null && b.doctor != editedName) {
          continue;
        }
        own ??= 'rule ${failure.rule}: ${b.detail}';
        break;
      }
      if (own != null) break;
    }
    var breach = own ??
        (failures.isEmpty
            ? null
            : 'rule ${failures.first.rule}: ${failures.first.breaches.first.detail}');

    // Two shifts on one day for the same doctor is never silent: the gap is
    // measured here, because one tap can create it.
    if (newDoctorId != null) {
      final mine = slots.where((s) => s.doctorId == newDoctorId).toList();
      if (mine.length > 1) {
        final shifts = department.shiftCodes;
        ShiftCode shiftOf(String code) => shifts.firstWhere((x) => x.code == code,
            orElse: () => const ShiftCode(code: '?', startMin: 0, endMin: 0));
        for (final a in mine) {
          for (final b in mine) {
            if (a.code == b.code) continue;
            var gap = shiftOf(b.code).startMin - shiftOf(a.code).endMin;
            if (gap < 0) gap += 24 * 60;
            if (gap < department.rules.minRestHours * 60) {
              breach = (breach == null ? '' : '$breach; ') +
                  'two shifts on $date for one doctor: ${a.code} then '
                  '${b.code} leaves ${gap ~/ 60}h ${gap % 60}m, under '
                  '${department.rules.minRestHours}h';
            }
          }
        }
      }
    }

    final entry = AuditEntry(
      at: DateTime.now().toIso8601String(),
      by: by,
      date: date,
      code: slot.code,
      fromCode: fromCode == slot.code ? null : fromCode,
      fromDoctorId: from,
      toDoctorId: newDoctorId,
      breach: breach,
    );
    final updated = MonthSchedule(
      year: schedule.year,
      month: schedule.month,
      days: schedule.days,
      report: schedule.report,
      state: schedule.state,
      approvedBy: schedule.approvedBy,
      approvedAt: schedule.approvedAt,
      // Every edit is a new revision: the number on screen moves with it.
      revision: schedule.revision + 1,
      exportCount: schedule.exportCount,
      exportSuperseded: schedule.exportSuperseded,
      updatedAt: DateTime.now().toIso8601String(),
      seed: schedule.seed,
      terms: schedule.terms,
      audit: [...schedule.audit, entry],
    );
    await saveMonth(department.id, updated);
    return breach;
  }

  /// Records that a file was written from this month.
  @override
  Future<void> markExported(String departmentId, MonthSchedule schedule) async {
    final key = monthKeyFor(departmentId, schedule.year, schedule.month);
    final current = _months[key] ?? schedule;
    _months[key] = current.copyWith(exportCount: current.exportCount + 1);
    notifyListeners();
    await _persist();
  }

  Future<void> markExportedActive(MonthSchedule schedule) async {
    final id = activeDepartment?.id;
    if (id == null) return;
    await markExported(id, schedule);
  }

  /// Every month this department has, oldest first. A doctor's invitation is
  /// built from the newest one.
  @override
  List<MonthSchedule> monthsFor(String departmentId) {
    final list = _months.entries
        .where((e) => e.key.startsWith('$departmentId|'))
        .map((e) => e.value)
        .toList()
      ..sort((a, b) => a.year == b.year
          ? a.month.compareTo(b.month)
          : a.year.compareTo(b.year));
    return list;
  }

  MonthSchedule? monthForDepartment(String departmentId, int year, int month) =>
      _months[monthKeyFor(departmentId, year, month)];

  MonthSchedule? monthFor(int year, int month) {
    final id = activeDepartment?.id;
    if (id == null) return null;
    return monthForDepartment(id, year, month);
  }

  /// The example departments that ship with the app, used until a hospital sets
  /// up its own. They are data, not code.
  Future<void> loadExample(
      {String asset = 'assets/fixtures/example_department.json'}) async {
    final raw = await rootBundle.loadString(asset);
    final loaded =
        DepartmentConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    // A shipped example is a new department on this device, never an overwrite.
    final copy = loaded.copyWith();
    await saveDepartment(DepartmentConfig(
      id: '${copy.id}-${DateTime.now().millisecondsSinceEpoch}',
      owner: copy.owner,
      name: copy.name,
      hospital: copy.hospital,
      coverage: copy.coverage,
      shiftCodes: copy.shiftCodes,
      rules: copy.rules,
      doctors: copy.doctors,
      weekendDays: copy.weekendDays,
      logoDataUri: copy.logoDataUri,
      logoPosition: copy.logoPosition,
    ));
  }

  /// Why the month cannot be built, as one l10n key, or null when it can.
  ///
  /// Three things stop a build and nothing else: no active department, a
  /// department with no doctors, and a month whose coverage asks for no post at
  /// all. Everything the engine can answer with a month stays a note on that
  /// month - an unfilled post, a rule warning, a department with no head name,
  /// a prorated target - because a note is told to the head and a wall refuses
  /// him without telling him why.
  String? generationBlockerKey({int? year, int? month}) {
    final department = activeDepartment;
    if (department == null) return 'generateBlockedNoDepartment';
    if (department.doctors.isEmpty) return 'generateBlockedNoDoctors';
    final now = DateTime.now();
    final y = year ?? now.year;
    final m = month ?? now.month;
    final days = DateTime(y, m + 1, 0).day;
    var posts = 0;
    for (var day = 1; day <= days; day++) {
      posts += department.postsFor(DateTime(y, m, day)).length;
    }
    if (posts == 0) return 'generateBlockedNoCover';
    return null;
  }

  /// Builds a month with the app's own engine and puts it on screen.
  ///
  /// Rule 14: the month is a preview the moment it exists. Rule 13: saving keeps
  /// it editable. The device solver in ui/generate.dart is a separate route and
  /// is not touched here - this calls the pure engine the tests use, so the
  /// button works with no WebView, no server and no network.
  /// How long a waking engine asked the caller to wait, in seconds. The body
  /// says `retryAfterSeconds`; anything else, or an unreasonable ask, waits
  /// five. A cold start is seconds, not minutes.
  static int wakingSeconds(String message) {
    final match =
        RegExp(r'"retryAfterSeconds"\s*:\s*(\d+)').firstMatch(message);
    final asked = match == null ? null : int.tryParse(match.group(1)!);
    if (asked == null || asked <= 0 || asked > 30) return 5;
    return asked;
  }

  Future<MonthGeneration> generateMonth({int? year, int? month}) async {
    final blocked = generationBlockerKey(year: year, month: month);
    if (blocked != null) return MonthGeneration(blockedKey: blocked);
    final active = activeDepartment!;
    final now = DateTime.now();
    final y = year ?? now.year;
    final m = month ?? now.month;
    try {
      final previous = m == 1 ? monthFor(y - 1, 12) : monthFor(y, m - 1);
      final standing = monthFor(y, m);
      // Rule 18: a month's numbers belong to that month. A number set on the
      // month itself is what this build is handed, and the department's own row
      // is left exactly as it is - which is why changing one month cannot move
      // the next one.
      final monthNumbers = standing?.terms.numbers ?? const <String, int>{};
      final department = monthNumbers.isEmpty
          ? active
          : active.copyWith(doctors: [
              for (final doctor in active.doctors)
                monthNumbers[doctor.id] == null
                    ? doctor
                    : doctor.copyWith(
                        targetShifts: monthNumbers[doctor.id]!),
            ]);
      // Rule 27: a month rebuilt while it is running keeps the days that have
      // already passed, exactly as the other two routes do.
      final freeze = standing != null && now.year == y && now.month == m
          ? DateTime(now.year, now.month, now.day)
          : null;
      // The button takes the same route every other build takes: the server
      // when the department has one, and the app's own engine only when the
      // server does not answer. It used to go straight to the page's engine,
      // and on the web that engine runs on the screen's own thread - which is
      // the freeze the head reported, seconds with a button that cannot say
      // anything, while a server that solves off the page sat one call away.
      MonthSchedule? schedule;
      if (AppConfig.hasServer) {
        // The engine sleeps between months. The first call after a quiet spell
        // answers 503 with `{"status":"waking","retryAfterSeconds":5}`, and
        // asking once and giving up put the month straight onto the page's own
        // thread - the freeze - while the engine was waking for the very next
        // call. Measured on the served site: 8927ms of a frozen page on a
        // press whose first answer was that 503. Three tries cover a cold
        // start; after them the page's engine still gets the month.
        for (var attempt = 1; attempt <= 3 && schedule == null; attempt++) {
          try {
            schedule =
                await RemoteEngine(Uri.parse(AppConfig.engineUrl)).generate(
              department,
              y,
              m,
              existing: standing,
              previousMonth: previous,
              frozenUntil: freeze,
              ledger: ledgerFor(department.id, y),
            );
          } on EngineRefused catch (error) {
            // The engine reached a decision about this month. Building a
            // different one with the page's engine would hide it.
            return MonthGeneration(
                errorKey: 'generateFailed', detail: error.message);
          } on EngineUnavailable catch (error) {
            if (attempt == 3) {
              debugPrint('engine unavailable: ${error.message}');
              break;
            }
            await Future<void>.delayed(
                Duration(seconds: wakingSeconds(error.message)));
          } on Object catch (error) {
            // Unreachable is not a refusal: the page's engine still gets the
            // month, which is what a department with no network has always had.
            debugPrint('engine unreachable: $error');
            break;
          }
        }
      }
      // Off the screen's thread where the platform has one. A big roster takes
      // seconds in RosterEngine, and a screen that cannot paint for those
      // seconds is the freeze the head reported: the button said nothing until
      // the month was already built.
      schedule ??= await generation.run(
        department,
        y,
        m,
        seed: y * 100 + m,
        previousMonth: previous,
        existing: standing,
      );
      if (schedule == null) {
        return const MonthGeneration(errorKey: 'generateTooLong');
      }
      setPreview(schedule);
      await saveMonth(department.id, schedule);
      return MonthGeneration(schedule: schedule);
    } on Object catch (error) {
      return MonthGeneration(errorKey: 'generateFailed', detail: '$error');
    }
  }

  Future<void> setLanguage(String code) async {
    languageCode = code;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kLocale, code);
  }

  Future<void> setTheme(String id) async {
    themeId = id;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kTheme, id);
  }
}

/// Hands the store to every screen without a package.
class AppScope extends InheritedNotifier<AppStore> {
  const AppScope({super.key, required AppStore store, required super.child})
      : super(notifier: store);

  static AppStore of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

/// What a build produced: the month, or the reason there is none.
///
/// A screen reads one key and shows one sentence - [blockedKey] when the store
/// refused before building, [errorKey] when the engine failed while building.
/// Nothing here throws at a screen.
class MonthGeneration {
  final MonthSchedule? schedule;
  final String? blockedKey;
  final String? errorKey;
  final String? detail;

  const MonthGeneration({
    this.schedule,
    this.blockedKey,
    this.errorKey,
    this.detail,
  });

  bool get ok => schedule != null;
}

/// The manual full-device restore. Unlike the older reset-file reader, all
/// records have already been decoded and checked before this is called.
extension DeviceBackupStore on AppStore {
  Future<void> applyDeviceBackup(
    BackupPreview data, {
    required Map<String, List<Map<String, dynamic>>> settingsHistory,
    required String? activeId,
    required String languageCode,
    required String themeId,
  }) async {
    if (data.problems.isNotEmpty) {
      throw StateError('cannot apply an invalid backup');
    }
    // Do all conversions before storage or the live store is touched. The
    // older preview type exposes dynamic requests, which can throw on cast.
    final departments = List<DepartmentConfig>.of(data.departments);
    final months = Map<String, MonthSchedule>.of(data.months);
    final ledgers = Map<String, YearLedger>.of(data.ledgers);
    final requests = List<RosterRequest>.of(data.requests.cast<RosterRequest>());
    final next = <String, String?>{
      AppStore._kDepartments: jsonEncode(departments.map((d) => d.toJson()).toList()),
      AppStore._kMonths: jsonEncode(months.map((k, v) => MapEntry(k, v.toJson()))),
      AppStore._kLedgers: jsonEncode(ledgers.map((k, v) => MapEntry(k, v.toJson()))),
      AppStore._kSettingsHistory: jsonEncode(settingsHistory),
      AppStore._kRequests: jsonEncode(requests.map((r) => r.toJson()).toList()),
      AppStore._kActive: activeId,
      AppStore._kLocale: languageCode,
      AppStore._kTheme: themeId,
      // Otherwise an empty full backup would still resurrect a legacy config.
      AppStore._kLegacyConfig: null,
    };
    final prefs = await SharedPreferences.getInstance();
    final held = {for (final key in next.keys) key: prefs.getString(key)};
    final touched = <String>[];
    try {
      for (final entry in next.entries) {
        if (held[entry.key] == entry.value) continue;
        // The plugin may change its cache before its platform write fails.
        touched.add(entry.key);
        if (!await _setBackupPreference(prefs, entry.key, entry.value)) {
          throw StateError('backup write refused');
        }
      }
    } on Object {
      var rollbackFailed = false;
      for (final key in touched.reversed) {
        try {
          if (!await _setBackupPreference(prefs, key, held[key])) {
            rollbackFailed = true;
          }
        } on Object {
          rollbackFailed = true;
        }
      }
      if (rollbackFailed) throw const DeviceBackupRollbackFailed();
      rethrow;
    }

    _departments
      ..clear()
      ..addAll(departments);
    _months
      ..clear()
      ..addAll(months);
    _ledgers
      ..clear()
      ..addAll(ledgers);
    _settingsHistory
      ..clear()
      ..addAll(settingsHistory);
    _requests
      ..clear()
      ..addAll(requests);
    _activeId = activeId;
    this.languageCode = languageCode;
    this.themeId = themeId;
    // ChangeNotifier.notifyListeners is protected outside AppStore's body.
    // The public method clears the preview and sends the single notification.
    clearPreview();
  }
}

Future<bool> _setBackupPreference(SharedPreferences prefs, String key, String? value) =>
    value == null ? prefs.remove(key) : prefs.setString(key, value);

/// The active session still holds its original state, but the platform also
/// rejected at least one attempt to restore the previously persisted values.
class DeviceBackupRollbackFailed implements Exception {
  const DeviceBackupRollbackFailed();
}

