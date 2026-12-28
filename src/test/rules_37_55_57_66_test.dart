// Rules 37, 55, 57 and 66, each with a test that names it, and each written so
// that removing the behaviour it measures turns it red.
//
// 37: the four block ceilings are reported and never enforced. The test builds
// a month that must sit past all of them and checks that it is still a whole
// month and that the report says how far past it is, per doctor.
//
// 55: the whole of a device's work is one file. Two departments, their months
// and their settings history come out as one document, and reading it into a
// clean device replaces nothing until the restore is chosen.
//
// 57: a cell changed by hand, and the check decides. The edit is applied and
// the line that comes back names the rule it stepped over; a day that has been
// worked is named too, and the edit stands.
//
// 66: the department's settings are kept as successive versions with a date,
// an old version is never edited, and a month carries the version it was built
// with.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/backup.dart';
import 'package:resus_rota/src/store/store.dart';

// AMENDED 28 December 2026: `distributable` now starts true for a new code (his
// product decision of 28 December: «ينزل مفتوح افتراضي»), so a code that carries
// no surplus says so. These fixtures measure rule 37's ceilings and rule 55's
// switches, not the surplus: with the new default the month placed one extra
// post (filled 32 against a required 31) and the ceiling test read a month it
// was never written for.
const _a = ShiftCode(
    code: 'A', startMin: 7 * 60, endMin: 15 * 60, distributable: false);
const _b = ShiftCode(
    code: 'B*',
    startMin: 19 * 60,
    endMin: 3 * 60,
    night: true,
    distributable: false);

DepartmentConfig _department({
  String id = 'dept-ed',
  Map<int, List<String>>? coverage,
  List<Doctor>? doctors,
  DeptRules? rules,
  int settingsVersion = 1,
}) =>
    DepartmentConfig(
      id: id,
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
      weekendDays: const [5, 6],
      coverage: coverage ?? const {1: ['A', 'B*']},
      shiftCodes: const [_a, _b],
      rules: rules ?? const DeptRules(),
      doctors: doctors ??
          const [
            Doctor(id: 'doc-a', name: 'Dr Alpha', targetShifts: 6),
            Doctor(id: 'doc-b', name: 'Dr Beta', targetShifts: 6),
          ],
      settingsVersion: settingsVersion,
    );

MonthSchedule _month(DepartmentConfig config, int year, int month) {
  final days = <String, List<Slot>>{};
  final last = DateTime(year, month + 1, 0).day;
  for (var d = 1; d <= last; d++) {
    final even = d.isEven;
    days[dateKey(DateTime(year, month, d))] = [
      Slot(code: 'A', doctorId: even ? 'doc-a' : 'doc-b'),
      Slot(code: 'B*', doctorId: even ? 'doc-b' : 'doc-a'),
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
      takenAt: '2026-12-26T18:00:00+03:00',
    ),
  );
}

/// The breaches as the one line the sheet shows, so a test can assert on the
/// sentence without caring how many rules the tap stepped over.
String? breachesText(List<SlotEditBreach> breaches) => breaches.isEmpty
    ? null
    : breaches.map((b) => 'rule ${b.rule}: ${b.detail}').join('; ');

