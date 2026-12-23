import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';

/// Item 17: a backup reads back in, and nothing is replaced until the person
/// holding the phone chooses.
///
/// Rule 55 writes the document before a reset. This is the other half: the same
/// document read back into a clean device, with the same doctors and the same
/// months. Reading is not restoring, so the test also proves that a preview on
/// its own leaves an empty store empty.
DepartmentConfig _department() {
  return const DepartmentConfig(
    id: 'dept-ed',
    name: 'ED',
    hospital: 'Example Hospital',
    headName: 'Dr Alpha',
    headTitle: 'Consultant',
    weekendDays: [5, 6],
    coverage: {
      1: ['A', 'B*'],
      2: ['A', 'B*'],
      3: ['A', 'B*'],
      4: ['A', 'B*'],
      5: ['A', 'B*'],
      6: ['A', 'B*'],
      7: ['A', 'B*'],
    },
    shiftCodes: [
      ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
      ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, night: true),
    ],
    doctors: [
      Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 12),
      Doctor(id: 'doc-beta', name: 'Dr Beta', targetShifts: 12),
    ],
    settingsVersion: 3,
  );
}

MonthSchedule _month(DepartmentConfig config, int year, int month) {
  final days = <String, List<Slot>>{};
  final last = DateTime(year, month + 1, 0).day;
  for (var d = 1; d <= last; d++) {
    final date = DateTime(year, month, d);
    final even = d.isEven;
    days[dateKey(date)] = [
      Slot(code: 'A', doctorId: even ? 'doc-alpha' : 'doc-beta'),
      Slot(code: 'B*', doctorId: even ? 'doc-beta' : 'doc-alpha'),
    ];
  }
  return MonthSchedule(
    year: year,
    month: month,
    days: days,
    report: GenerationReport(
      required: days.length * 2,
      filled: days.length * 2,
      targets: {for (final doc in config.doctors) doc.id: doc.targetShifts},
      capacity: config.doctors.fold(0, (a, d) => a + d.targetShifts),
      baseRequirement: days.length * 2,
      requirement: days.length * 2,
    ),
    seed: year * 100 + month,
    solverVersion: 'test',
    terms: MonthTerms(
      numbers: {for (final doc in config.doctors) doc.id: doc.targetShifts},
      settings: config.toJson(),
      settingsVersion: config.settingsVersion,
      takenAt: '2026-12-21T15:00:00+03:00',
    ),
  );
}

