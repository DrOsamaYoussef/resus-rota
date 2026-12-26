import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/model/review.dart';
import 'package:resus_rota/src/store/roster_store.dart';
import 'package:resus_rota/src/store/store.dart';

/// Item 68: a doctor asks for a period, the head answers, and the month takes
/// the leave by itself. These are behaviour tests: what the table holds after
/// the answer, not what a screen says.

DepartmentConfig _example() => DepartmentConfig.fromJson(jsonDecode(
    File('assets/fixtures/example_department.json').readAsStringSync()));

Future<AppStore> _store() async {
  SharedPreferences.setMockInitialValues({});
  final store = AppStore();
  await store.load();
  await store.saveDepartment(_example());
  await store.setActiveDepartment('example-department');
  return store;
}

RosterRequest _leave(String from, String to, {String doctor = 'd1'}) =>
    RosterRequest(
      id: 'req-leave',
      kind: RequestKind.leave,
      byDoctorId: doctor,
      month: from.substring(0, 7),
      state: RequestState.awaitingHead,
      createdAt: '2026-12-01T00:00:00Z',
      targetFrom: from,
      targetTo: to,
    );

/// The month as a plain map, so a comparison says exactly what changed.
String _grid(MonthSchedule month) => jsonEncode({
      for (final key in month.days.keys.toList()..sort())
        key: [
          for (final slot in month.days[key]!)
            {'code': slot.code, 'doctor': slot.doctorId}
        ],
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('an accepted leave rebuilds the month it lands in, by itself', () async {
    final store = await _store();
    final built = await store.generateMonth(year: 2027, month: 1);
    expect(built.ok, isTrue, reason: built.blockedKey ?? built.errorKey ?? '');
    final before = store.monthForDepartment('example-department', 2027, 1)!;
    expect(before.days, isNotEmpty);

    await store.addRequest(_leave('2027-01-12', '2027-01-13'));
    final answer =
        await store.answerRequest('req-leave', accepted: true, reason: 'ok');

    expect(answer, isNotNull);
    expect(answer!.moved, 2);
    expect(answer.past, 0);
    expect(answer.months.single.year, 2027);
    expect(answer.months.single.month, 1);
    expect(answer.months.single.state, LeaveMonthState.rebuilt);

    final after = store.monthForDepartment('example-department', 2027, 1)!;
    for (final day in const ['2027-01-12', '2027-01-13']) {
      for (final slot in after.days[day] ?? const <Slot>[]) {
        expect(slot.doctorId, isNot('d1'),
            reason: 'd1 is on leave on $day and must hold nothing there');
      }
    }
    // The leave is on the doctor, where the leave table and the printed page
    // read it from.
    final doctor = store.activeDepartment!.doctorById('d1')!;
    expect(doctor.leave.single.from, '2027-01-12');
    expect(doctor.leave.single.to, '2027-01-13');
    expect(doctor.unavailableDates, contains('2027-01-13'));
    // Every day of the month is still there: a rebuild is not a truncation.
    expect(after.days.keys.toSet(), before.days.keys.toSet());
  });

  test('an approved month is a record and is left exactly as it stood',
      () async {
    final store = await _store();
    await store.generateMonth(year: 2027, month: 1);
    final month = store.monthForDepartment('example-department', 2027, 1)!;
    final approved = await store.approveMonth('example-department', month,
        overrideReason: 'test approval');
    expect(approved.approved, isTrue);
    final before =
        _grid(store.monthForDepartment('example-department', 2027, 1)!);

    await store.addRequest(_leave('2027-01-12', '2027-01-13'));
    final answer =
        await store.answerRequest('req-leave', accepted: true, reason: 'ok');

    expect(answer!.months.single.state, LeaveMonthState.approved);
    expect(_grid(store.monthForDepartment('example-department', 2027, 1)!),
        before);
    // The leave is still recorded on the doctor: it is the table that is a
    // record, not the request that is dropped.
    expect(store.activeDepartment!.doctorById('d1')!.leave, isNotEmpty);
  });

  test('a month carrying hand edits is not rebuilt behind the head', () async {
    final store = await _store();
    await store.generateMonth(year: 2027, month: 1);
    final month = store.monthForDepartment('example-department', 2027, 1)!;
    final day = month.days.keys.firstWhere(
        (key) => month.days[key]!.any((slot) => slot.doctorId != null));
    final index = month.days[day]!
        .indexWhere((slot) => slot.doctorId != null && slot.doctorId != 'd2');
    expect(index, isNonNegative);
    await store.editSlot(
      schedule: month,
      date: day,
      slotIndex: index,
      newDoctorId: 'd2',
      by: 'head',
    );
    final edited = store.monthForDepartment('example-department', 2027, 1)!;
    expect(edited.audit, isNotEmpty);
    final before = _grid(edited);

    await store.addRequest(_leave('2027-01-12', '2027-01-13'));
    final answer =
        await store.answerRequest('req-leave', accepted: true, reason: 'ok');

    expect(answer!.months.single.state, LeaveMonthState.keptEdits);
    expect(_grid(store.monthForDepartment('example-department', 2027, 1)!),
        before);
  });

  test('a month that was never built says so and changes nothing', () async {
    final store = await _store();
    await store.addRequest(_leave('2027-03-08', '2027-03-09'));
    final answer =
        await store.answerRequest('req-leave', accepted: true, reason: 'ok');
    expect(answer!.months.single.state, LeaveMonthState.notBuilt);
    expect(store.monthForDepartment('example-department', 2027, 3), isNull);
    expect(store.activeDepartment!.doctorById('d1')!.leave, isNotEmpty);
  });

  test('a refused leave changes no day and records nothing on the doctor',
      () async {
    final store = await _store();
    await store.generateMonth(year: 2027, month: 1);
    final before =
        _grid(store.monthForDepartment('example-department', 2027, 1)!);
    await store.addRequest(_leave('2027-01-12', '2027-01-13'));
    final answer =
        await store.answerRequest('req-leave', accepted: false, reason: 'no');
    expect(answer, isNull);
    expect(store.activeDepartment!.doctorById('d1')!.leave, isEmpty);
    expect(_grid(store.monthForDepartment('example-department', 2027, 1)!),
        before);
  });

  test('a period that crosses a month end rebuilds both months', () async {
    final store = await _store();
    expect((await store.generateMonth(year: 2027, month: 1)).ok, isTrue);
    expect((await store.generateMonth(year: 2027, month: 2)).ok, isTrue);
    await store.addRequest(_leave('2027-01-30', '2027-02-02'));
    final answer =
        await store.answerRequest('req-leave', accepted: true, reason: 'ok');
    expect(answer!.months.map((m) => m.month), [1, 2]);
    expect(
        answer.months.every((m) => m.state == LeaveMonthState.rebuilt), isTrue);
    for (final entry in {
      '2027-01-30': 1,
      '2027-01-31': 1,
      '2027-02-01': 2,
      '2027-02-02': 2,
    }.entries) {
      final month =
          store.monthForDepartment('example-department', 2027, entry.value)!;
      for (final slot in month.days[entry.key] ?? const <Slot>[]) {
        expect(slot.doctorId, isNot('d1'),
            reason: 'd1 is on leave on ${entry.key}');
      }
    }
  });
}
