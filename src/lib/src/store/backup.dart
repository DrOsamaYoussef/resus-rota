import 'dart:convert';

import '../engine/ledger.dart';
import '../model/model.dart';
import '../model/review.dart';
import 'store.dart';

const deviceBackupMaxBytes = 32 * 1024 * 1024;

/// Keep the same payload shape as the reset backup, with a distinct version
/// and scope so a partial reset file can never be mistaken for a full restore.
class DeviceBackupFile {
  final String name;
  final List<int> bytes;

  const DeviceBackupFile(this.name, this.bytes);

  static DeviceBackupFile capture(AppStore store,
      {DateTime? now, String? label}) {
    final stamp = (now ?? DateTime.now()).toUtc().toIso8601String();
    final document = _snapshot(store)..['writtenAt'] = stamp;
    final text = jsonEncode(document);
    final bytes = utf8.encode(text);
    if (bytes.length > deviceBackupMaxBytes) {
      throw const FormatException('backup exceeds the supported size');
    }
    // Never save a file that this build cannot read back.
    _decode(text, {store.themeId});
    // A file written for a reason says so in its own name, so the copy taken
    // just before a restore is never mistaken for the one taken after it.
    final tag = label == null || label.isEmpty ? '' : '$label-';
    return DeviceBackupFile(
      'resus-rota-backup-$tag${stamp.replaceAll(':', '-').replaceAll('.', '-')}.json',
      bytes,
    );
  }
}

Map<String, dynamic> _snapshot(AppStore store) {
  final doc = store.backupDocument(includeDepartments: true);
  final settings = <String, dynamic>{
    ..._object(doc['settings']),
    // Old stores could retain the previously chosen id after a replacement.
    // Export the department the device is actually showing.
    'activeDepartment': store.activeDepartment?.id,
  };
  return {
    'app': 'resus-rota',
    'backupVersion': 2,
    'scope': 'full-device',
    'departments': doc['departments'],
    'months': doc['months'],
    'ledgers': doc['ledgers'],
    'requests': doc['requests'],
    'settings': settings,
    'settings_history_v1': {
      for (final d in store.departments) d.id: store.settingsHistoryFor(d.id),
    },
  };
}

class BackupContents {
  final List<DepartmentConfig> departments;
  final Map<String, List<MonthSchedule>> monthsByDepartment;
  final int requestCount;
  final int ledgerCount;
  final int settingsVersionCount;

  const BackupContents._(
    this.departments,
    this.monthsByDepartment,
    this.requestCount,
    this.ledgerCount,
    this.settingsVersionCount,
  );

  int get monthCount => monthsByDepartment.values.fold<int>(
        0,
        (count, months) => count + months.length,
      );

  List<MonthSchedule> monthsOf(String departmentId) =>
      monthsByDepartment[departmentId] ?? const [];
}

/// A reviewed file and the exact state against which it was reviewed. There is
/// no route from raw JSON or the file picker to a storage write.
class DeviceRestorePlan {
  final String _file;
  final Set<String> _allowedThemes;
  final String _before;
  final String? _beforeDraft;
  final DateTime writtenAt;
  final BackupContents incoming;
  final BackupContents current;

  bool get discardsDraft => _beforeDraft != null;

  const DeviceRestorePlan._(
    this._file,
    this._allowedThemes,
    this._before,
    this._beforeDraft,
    this.writtenAt,
    this.incoming,
    this.current,
  );

  static DeviceRestorePlan inspect(
    AppStore store,
    List<int> bytes, {
    required Set<String> allowedThemes,
  }) {
    if (bytes.isEmpty || bytes.length > deviceBackupMaxBytes) {
      throw const FormatException('unsupported backup size');
    }
    final file = utf8.decode(bytes);
    final decoded = _decode(file, allowedThemes);
    final currentDocument = _snapshot(store);
    final currentDepartments = List<DepartmentConfig>.of(store.departments);
    final currentMonths = <String, MonthSchedule>{
      for (final e in _object(currentDocument['months']).entries)
        e.key: MonthSchedule.fromJson(_object(e.value)),
    };
    return DeviceRestorePlan._(
      file,
      Set<String>.unmodifiable(allowedThemes),
      _canonical(currentDocument),
      _draftFingerprint(store),
      decoded.writtenAt,
      decoded.contents,
      _contents(
        currentDepartments,
        currentMonths,
        store.requests.length,
        _object(currentDocument['ledgers']).length,
        _historyCount(_object(currentDocument['settings_history_v1'])),
      ),
    );
  }
}

