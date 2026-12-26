import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/today.dart';

/// Does Today re-read the clock when the app comes back from sleep?
///
/// The ticker is a Timer inside the screen's State: it fires while the screen is
/// mounted and the app is running. A phone asleep from 20:30 to 08:05 fires no
/// timers, so the question is whether anything on resume asks the clock again.
/// Three tests: resume alone across a shift boundary, the same resume with the
/// ticker's next minute (so the timer path is still shown to work), and resume
/// across midnight, where the day itself changes.
void main() {
  Future<AppStore> freshStore() async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    return store;
  }

  DepartmentConfig department() => const DepartmentConfig(
        id: 'dept-today',
        name: 'Emergency Department',
        hospital: 'Example Hospital',
        headName: 'Dr Head',
        weekendDays: [6, 7],
        coverage: {
          1: ['A', 'N'],
          2: ['A', 'N'],
          3: ['A', 'N'],
          4: ['A', 'N'],
          5: ['A', 'N'],
          6: ['A', 'N'],
          7: ['A', 'N'],
        },
        shiftCodes: [
          ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
          ShiftCode(code: 'N', startMin: 20 * 60, endMin: 8 * 60, label: 'Night'),
        ],
        doctors: [
          Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
          Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
          Doctor(id: 'doc-three', name: 'Dr Three', targetShifts: 14),
          Doctor(id: 'doc-four', name: 'Dr Four', targetShifts: 14),
        ],
      );

  MonthSchedule month() =>
      RosterEngine(department(), seed: 202702).generate(2026, 12);

  Widget host(AppStore store, MonthSchedule schedule, DateTime Function() now) =>
      AppScope(
        store: store,
        child: MaterialApp(
          home: Scaffold(
            body: TodayScreen(
              header: const SizedBox.shrink(),
              store: store,
              config: department(),
              schedule: schedule,
              now: now,
            ),
          ),
        ),
      );

  String nowCode(WidgetTester tester) =>
      tester.widget<NowShiftRow>(find.byKey(const Key('on-duty-now'))).code;

  testWidgets('a resume across the shift boundary marks the shift that is '
      'running now', (tester) async {
    final store = await freshStore();
    final schedule = month();
    var clock = DateTime(2026, 12, 15, 20, 30);

    await tester.pumpWidget(host(store, schedule, () => clock));
    await tester.pump();
    expect(nowCode(tester), 'N', reason: '20:30 is inside the night shift');

    // The phone sleeps through the night and the app is brought back at 08:05.
    // No frames and no timer fires happen in between: this is the case the
    // ticker cannot cover, because a suspended app runs no timers.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    clock = DateTime(2026, 12, 16, 8, 5);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    expect(nowCode(tester), 'A',
        reason: 'after a resume at 08:05 the day shift is the one running, and '
            'the row must say so without waiting for a timer that a sleeping '
            'phone never fires');
  });

  testWidgets('the same resume, with the ticker minute allowed to pass, marks '
      'the running shift', (tester) async {
    final store = await freshStore();
    final schedule = month();
    var clock = DateTime(2026, 12, 15, 20, 30);

    await tester.pumpWidget(host(store, schedule, () => clock));
    await tester.pump();
    expect(nowCode(tester), 'N');

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    clock = DateTime(2026, 12, 16, 8, 5);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(minutes: 1));

    expect(nowCode(tester), 'A',
        reason: 'one tick after the resume is enough for the screen to re-read '
            'the clock');
  });

  testWidgets('a resume across midnight shows the new day, not the previous '
      "day's rows with a fresh halo", (tester) async {
    final store = await freshStore();
    final schedule = month();
    // This test needs two DIFFERENT doctors on the two nights, or it cannot tell
    // the old day's rows from the new day's. That is a property of the fixture,
    // not of the engine: a generated month may put the same doctor on both, and
    // a test that leaned on a seed for it would break whenever the placement
    // changed for a reason that has nothing to do with the screen. The two
    // nights are arranged here, and the engine is asked for nothing.
    final fifteenth = schedule.days['2026-12-15']!;
    final sixteenth = schedule.days['2026-12-16']!;
    final night15 = fifteenth.firstWhere((s) => s.code == 'N');
    final night16 = sixteenth.firstWhere((s) => s.code == 'N');
    if (night15.doctorId == night16.doctorId) {
      for (final other in sixteenth) {
        if (other.code == 'N' || other.doctorId == null) continue;
        final held = other.doctorId;
        other.doctorId = night16.doctorId;
        night16.doctorId = held;
        break;
      }
    }
    var clock = DateTime(2026, 12, 15, 23, 40);

    await tester.pumpWidget(host(store, schedule, () => clock));
    await tester.pump();

    final l = L10n.of(tester.element(find.byType(TodayScreen)));
    String nameOf(String? id) =>
        department().doctors.firstWhere((d) => d.id == id).name;
    String nightOn(String dayKey) => nameOf(
        schedule.days[dayKey]!.firstWhere((s) => s.code == 'N').doctorId);

    final nightOfFifteenth = nightOn('2026-12-15');
    final nightOfSixteenth = nightOn('2026-12-16');
    expect(nightOfFifteenth, isNot(equals(nightOfSixteenth)),
        reason: 'the two days must put different doctors on the night shift, or '
            'this test cannot tell the old rows from the new ones');

    // The approved 21 December design writes the weekday with the date
    // ("Mon 4 January"), so the screen shows both and the test looks for both.
    final day = DateTime(2026, 12, 15);
    expect(find.text('${l.weekdayShort(day.weekday)} ${l.dayDate(day)}'),
        findsOneWidget);
    expect(nowCode(tester), 'N');
    expect(
        tester.widget<NowShiftRow>(find.byKey(const Key('on-duty-now'))).doctor,
        nightOfFifteenth);
    // The seven-day strip starts at today, so its last cell is the 21st.
    expect(find.text(l.digits('22')), findsNothing);

    // Asleep from 23:40 to 00:10: the day itself changes.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    clock = DateTime(2026, 12, 16, 0, 10);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    final nextDay = DateTime(2026, 12, 16);
    expect(
        find.text('${l.weekdayShort(nextDay.weekday)} ${l.dayDate(nextDay)}'),
        findsOneWidget,
        reason: 'the card must be headed with the day it is now');
    expect(find.text('${l.weekdayShort(day.weekday)} ${l.dayDate(day)}'),
        findsNothing,
        reason: "the previous day's card must be gone");
    expect(find.text(l.digits('22')), findsOneWidget,
        reason: 'the seven-day strip must start at the new day, so it now runs '
            'to the 22nd');
    final row = tester.widget<NowShiftRow>(find.byKey(const Key('on-duty-now')));
    expect(row.code, 'N');
    expect(row.doctor, nightOfSixteenth,
        reason: "the halo must sit on the new day's night row, not yesterday's");
  });
}