void main() {
  test('rule 37 - the block ceilings are reported, not enforced', () {
    // A month that cannot sit under any of the four: every day carries a post,
    // the doctor works fifteen of them, and the ceilings are set at their
    // smallest. Nothing may be refused for them - the month is still filled -
    // and the analysis has to say how far past it is, per doctor.
    //
    // The changes that make this fail: refusing a post to satisfy a ceiling
    // (the month would come out short), or measuring the ceilings and saying
    // nothing.
    final config = _department(
      coverage: {for (var w = 1; w <= 7; w++) w: ['A']},
      doctors: const [
        Doctor(id: 'doc-a', name: 'Dr Alpha', targetShifts: 16),
        Doctor(id: 'doc-b', name: 'Dr Beta', targetShifts: 16),
      ],
      rules: const DeptRules(
        maxBlocks: 1,
        maxSingleDayBlocks: 0,
        maxFamilySwitches: 0,
        blockMaxDays: 1,
      ),
    );
    final month = RosterEngine(config, seed: 202701).generate(2027, 1);

    expect(month.filled, month.report.required,
        reason: 'a ceiling never costs the month a post');
    final hits = [
      for (final doctor in config.doctors)
        ...(month.report.analysis[doctor.id]?.overCeilings ?? const []),
    ];
    expect(hits, isNotEmpty,
        reason: 'the ceilings are measured and reported, per doctor');
    final blocks = hits.where((h) => h.measure == 'blocks').toList();
    expect(blocks, isNotEmpty, reason: 'the block count is one of the four');
    expect(blocks.first.value, greaterThan(blocks.first.cap),
        reason: 'a hit says how far past the ceiling the month sits');
  });

  test('rule 55 - the whole of a device\'s work is one file', () async {
    // Two departments, a month in each, and a settings change that makes a
    // second version: all of it in one document, and reading it into a clean
    // device replaces nothing until the restore is chosen.
    //
    // The changes that make this fail: a document that carries departments but
    // not their months, or a read that lands in the store by itself.
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final original = AppStore();
    final first = _department();
    final second = _department(id: 'dept-icu');
    await original.saveDepartment(first);
    await original.saveDepartment(second);
    await original.saveDepartment(
        first.copyWith(coverage: const {1: ['A', 'B*'], 3: ['A']}));
    await original.saveMonth('dept-ed', _month(first, 2026, 11));
    await original.saveMonth('dept-icu', _month(second, 2026, 12));

    // The device's own file, which is the one rule 55 is about: one document
    // holding the whole of the device's work.
    final file = DeviceBackupFile.capture(original);
    final text = utf8.decode(file.bytes);
    expect(file.name, startsWith('resus-rota-backup-'));

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final clean = AppStore();
    await clean.load();
    expect(clean.departments, isEmpty);

    final preview = AppStore.readBackup(text);
    expect(preview.problems, isEmpty);
    expect(preview.departments, hasLength(2));
    expect(preview.monthsFor('dept-ed'), hasLength(1));
    expect(preview.monthsFor('dept-icu'), hasLength(1));
    expect(clean.departments, isEmpty,
        reason: 'reading a backup is not restoring it');

    await clean.restoreBackup(preview, replace: true);
    expect(clean.departments, hasLength(2));
    expect(clean.monthForDepartment('dept-ed', 2026, 11), isNotNull);
    expect(clean.monthForDepartment('dept-icu', 2026, 12), isNotNull);
    expect(clean.settingsHistoryFor('dept-ed'), hasLength(2),
        reason: 'the settings versions travel with the device\'s work');
  });

  test('rules 55 and 66 - a restore carries the settings versions, and a '
      'restore onto a device that has some never erases them', () async {
    // The file carries every department's versions. A device restored from it
    // reads them back whole, and a device that already holds versions of its
    // own keeps them: an add never takes anything away.
    //
    // The change that makes this fail: dropping the settings versions from the
    // restore, which is what a restore that writes only departments, months,
    // ledgers and requests does.
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final source = AppStore();
    final config = _department();
    await source.saveDepartment(config);
    await source.saveDepartment(
        config.copyWith(coverage: const {1: ['A', 'B*'], 3: ['A']}));
    expect(source.settingsHistoryFor('dept-ed'), hasLength(2));
    final text = utf8.decode(DeviceBackupFile.capture(source).bytes);

    // A clean device.
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final clean = AppStore();
    await clean.load();
    await clean.restoreBackup(AppStore.readBackup(text), replace: true);
    expect(clean.settingsHistoryFor('dept-ed'), hasLength(2),
        reason: 'the versions travel with the file');
    expect(clean.settingsAt('dept-ed', 1), isNotNull,
        reason: 'and the version a month was built with can be read back');

    // A device that already holds a version of its own keeps it.
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final other = AppStore();
    final otherDept = _department(id: 'dept-icu');
    await other.saveDepartment(otherDept);
    expect(other.settingsHistoryFor('dept-icu'), hasLength(1));
    await other.restoreBackup(AppStore.readBackup(text), replace: false);
    expect(other.settingsHistoryFor('dept-icu'), hasLength(1),
        reason: 'a restore that adds never erases a version the device has');
    expect(other.settingsHistoryFor('dept-ed'), hasLength(2));
  });

  test('rule 66 - a reset backup carries the settings versions too', () async {
    // The v1 document is what the app writes before clearing rosters and before
    // a factory reset: the file a head relies on at the worst moment. It carries
    // the versions as well, and a file written before the field existed is
    // still read - with no history and no failure.
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final source = AppStore();
    final config = _department();
    await source.saveDepartment(config);
    await source.saveDepartment(
        config.copyWith(coverage: const {1: ['A', 'B*'], 3: ['A']}));
    final document = source.backupDocument(includeDepartments: true);
    expect(document['backupVersion'], 1,
        reason: 'an optional field does not make a new version');
    expect(document.containsKey('settings_history_v1'), isTrue);

    SharedPreferences.setMockInitialValues(<String, Object>{});
    final restored = AppStore();
    await restored.load();
    await restored.restoreBackup(
        AppStore.readBackup(jsonEncode(document)), replace: true);
    expect(restored.settingsHistoryFor('dept-ed'), hasLength(2),
        reason: 'a factory backup brings the versions back with it');

    // An older file, without the field.
    final older = Map<String, dynamic>.of(document)
      ..remove('settings_history_v1');
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final fromOlder = AppStore();
    await fromOlder.load();
    final preview = AppStore.readBackup(jsonEncode(older));
    expect(preview.problems, isEmpty, reason: 'the older file is not broken');
    await fromOlder.restoreBackup(preview, replace: true);
    expect(fromOlder.departments, hasLength(1));
    expect(fromOlder.settingsHistoryFor('dept-ed'), isEmpty);
  });

  test('rule 57 - a cell is changed by hand, and the check decides', () async {
    // One tap gives a doctor both posts of a day, and the line that comes back
    // names the rule it stepped over while the edit stands. A day that has
    // been worked is named with rule 27 for the same reason: the head is told,
    // and his hand is not refused.
    //
    // The changes that make this fail: applying the edit without running the
    // check, or dropping the record of the change from the month.
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = AppStore();
    final config = _department();
    await store.saveDepartment(config);
    final month = _month(config, 2026, 11);
    await store.saveMonth('dept-ed', month);
    final saved = store.monthForDepartment('dept-ed', 2026, 11)!;
    final date = dateKey(DateTime(2026, 11, 10));

    // The doctor already holds slot 0 (A) on that day; slot 1 is B*.
    final line = breachesText(await store.editSlot(
      schedule: saved,
      date: date,
      slotIndex: 1,
      newDoctorId: 'doc-a',
      by: 'Dr Head',
    ));
    expect(line, isNotNull, reason: 'the check decides, and says so');
    expect(line, contains('rule'),
        reason: 'the line names the rule the tap stepped over: $line');

    final after = store.monthForDepartment('dept-ed', 2026, 11)!;
    expect(after.days[date]![1].doctorId, 'doc-a',
        reason: 'the edit stands: the head decides, the check informs');
    expect(after.audit, hasLength(1), reason: 'every edit is on the record');
    expect(after.audit.single.by, 'Dr Head');
    expect(after.audit.single.breach, isNotNull);

    // A day that has been worked: the edit is kept and rule 27 is named.
    final past = breachesText(await store.editSlot(
      schedule: after,
      date: dateKey(DateTime(2026, 11, 1)),
      slotIndex: 0,
      newDoctorId: 'doc-a',
      by: 'Dr Head',
    ));
    expect(past, contains('rule 27'),
        reason: 'a worked day is named, and the edit is not refused');
    expect(store.monthForDepartment('dept-ed', 2026, 11)!.days[
            dateKey(DateTime(2026, 11, 1))]![0].doctorId,
        'doc-a');
  });

  test('rule 75 - an approved month is edited by the department account', () async {
    // His decision of 28 December 2026: the rule is about WHO edits, not
    // whether an approved month may be edited at all. This build before that
    // refused every hand edit on an approved month because it had no identity
    // to ask; the identity exists now, so the question is asked.
    //
    // A department no account owns is the local case the app ships with: the
    // edit goes through and the month screen says the allowance out loud. An
    // owned department refuses a hand that is not the owner.
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = AppStore();
    final config = _department();
    await store.saveDepartment(config);
    final draft = _month(config, 2026, 11);
    await store.saveMonth('dept-ed', draft);
    final saved = store.monthForDepartment('dept-ed', 2026, 11)!;
    final date = dateKey(DateTime(2026, 11, 10));
    final approved = saved.copyWith(
        state: MonthState.approved,
        approvedBy: 'Dr Head',
        approvedAt: '2026-12-26T18:00:00+03:00');

    // No account owns this department: the hand edits, and the month stays
    // approved rather than sliding back to draft.
    final unclaimed = breachesText(await store.editSlot(
      schedule: approved,
      date: date,
      slotIndex: 1,
      newDoctorId: 'doc-a',
      by: 'Dr Head',
    ));
    expect(store.monthForDepartment('dept-ed', 2026, 11)!.days[date]![1]
        .doctorId, 'doc-a',
        reason: 'an unclaimed department stays editable: $unclaimed');
    expect(store.monthForDepartment('dept-ed', 2026, 11)!.state,
        MonthState.approved,
        reason: 'the edit does not un-approve a month the department signed');

    // The same department once an account owns it: a hand that is not that
    // account is refused, and a refused change leaves no record.
    final owned = config.copyWith(owner: 'account-owner');
    await store.saveDepartment(owned);
    final before = store.monthForDepartment('dept-ed', 2026, 11)!.audit.length;
    final refused = await store.editSlot(
      schedule: store.monthForDepartment('dept-ed', 2026, 11)!,
      date: date,
      slotIndex: 1,
      newDoctorId: 'doc-b',
      by: 'Dr Head',
    );
    expect(refused, isNotEmpty);
    expect(refused.first.rule, 0,
        reason: 'a refusal is not a rule: rule zero is never in the book');
    expect(refused.first.detail, contains('department account'));
    expect(store.monthForDepartment('dept-ed', 2026, 11)!.audit.length, before,
        reason: 'a refused change leaves no record');
    expect(store.monthForDepartment('dept-ed', 2026, 11)!.days[date]![1]
        .doctorId, 'doc-a',
        reason: 'the cell is exactly as the last accepted edit left it');
  });

  test('rule 66 - department settings versions', () async {
    // A save that changes the settings is a new version with its own date; the
    // version before it keeps the settings it was saved with; and a save that
    // changes nothing does not mint a version at all.
    //
    // The changes that make this fail: keeping one version instead of a list,
    // rewriting the old version with the new settings, or minting a version on
    // every save.
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = AppStore();
    final first = _department();
    await store.saveDepartment(first);
    expect(store.settingsHistoryFor('dept-ed'), hasLength(1));
    expect(store.settingsHistoryFor('dept-ed').single['version'], 1);

    final changed = first.copyWith(coverage: const {1: ['A', 'B*'], 3: ['A']});
    await store.saveDepartment(changed);
    final history = store.settingsHistoryFor('dept-ed');
    expect(history, hasLength(2));
    expect(history.map((e) => e['version']).toList(), [1, 2],
        reason: 'versions are successive, not overwritten');
    expect(history.every((e) => e['at'] != null), isTrue,
        reason: 'each version carries the date it took effect');

    final atOne = store.settingsAt('dept-ed', 1)!;
    expect((atOne['coverage'] as Map).keys.map((k) => '$k').toList(), ['1'],
        reason: 'the old version keeps the settings it was saved with');
    final atTwo = store.settingsAt('dept-ed', 2)!;
    expect((atTwo['coverage'] as Map).keys.length, 2);

    // A save with nothing changed in the settings is not a new version.
    await store.saveDepartment(store.departments.first);
    expect(store.settingsHistoryFor('dept-ed'), hasLength(2),
        reason: 'a save that changes nothing says nothing new');

    // A month carries the version it was built with.
    final version = store.departments.first.settingsVersion;
    final month = _month(store.departments.first, 2026, 12);
    expect(month.terms.settingsVersion, version,
        reason: 'the month is stored against the version it was built with');
  });
}
