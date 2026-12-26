import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// The platform interface is the shared_preferences package's mock seam.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/model/review.dart';
import 'package:resus_rota/src/store/backup.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/backup_restore.dart';
import 'package:resus_rota/src/ui/first_run_choices.dart';

const _theme = 'green_bone';
const _themes = {'clinical_navy', _theme};
const _request = RosterRequest(
  id: 'req1',
  kind: RequestKind.leave,
  byDoctorId: 'doctor',
  month: '2026-12',
  state: RequestState.awaitingHead,
  createdAt: '2026-11-01T00:00:00Z',
  targetFrom: '2026-12-09',
  targetTo: '2026-12-10',
);

DepartmentConfig _department(String id) => DepartmentConfig(
      id: id,
      name: 'Department $id',
      hospital: 'Example Hospital',
      coverage: const {},
      doctors: const [
        Doctor(id: 'doctor', name: 'Doctor Example', targetShifts: 10)
      ],
      shiftCodes: const [ShiftCode(code: 'A', startMin: 480, endMin: 960)],
    );

MonthSchedule _month(int month) => MonthSchedule(
      year: 2026,
      month: month,
      days: {
        '2026-$month-01': [Slot(code: 'A', doctorId: 'doctor')]
      },
      report: const GenerationReport(
          required: 1, filled: 1, targets: {}, capacity: 1),
    );

Future<AppStore> _device({String id = 'old'}) async {
  final store = AppStore();
  await store.load();
  await store.saveDepartment(_department(id));
  await store.saveMonth(id, _month(10));
  return store;
}

Future<DeviceBackupFile> _backup() async {
  final store = await _device(id: 'ed');
  await store.saveDepartment(_department('ed').copyWith(name: 'Emergency'));
  await store.saveMonth('ed', _month(11));
  await store.saveDepartment(_department('icu'));
  await store.saveMonth('icu', _month(12));
  await store.recordInLedger(_department('icu'), _month(12));
  await store.addRequest(_request);
  await store.setActiveDepartment('ed');
  await store.setLanguage('ar');
  await store.setTheme(_theme);
  return DeviceBackupFile.capture(store,
      now: DateTime.utc(2026, 12, 25, 18, 30));
}

DeviceRestorePlan _inspect(AppStore store, List<int> bytes) =>
    DeviceRestorePlan.inspect(store, bytes, allowedThemes: _themes);

Future<bool> _restore(AppStore store, DeviceRestorePlan plan,
        {bool confirm = true}) =>
    restoreBackupSafe(store, plan,
        confirmed: confirm, commit: store.applyDeviceBackup);

Future<AppStore> _freshDevice() async {
  SharedPreferences.setMockInitialValues({});
  return _device();
}

class _FailOnce extends InMemorySharedPreferencesStore {
  _FailOnce() : super.empty();
  String? failOn;

  @override
  Future<bool> setValue(String valueType, String key, Object value) {
    if (key == failOn) {
      failOn = null;
      return Future.value(false);
    }
    return super.setValue(valueType, key, value);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
      'one dated file covers multiple departments and dates, without writing on preview or cancellation',
      () async {
    final backup = await _backup();
    final target = await _freshDevice();
    expect(backup.name, 'resus-rota-backup-2026-12-25T18-30-00-000Z.json');
    final prefs = await SharedPreferences.getInstance();
    final before = {for (final key in prefs.getKeys()) key: prefs.get(key)};
    final plan = _inspect(target, backup.bytes);
    expect(plan.incoming.departments.map((d) => d.id), ['ed', 'icu']);
    expect(plan.incoming.monthCount, 3);
    expect(plan.incoming.monthsOf('ed').map((m) => m.month), [10, 11]);
    expect(plan.incoming.monthsOf('icu').single.month, 12);
    expect(plan.incoming.settingsVersionCount, 3);
    expect(plan.incoming.requestCount, 1);
    expect(plan.incoming.ledgerCount, 1);
    expect(plan.current.monthCount, 1);
    expect(await _restore(target, plan, confirm: false), isFalse);
    expect(target.departments.single.id, 'old');
    expect({for (final key in prefs.getKeys()) key: prefs.get(key)}, before);
  });

  test(
      'confirmed replacement restores the typed records and preferences across reload',
      () async {
    final backup = await _backup();
    final target = await _freshDevice();
    target.setPreview(_month(10));
    var notifications = 0;
    target.addListener(() => notifications++);
    final plan = _inspect(target, backup.bytes);
    expect(plan.discardsDraft, isTrue);
    expect(await _restore(target, plan), isTrue);
    expect(notifications, 1);
    expect(target.preview, isNull);
    final reloaded = AppStore();
    await reloaded.load();
    expect(reloaded.activeId, 'ed');
    expect(reloaded.languageCode, 'ar');
    expect(reloaded.themeId, _theme);
    expect(reloaded.monthForDepartment('old', 2026, 10), isNull);
    expect(
        reloaded
            .monthForDepartment('ed', 2026, 11)
            ?.days['2026-11-01']
            ?.single
            .doctorId,
        'doctor');
    expect(reloaded.monthForDepartment('icu', 2026, 12)?.month, 12);
    expect(reloaded.settingsAt('ed', 1)?['name'], 'Department ed');
    expect(reloaded.settingsAt('ed', 2)?['name'], 'Emergency');
    expect(reloaded.requests.single.toJson(), _request.toJson());
    expect(
        reloaded.ledgerFor('icu', 2026).refused.single.reason, 'not approved');
  });