class StaleRestorePlan implements Exception {
  const StaleRestorePlan();
}

/// Re-decode the immutable validated file, not the objects exposed to the
/// preview UI. Never apply when dismissed or when the prior state changed.
Future<bool> restoreBackupSafe(
  AppStore store,
  DeviceRestorePlan plan, {
  required bool confirmed,
  required DeviceBackupCommit commit,
}) async {
  if (!confirmed) return false;
  final decoded = _decode(plan._file, plan._allowedThemes);
  if (plan._before != _canonical(_snapshot(store)) ||
      plan._beforeDraft != _draftFingerprint(store)) {
    throw const StaleRestorePlan();
  }
  await commit(
    decoded.preview,
    settingsHistory: decoded.settingsHistory,
    activeId: decoded.activeId,
    languageCode: decoded.languageCode,
    themeId: decoded.themeId,
  );
  return true;
}

typedef DeviceBackupCommit = Future<void> Function(
  BackupPreview, {
  required Map<String, List<Map<String, dynamic>>> settingsHistory,
  required String? activeId,
  required String languageCode,
  required String themeId,
});

class _Decoded {
  final BackupPreview preview;
  final DateTime writtenAt;
  final String? activeId;
  final String languageCode;
  final String themeId;
  final Map<String, List<Map<String, dynamic>>> settingsHistory;

  const _Decoded(
    this.preview,
    this.writtenAt,
    this.activeId,
    this.languageCode,
    this.themeId,
    this.settingsHistory,
  );

  BackupContents get contents => _contents(
        preview.departments,
        preview.months,
        preview.requests.length,
        preview.ledgers.length,
        _historyCount(settingsHistory),
      );
}

