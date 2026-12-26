import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/today.dart';

/// Today: the empty state, the fold, the now mark, the halo and the clock.
///
/// Every assertion here names a thing that was wrong, or that can only be shown
/// by running: a screen that says "0 requests", a halo that is a static tint, a
/// mark that stays on a shift that ended, a layout that only works at one width.
void main() {
  Future<AppStore> freshStore() async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    return store;
  }

  /// Two codes, four doctors, two posts a day: small enough to generate in a
  /// test and large enough that the engine fills it, so a day really has rows.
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

  void sizeTo(WidgetTester tester, double w, double h) {
    tester.view.physicalSize = Size(w, h);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  Widget host(AppStore store, {MonthSchedule? schedule, DateTime Function()? now}) =>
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

  testWidgets('a month that has not been built is one line and nothing else',
      (tester) async {
    final store = await freshStore();
    await tester.pumpWidget(host(store));
    await tester.pump();

    expect(find.text('This month has not been built yet.'), findsWidgets);
    // Nothing that belongs to another screen, and no zero.
    expect(find.text('Generate'), findsNothing);
    expect(find.text('Regenerate'), findsNothing);
    expect(find.text('Start setup'), findsNothing);
    expect(find.textContaining('0 requests'), findsNothing);
  });

  testWidgets('the line survives the fold: 344 wide, then 673 wide',
      (tester) async {
    final store = await freshStore();

    sizeTo(tester, 344, 882);
    await tester.pumpWidget(host(store));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('This month has not been built yet.'), findsWidgets);

    tester.view.physicalSize = const Size(673, 841);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('This month has not been built yet.'), findsWidgets);
  });

  testWidgets('the loaded screen lays out at both widths', (tester) async {
    final store = await freshStore();
    final schedule = month();

    sizeTo(tester, 344, 882);
    await tester.pumpWidget(host(store,
        schedule: schedule, now: () => DateTime(2026, 12, 15, 9, 0)));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('On duty'), findsOneWidget);

    tester.view.physicalSize = const Size(673, 841);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('On duty'), findsOneWidget);
  });

  testWidgets('exactly one row reports itself as now, and it is the shift whose '
      'window holds the clock', (tester) async {
    final store = await freshStore();
    final schedule = month();

    // 09:00 is inside the day shift and outside the night shift.
    await tester.pumpWidget(host(store,
        schedule: schedule, now: () => DateTime(2026, 12, 15, 9, 0)));
    await tester.pump();

    final now = find.byKey(const Key('on-duty-now'));
    expect(now, findsOneWidget);
    final row = tester.widget<NowShiftRow>(now);
    expect(row.code, 'A',
        reason: 'the clock is inside the day shift, so the day shift is now');
  });

  testWidgets('the halo breathes: its shadow alpha moves', (tester) async {
    final store = await freshStore();
    final schedule = month();

    await tester.pumpWidget(host(store,
        schedule: schedule, now: () => DateTime(2026, 12, 15, 9, 0)));
    await tester.pump();

    double alphaOf() {
      final container = tester.widget<Container>(find
          .descendant(
            of: find.byKey(const Key('on-duty-now')),
            matching: find.byType(Container),
          )
          .first);
      final decoration = container.decoration! as BoxDecoration;
      return decoration.boxShadow!.first.color.a;
    }

    final before = alphaOf();
    await tester.pump(const Duration(milliseconds: 1000));
    final after = alphaOf();

    expect(after, isNot(equals(before)),
        reason: 'a halo that does not move is a static tint, not a halo');
  });

  testWidgets('the mark moves when the clock crosses the shift boundary',
      (tester) async {
    final store = await freshStore();
    final schedule = month();
    var clock = DateTime(2026, 12, 15, 9, 0);

    await tester.pumpWidget(host(store, schedule: schedule, now: () => clock));
    await tester.pump();
    expect(tester.widget<NowShiftRow>(find.byKey(const Key('on-duty-now'))).code,
        'A');

    // 20:30 is inside the night shift, which started at 20:00.
    clock = DateTime(2026, 12, 15, 20, 30);
    // A zero-duration pump rebuilds nothing, so the screen never re-reads the
    // clock: it re-reads it on the one-minute ticker it starts in initState.
    // Advance the ticker by the minute it waits for; the mark moves on that
    // frame. The clock is a value the screen asks for, not a stream it listens
    // to, so nothing else can tell it the hour changed.
    await tester.pump(const Duration(minutes: 1));
    expect(tester.widget<NowShiftRow>(find.byKey(const Key('on-duty-now'))).code,
        'N');
  });

  testWidgets('the minute ticker is cancelled when the screen goes away',
      (tester) async {
    final store = await freshStore();
    await tester.pumpWidget(host(store));
    await tester.pump();

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(minutes: 2));
    expect(tester.takeException(), isNull);
  });
}
