import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/backup.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/backup_restore.dart';

/// A restore replaces everything on the device. These tests hold the one thing
/// that makes that safe: the data being replaced leaves in a file first, and
/// nothing is written when it cannot.

const _themes = {'clinical_navy', 'green_bone'};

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

/// The device as it stands before the restore: one department, one month.
Future<AppStore> _device() async {
  SharedPreferences.setMockInitialValues({});
  final store = AppStore();
  await store.load();
  await store.saveDepartment(_department('old'));
  await store.saveMonth('old', _month(10));
  await store.setActiveDepartment('old');
  return store;
}

/// The file being restored, taken from a different device.
Future<DeviceBackupFile> _incoming() async {
  SharedPreferences.setMockInitialValues({});
  final store = AppStore();
  await store.load();
  await store.saveDepartment(_department('ed'));
  await store.saveMonth('ed', _month(11));
  await store.setActiveDepartment('ed');
  return DeviceBackupFile.capture(store, now: DateTime.utc(2026, 12, 26, 6));
}

/// The contents of a safety copy, read by the same reader the screen uses.
Future<BackupContents> _read(List<int> bytes) async {
  SharedPreferences.setMockInitialValues({});
  final blank = AppStore();
  await blank.load();
  return DeviceRestorePlan.inspect(blank, bytes, allowedThemes: _themes)
      .incoming;
}

Future<void> _openAndConfirm(
    WidgetTester tester, DeviceBackupFile file, AppStore store,
    {required Future<String?> Function(DeviceBackupFile) saveFile}) async {
  await tester.pumpWidget(AppScope(
    store: store,
    child: MaterialApp(
      home: BackupRestorePage(
        pickFile: () async =>
            XFile.fromData(Uint8List.fromList(file.bytes), name: file.name),
        saveFile: saveFile,
      ),
    ),
  ));
  await tester.tap(find.byKey(const Key('backup-pick-file')));
  await tester.pumpAndSettle();
  final review = find.byKey(const Key('backup-review-replace'));
  await tester.scrollUntilVisible(review, 180);
  await tester.ensureVisible(review);
  await tester.pumpAndSettle();
  await tester.tap(review);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('backup-confirm-replace')));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the data being replaced is written out before the restore runs',
      (tester) async {
    final prep = await tester.runAsync(() async {
      final file = await _incoming();
      final store = await _device();
      return (file, store);
    });
    final (file, store) = prep!;
    final written = <DeviceBackupFile>[];
    await _openAndConfirm(tester, file, store, saveFile: (safety) async {
      written.add(safety);
      return safety.name;
    });

    // The copy came first, it says what it is, and it holds what was there.
    expect(written, hasLength(1));
    expect(
        written.single.name, startsWith('resus-rota-backup-before-restore-'));
    expect(written.single.name, endsWith('.json'));
    final saved = await tester.runAsync(() => _read(written.single.bytes));
    expect(saved!.departments.map((d) => d.id), ['old']);
    expect(saved.monthCount, 1);
    expect(saved.monthsOf('old').single.month, 10);

    // And the restore itself still happened.
    expect(store.departments.map((d) => d.id), ['ed']);
  });

  testWidgets('when the safety copy cannot be written, nothing is restored',
      (tester) async {
    final prep = await tester.runAsync(() async {
      final file = await _incoming();
      final store = await _device();
      return (file, store);
    });
    final (file, store) = prep!;
    await _openAndConfirm(tester, file, store,
        saveFile: (safety) async => null);

    expect(store.departments.map((d) => d.id), ['old']);
    expect(store.monthForDepartment('old', 2026, 10), isNotNull);
    expect(find.textContaining('nothing was restored', findRichText: true),
        findsOneWidget);
  });
}
