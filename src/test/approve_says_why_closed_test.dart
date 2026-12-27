import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/month.dart';

/// A dimmed Approve with nothing beside it is a button that looks broken.
///
/// On an approved month the button is disabled by design - a closed month is
/// not approved twice - and it said nothing about why. The line under it now
/// names the day and the head who closed it.
void main() {
  DepartmentConfig department() => DepartmentConfig(
        id: 'dept-closed',
        name: 'Emergency Department',
        hospital: 'Example Hospital',
        headName: 'Dr Head',
        weekendDays: const [6, 7],
        coverage: <int, List<String>>{
          for (var d = 1; d <= 7; d++) d: const ['A', 'N'],
        },
        shiftCodes: const [
          ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
          ShiftCode(code: 'N', startMin: 20 * 60, endMin: 8 * 60, label: 'Night'),
        ],
        doctors: [
          for (var i = 1; i <= 4; i++)
            Doctor(id: 'doc-$i', name: 'Dr $i', targetShifts: 14),
        ],
      );

  Future<AppStore> closedMonthStore() async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    final config = department();
    await store.saveDepartment(config);
    await store.setActiveDepartment(config.id);
    await store.saveMonthForActive(
        RosterEngine(config, seed: 202702).generate(2026, 12));
    await store.approveActive(store.monthFor(2026, 12)!,
        overrideReason: 'test fixture');
    return store;
  }

  testWidgets('an approved month says why Approve is dim', (tester) async {
    final store = await closedMonthStore();
    final month = store.monthFor(2026, 12)!;
    expect(month.state, MonthState.approved);

    tester.view.physicalSize = const Size(1280, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(AppScope(
      store: store,
      child: MaterialApp(home: MonthPage(schedule: month, embedded: true)),
    ));
    await tester.pumpAndSettle();

    final approve = find.byKey(const Key('approve-month'));
    expect(approve, findsOneWidget);
    expect(tester.widget<FilledButton>(approve).onPressed, isNull,
        reason: 'a closed month is not approved twice');

    final reason = find.byKey(const Key('approve-reason'));
    expect(reason, findsOneWidget,
        reason: 'the dim button has to say why it is dim');
    final text = tester.widget<Text>(reason).data!;
    expect(text.contains('Dr Head') || text.contains('Dr. Head'), isTrue,
        reason: 'the head who closed it is named: $text');
  });
}