void main() {
  test('a backup reads back into a clean store: same doctors, same months',
      () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final original = AppStore();
    final config = _department();
    await original.saveDepartment(config);
    final november = _month(config, 2026, 11);
    await original.saveMonth('dept-ed', november);

    final document = original.backupDocument(includeDepartments: true);
    final text = const JsonEncoder.withIndent('  ').convert(document);

    // A clean device.
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final restored = AppStore();
    await restored.load();
    expect(restored.departments, isEmpty);

    // Reading it changes nothing.
    final preview = AppStore.readBackup(text);
    expect(preview.problems, isEmpty);
    expect(preview.departments, hasLength(1));
    expect(preview.doctorCount, 2);
    expect(preview.months, hasLength(1));
    expect(preview.monthsFor('dept-ed'), hasLength(1));
    expect(restored.departments, isEmpty,
        reason: 'reading a backup is not restoring it');

    // The choice is made, and only then does it land.
    await restored.restoreBackup(preview, replace: true);

    expect(restored.departments, hasLength(1));
    final department = restored.departments.single;
    expect(department.id, 'dept-ed');
    expect(department.hospital, 'Example Hospital');
    expect(department.doctors.map((d) => d.id).toList(), ['doc-alpha', 'doc-beta']);
    expect(department.doctors.map((d) => d.targetShifts).toList(), [12, 12]);
    expect(department.shiftCodes.map((s) => s.code).toList(), ['A', 'B*']);

    final found = restored.monthForDepartment('dept-ed', 2026, 11);
    expect(found, isNotNull);
    // A `!` on the variable does not make it non-null for the lines after it,
    // so the month is bound once here rather than asserted and then dereferenced.
    final month = found!;
    expect(month.days.length, 30);
    expect(month.rotaHash, november.rotaHash,
        reason: 'the restored month is the same rota, not a re-drawn one');
    expect(month.terms.numberFor('doc-alpha'), 12);
    expect(month.terms.settingsVersion, 3);
  });

  test('a restore adds what the device lacks and keeps what it holds',
      () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final device = AppStore();
    final config = _department();
    await device.saveDepartment(config);
    await device.saveMonth('dept-ed', _month(config, 2026, 12));

    final other = _department();
    final document = {
      'app': 'resus-rota',
      'backupVersion': 1,
      'writtenAt': '2026-12-20T10:00:00+03:00',
      'scope': 'clear-rosters',
      'departments': [other.toJson()],
      'months': {
        'dept-ed|2026-11': _month(other, 2026, 11).toJson(),
      },
      'ledgers': <String, dynamic>{},
      'requests': <dynamic>[],
    };

    final preview = AppStore.readBackup(jsonEncode(document));
    expect(preview.problems, isEmpty);
    await device.restoreBackup(preview, replace: false);

    expect(device.monthForDepartment('dept-ed', 2026, 12), isNotNull,
        reason: 'a restore that adds does not take away');
    expect(device.monthForDepartment('dept-ed', 2026, 11), isNotNull,
        reason: 'and it brings the month the device did not have');
  });

  test('a restore that really does differ is refused, and writes nothing',
      () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final device = AppStore();
    await device.saveDepartment(_department());

    // The same id with one setting changed is the case the guard exists for.
    // The store no longer compares its own bookkeeping (revision, updatedAt,
    // settingsVersion), so this test is what keeps that from becoming a guard
    // that never refuses anything: a real difference in the department must
    // still be a clash.
    final changed = _department().copyWith(doctors: const [
      Doctor(id: 'doc-alpha', name: 'Dr Alpha', targetShifts: 13),
      Doctor(id: 'doc-beta', name: 'Dr Beta', targetShifts: 12),
    ]);
    final document = {
      'app': 'resus-rota',
      'backupVersion': 1,
      'writtenAt': '2026-12-20T10:00:00+03:00',
      'scope': 'clear-rosters',
      'departments': [changed.toJson()],
      'months': <String, dynamic>{},
      'ledgers': <String, dynamic>{},
      'requests': <dynamic>[],
    };

    final preview = AppStore.readBackup(jsonEncode(document));
    expect(preview.problems, isEmpty);
    await expectLater(device.restoreBackup(preview, replace: false),
        throwsA(isA<StateError>()));
    expect(device.departments.single.doctors.first.targetShifts, 12,
        reason: 'a refused restore writes nothing');
  });

  test('a file that is not a backup is reported, not applied', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = AppStore();
    await store.load();

    final notBackup = AppStore.readBackup('{"hello":"world"}');
    expect(notBackup.problems, contains('not a resus-rota backup'));
    expect(notBackup.isEmpty, isTrue);

    final broken = AppStore.readBackup('not json at all');
    expect(broken.problems, contains('not a backup document'));

    await store.restoreBackup(notBackup, replace: true);
    expect(store.departments, isEmpty,
        reason: 'a file with nothing readable in it leaves the device alone');
  });

  test('a restore that adds refuses when the file would replace a month the '
      'device already holds', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final device = AppStore();
    final config = _department();
    await device.saveDepartment(config);
    await device.saveMonth('dept-ed', _month(config, 2026, 11));
    final held = device.monthForDepartment('dept-ed', 2026, 11)!;

    // The same month name, a different month inside it. This is the one case
    // where adding would replace something nobody chose, and rule 55 says
    // restoring replaces nothing until it is chosen.
    final document = {
      'app': 'resus-rota',
      'backupVersion': 1,
      'writtenAt': '2026-12-20T10:00:00+03:00',
      'scope': 'clear-rosters',
      'departments': [config.toJson()],
      'months': {
        'dept-ed|2026-11': <String, dynamic>{
          ..._month(config, 2026, 11).toJson(),
          // Same month, same name, different content: the seed differs, so this
          // is not the rota the device already holds.
          'seed': 99,
        },
      },
      'ledgers': <String, dynamic>{},
      'requests': <dynamic>[],
    };

    final preview = AppStore.readBackup(jsonEncode(document));
    expect(preview.problems, isEmpty);
    await expectLater(device.restoreBackup(preview, replace: false),
        throwsA(isA<StateError>()));

    final after = device.monthForDepartment('dept-ed', 2026, 11)!;
    expect(after.rotaHash, held.rotaHash,
        reason: 'a refused restore writes nothing at all');
  });
}