_Decoded _decode(String file, Set<String> allowedThemes) {
  final raw = _object(jsonDecode(file));
  _check(
    raw['app'] == 'resus-rota' &&
        raw['backupVersion'] == 2 &&
        raw['scope'] == 'full-device',
  );
  final created = DateTime.tryParse(_text(raw['writtenAt']));
  _check(created != null);
  try {
    final departments = <DepartmentConfig>[];
    final ids = <String>{};
    for (final item in _list(raw['departments'])) {
      final json = _object(item);
      final d = DepartmentConfig.fromJson(json);
      _check(d.id.isNotEmpty && !d.id.contains('|') && ids.add(d.id));
      _check(_canonical(json) == _canonical(d.toJson()));
      departments.add(d);
    }
    final months = <String, MonthSchedule>{};
    for (final entry in _object(raw['months']).entries) {
      final json = _object(entry.value);
      final month = MonthSchedule.fromJson(json);
      final id = _departmentId(entry.key, ids);
      _check(
        month.year >= 1 &&
            month.year <= 9999 &&
            month.month >= 1 &&
            month.month <= 12 &&
            entry.key == AppStore.monthKeyFor(id, month.year, month.month),
      );
      _check(_canonical(json) == _canonical(month.toJson()));
      for (final key in month.days.keys) {
        final date = DateTime.tryParse(key);
        _check(date != null && dateKey(date) == key);
      }
      months[entry.key] = month;
    }
    final ledgers = <String, YearLedger>{};
    for (final entry in _object(raw['ledgers']).entries) {
      final json = _object(entry.value);
      final ledger = YearLedger.fromJson(json);
      final id = _departmentId(entry.key, ids);
      _check(
        ledger.year >= 1 &&
            ledger.year <= 9999 &&
            entry.key == '$id|${ledger.year}',
      );
      _check(_canonical(json) == _canonical(ledger.toJson()));
      ledgers[entry.key] = ledger;
    }
    final requests = <RosterRequest>[];
    final requestIds = <String>{};
    for (final item in _list(raw['requests'])) {
      final json = _object(item);
      final request = RosterRequest.fromJson(json);
      _check(request.id.isNotEmpty && requestIds.add(request.id));
      _check(_canonical(json) == _canonical(request.toJson()));
      requests.add(request);
    }
    final history = <String, List<Map<String, dynamic>>>{};
    for (final entry in _object(raw['settings_history_v1']).entries) {
      _check(ids.contains(entry.key));
      var previous = 0;
      history[entry.key] = _list(entry.value).map((item) {
        final row = _object(item);
        final settings = _object(row['settings']);
        final config = DepartmentConfig.fromJson(settings);
        final version = row['version'];
        _check(
          version is int &&
              version > previous &&
              config.settingsVersion == version &&
              config.id == entry.key,
        );
        // History is preserved verbatim, including old settings schemas;
        // it is not re-encoded through today's department model.
        _check(row['at'] is String);
        previous = version as int;
        return row;
      }).toList();
    }
    _check(history.keys.toSet().containsAll(ids));
    final settings = _object(raw['settings']);
    final active = settings['activeDepartment'];
    final code = settings['language'];
    final theme = settings['theme'];
    _check(
      settings.containsKey('activeDepartment') &&
          (ids.isEmpty
              ? active == null
              : active is String && ids.contains(active)),
    );
    _check(code == 'en' || code == 'ar');
    _check(theme is String && allowedThemes.contains(theme));

    return _Decoded(
      BackupPreview(
        departments: departments,
        months: months,
        ledgers: ledgers,
        requests: requests,
      ),
      created!,
      active as String?,
      code as String,
      theme as String,
      history,
    );
  } on FormatException {
    rethrow;
  } on Object {
    // Some model readers throw a TypeError or StateError on malformed input.
    // Keep details of a private file out of exceptions shown to the user.
    throw const FormatException('unreadable backup record');
  }
}

BackupContents _contents(
  List<DepartmentConfig> departments,
  Map<String, MonthSchedule> months,
  int requests,
  int ledgers,
  int settingsVersions,
) {
  final byDepartment = <String, List<MonthSchedule>>{};
  for (final e in months.entries) {
    (byDepartment[e.key.split('|').first] ??= []).add(e.value);
  }
  for (final e in byDepartment.entries) {
    e.value.sort(
      (a, b) => (a.year * 12 + a.month).compareTo(b.year * 12 + b.month),
    );
  }
  return BackupContents._(
    List.unmodifiable(departments),
    Map.unmodifiable({
      for (final e in byDepartment.entries)
        e.key: List<MonthSchedule>.unmodifiable(e.value),
    }),
    requests,
    ledgers,
    settingsVersions,
  );
}

int _historyCount(Map<String, dynamic> history) =>
    history.values.fold(0, (n, rows) => n + _list(rows).length);

String _departmentId(String key, Set<String> ids) {
  final id = key.split('|').first;
  _check(ids.contains(id));
  return id;
}

String _text(Object? value) {
  if (value is String) return value;
  throw const FormatException('backup text expected');
}

Map<String, dynamic> _object(Object? value) {
  if (value is Map<String, dynamic>) return value;
  throw const FormatException('backup object expected');
}

List<dynamic> _list(Object? value) {
  if (value is List<dynamic>) return value;
  throw const FormatException('backup list expected');
}

void _check(bool value) {
  if (!value) throw const FormatException('invalid or unsupported backup');
}

String? _draftFingerprint(AppStore store) =>
    store.preview == null ? null : _canonical(store.preview!.toJson());

String _canonical(Object? value) => jsonEncode(_sorted(value));

Object? _sorted(Object? value) {
  if (value is Map<String, dynamic>) {
    final keys = value.keys.toList()..sort();
    return {for (final key in keys) key: _sorted(value[key])};
  }
  if (value is List) return value.map(_sorted).toList();
  return value;
}
