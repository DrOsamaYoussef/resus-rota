import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/model/review.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/setup.dart';

/// Item 3 of the readiness list he set on 23 December 2026: editing.
///
/// Three behaviours he named, and the test that would have caught each one
/// missing:
///   * leave added retrospectively reaches the month, not only from today;
///   * the doctors editor stays usable while the keyboard is up, so the field
///     he is typing in is not the thing the keyboard covers;
///   * the leave date picker can reach a date before today, because that is
///     where a leave that already started begins.
///
/// These are written against the behaviour he asked for, not against what the
/// code does today: on the tree they were added to, the first and the third
/// fail, and that failure is the point - it names the gap in a place the gate
/// reads instead of in a conversation.
void main() {
  DepartmentConfig department() => const DepartmentConfig(
        id: 'dept-edit',
        name: 'Emergency Department',
        hospital: 'Example Hospital',
        headName: 'Dr Head',
        weekendDays: [6, 7],
        coverage: {
          1: ['A'],
          2: ['A'],
          3: ['A'],
          4: ['A'],
          5: ['A'],
          6: ['A'],
          7: ['A'],
        },
        shiftCodes: [
          ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
        ],
        doctors: [
          Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
        ],
      );

  Future<AppStore> freshStore() async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveConfig(department());
    return store;
  }

  String key(DateTime d) => '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  DateTime dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  test('a leave that starts yesterday reaches the doctor, not only from today',
      () async {
    final store = await freshStore();
    final now = DateTime.now();
    final today = dayOnly(now);
    final yesterday = today.subtract(const Duration(days: 1));
    final tomorrow = today.add(const Duration(days: 1));

    await store.addRequest(RosterRequest(
      id: 'req-leave-past',
      kind: RequestKind.leave,
      byDoctorId: 'doc-one',
      month: key(today).substring(0, 7),
      createdAt: now.toIso8601String(),
      targetFrom: key(yesterday),
      targetTo: key(tomorrow),
      state: RequestState.awaitingHead,
      reason: 'fell ill yesterday and told the head today',
    ));

    final answer =
        await store.answerRequest('req-leave-past', accepted: true, reason: '');
    expect(answer, isNotNull);

    // He asked for three days. A leave added retrospectively is still the three
    // days he was away: the month reads the days, and it cannot read a day the
    // department does not carry.
    expect(answer!.past, 0,
        reason: 'no day of an accepted leave may be dropped for being in the '
            'past: a leave entered today that began yesterday is three days, '
            'not two');
    final doctor = store.config!.doctorById('doc-one')!;
    expect(doctor.unavailableDates, contains(key(yesterday)),
        reason: 'yesterday has to be leave in the department the month reads, '
            'or the roster still shows him working a day he was away');
  });

  testWidgets('the leave date picker can reach a date before today',
      (tester) async {
    final store = await freshStore();
    await tester.pumpWidget(AppScope(
      store: store,
      child: const MaterialApp(home: SetupPage()),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Tab).at(4));
    await tester.pumpAndSettle();

    // The leave button on the doctor's row opens the range dialog; the first
    // date in it is the day the leave starts.
    await tester.tap(find.byIcon(Icons.beach_access_outlined).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(OutlinedButton).first);
    await tester.pumpAndSettle();

    final picker =
        tester.widget<DatePickerDialog>(find.byType(DatePickerDialog));
    final yesterday =
        dayOnly(DateTime.now()).subtract(const Duration(days: 1));
    expect(picker.firstDate.isAfter(yesterday), isFalse,
        reason: 'the picker starts at today, so a leave that began yesterday '
            'cannot be entered at all: firstDate must reach back past today');
  });

  testWidgets('the doctor editor stays usable while the keyboard is up',
      (tester) async {
    final store = await freshStore();

    // A phone 390 wide and 844 tall - the width the app's own tests use - with
    // a 300 px keyboard open. 400 was tried first and failed on the app bar's
    // own overflow before it ever reached the keyboard; that defect has its own
    // test in setup_layout_test.dart.
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(AppScope(
      store: store,
      child: const MaterialApp(home: SetupPage()),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Tab).at(4));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_outlined).first);
    await tester.pumpAndSettle();

    // The head taps the name field: that is when the keyboard comes up.
    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();

    final field = tester.getRect(find.byType(TextField).first);
    const visibleBottom = 844.0 - 300.0;
    expect(field.bottom, lessThanOrEqualTo(visibleBottom),
        reason: 'the keyboard covers the bottom 300 px; the field the head is '
            'typing in must stay above it, or he types into a field he cannot '
            'see');
  });
}