  test(
      'a bad request, missing data, wrong month key and old reset file are rejected in full',
      () async {
    final backup = await _backup();
    final target = await _freshDevice();
    void reject(void Function(Map<String, dynamic>) change) {
      final doc = jsonDecode(utf8.decode(backup.bytes)) as Map<String, dynamic>;
      change(doc);
      expect(() => _inspect(target, utf8.encode(jsonEncode(doc))),
          throwsFormatException);
      expect(target.departments.single.id, 'old');
      expect(target.requests, isEmpty);
    }

    reject((doc) => (doc['requests'] as List).add({'id': 'malformed'}));
    reject((doc) =>
        (doc['requests'] as List).add((doc['requests'] as List).first));
    reject((doc) => doc.remove('settings_history_v1'));
    reject((doc) => (doc['months'] as Map)['ed|2026-06'] =
        (doc['months'] as Map)['ed|2026-11']);
    reject((doc) => ((((doc['months'] as Map)['ed|2026-11'] as Map)['days'])
        as Map)['2026-11-31'] = []);
    reject((doc) => doc['backupVersion'] = 1);
    reject((doc) => doc['scope'] = 'clear-rosters');
  });

  test('editing after review invalidates the plan before writing', () async {
    final file = await _backup();
    final target = await _freshDevice();
    final plan = _inspect(target, file.bytes);
    await target.setTheme(_theme);
    await expectLater(_restore(target, plan), throwsA(isA<StaleRestorePlan>()));
    expect(target.departments.single.id, 'old');
    expect(target.themeId, _theme);
  });

  test(
      'a failed preference write rolls earlier writes back and leaves the live store unchanged',
      () async {
    final file = await _backup();
    SharedPreferences.setMockInitialValues({});
    final platform = _FailOnce();
    SharedPreferencesStorePlatform.instance = platform;
    final target = await _device();
    target.setPreview(_month(10));
    final before = await platform.getAll();
    final plan = _inspect(target, file.bytes);
    platform.failOn = 'flutter.resusrota.requests';
    await expectLater(_restore(target, plan), throwsStateError);
    expect(await platform.getAll(), before);
    expect(target.departments.single.id, 'old');
    expect(target.preview?.month, 10);
    final reopened = AppStore();
    await reopened.load();
    expect(reopened.departments.single.id, 'old');
  });

  test(
      'confirmed empty full backup removes the selection and does not resurrect a legacy department',
      () async {
    final blank = AppStore();
    await blank.load();
    final backup = DeviceBackupFile.capture(blank);
    final target = await _freshDevice();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        'resusrota.config', jsonEncode(_department('legacy').toJson()));
    await _restore(target, _inspect(target, backup.bytes));
    final reopened = AppStore();
    await reopened.load();
    expect(reopened.departments, isEmpty);
    expect(reopened.activeId, isNull);
    expect(prefs.containsKey('resusrota.active'), isFalse);
    expect(prefs.containsKey('resusrota.config'), isFalse);
  });

  testWidgets(
      'choosing and then canceling leaves current roster intact; confirming applies it',
      (tester) async {
    final prep = await tester.runAsync(() async {
      final file = await _backup();
      return (file, await _freshDevice());
    });
    final (file, store) = prep!;
    await tester.pumpWidget(AppScope(
        store: store,
        child: MaterialApp(
          home: BackupRestorePage(
              pickFile: () async => XFile.fromData(
                  Uint8List.fromList(file.bytes),
                  name: file.name),
              // A restore writes the data it is about to replace out first; the
              // recorder stands in for the platform save here.
              saveFile: (safety) async => safety.name),
        )));
    await tester.tap(find.byKey(const Key('backup-pick-file')));
    await tester.pumpAndSettle();
    expect(store.departments.single.id, 'old');
    final review = find.byKey(const Key('backup-review-replace'));
    await tester.scrollUntilVisible(review, 180);
    await tester.tap(review);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(store.departments.single.id, 'old');
    await tester.tap(review);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('backup-confirm-replace')));
    await tester.pumpAndSettle();
    expect(store.departments.map((d) => d.id), ['ed', 'icu']);
  });

  testWidgets('all three first-run choices call their own action',
      (tester) async {
    var restores = 0;
    var starts = 0;
    var imports = 0;
    await tester.pumpWidget(MaterialApp(
        home: FirstRunChoices(
      onRestore: () => restores++,
      onImport: () => imports++,
      onStart: () => starts++,
    )));
    await tester.tap(find.byKey(const Key('first-run-restore-backup')));
    expect(restores, 1);
    expect(starts, 0);
    expect(imports, 0);
    await tester.tap(find.byKey(const Key('first-run-import-workbook')));
    expect(imports, 1);
    expect(starts, 0);
    await tester.tap(find.byKey(const Key('first-run-start-fresh')));
    expect(imports, 1);
    expect(restores, 1);
    expect(starts, 1);
  });
}
