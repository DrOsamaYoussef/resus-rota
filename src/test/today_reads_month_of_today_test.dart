import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/shell.dart';

/// Today reads the month that holds today, not the month the bar is on.
///
/// Measured on the published build at 390 on 27 December: the bar opened on
/// February 2027 (the last month stored), On duty said "No shift is set for
/// today" and the seven-day strip was all dashes, while December 2026 was
/// approved and carried the shift. The bar still moves the month; only Today's
/// two answering cards changed their source.
void main() {
  DepartmentConfig department() => const DepartmentConfig(
        id: 'dept-today-month',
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

  Future<AppStore> storeWithTwoApprovedMonths() async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    final config = department();
    await store.saveDepartment(config);
    await store.setActiveDepartment(config.id);
    final engine = RosterEngine(config, seed: 202702);
    // The month that holds today, stored first, and a different month stored
    // last: the bar opens on the last month stored, which is the state the app
    // opens in after a month is built. These two months used to be fixed at
    // December 2026 and February 2027, so `days[today]` was null on every date
    // outside them - the test failed on 2 January 2027 because today sat in
    // neither month, which is the fixture's fault and not the screen's.
    final now = DateTime.now();
    final holding = DateTime(now.year, now.month);
    final other = DateTime(now.year, now.month + 1);
    for (final m in [holding, other]) {
      await store.saveMonthForActive(engine.generate(m.year, m.month));
      await store.approveActive(store.monthFor(m.year, m.month)!,
          overrideReason: 'test fixture');
    }
    return store;
  }

  testWidgets('with the bar on February, Today still shows the December shift',
      (tester) async {
    final store = await storeWithTwoApprovedMonths();
    final now = DateTime.now();
    final other = DateTime(now.year, now.month + 1);
    expect(store.monthFor(now.year, now.month)?.isApproved, isTrue);
    expect(store.monthFor(other.year, other.month)?.isApproved, isTrue);

    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
        AppScope(store: store, child: const MaterialApp(home: HomeShell())));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // The store's month in hand is February (the last one stored), which is
    // the state the app opens in after a month is built. The bar no longer
    // shows it - it names the month that holds today, and
    // today_bar_names_today_test.dart holds that - so what is asserted here is
    // the card, which is what this test is about.

    // The doctor on duty today, read from the month that holds today.
    final holding = store.monthFor(now.year, now.month)!;
    final todayKey = dateKey(now);
    final onToday = holding.days[todayKey]!
        .firstWhere((slot) => slot.doctorId != null)
        .doctorId!;
    final name = store
        .activeDepartment!.doctors
        .firstWhere((d) => d.id == onToday)
        .name;
    expect(find.text(name), findsWidgets,
        reason: 'Today reads the month holding today, not the month in hand');
    expect(find.text('On duty'), findsOneWidget);
  });
}
