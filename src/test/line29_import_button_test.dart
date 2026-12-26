// Line 29, his words of 21 December 2026:
//
//   «فين زرار الاستيراد»
//
// The import lived only inside the chevron's menu on the Month screen. At the
// phone width he uses (344x882) there was no import button on the screen at
// all: you had to guess that a chevron labelled with a down arrow held it.
// It is a button of its own now, beside Approve, and these tests hold it there.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/month.dart';

MonthSchedule _draftMonth() => MonthSchedule(
      year: 2026,
      month: 12,
      days: {
        '2026-12-01': [Slot(code: 'A', doctorId: 'doc-alpha')],
      },
      report: const GenerationReport(required: 1, filled: 1),
      state: MonthState.draft,
    );

Future<void> _pump(WidgetTester tester, {VoidCallback? onImport}) async {
  SharedPreferences.setMockInitialValues({});
  final store = AppStore();
  await store.load();
  await tester.binding.setSurfaceSize(const Size(344, 882));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(AppScope(
    store: store,
    child: MaterialApp(
        home: MonthPage(
            schedule: _draftMonth(), embedded: true, onImport: onImport)),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('at 344 wide the import button is on the screen, not in the menu',
      (tester) async {
    await _pump(tester, onImport: () {});

    final button = find.byKey(const Key('month-import'));
    expect(button, findsOneWidget,
        reason: 'the import is a button on the Month screen');

    final rect = tester.getRect(button);
    // Measured, not assumed: the numbers this test holds the button to.
    print('IMPORT BUTTON at 344x882: left ${rect.left} right ${rect.right} '
        'top ${rect.top} width ${rect.width} height ${rect.height}');
    expect(rect.left, greaterThanOrEqualTo(0.0));
    expect(rect.right, lessThanOrEqualTo(344.0),
        reason: 'a button past the right edge is a button he cannot see');
    expect(rect.width, greaterThanOrEqualTo(44.0),
        reason: 'and it has to be big enough to hit with a thumb');
    expect(rect.height, greaterThanOrEqualTo(44.0));

    // The chevron menu still holds its own items; none of them is on screen
    // until the menu is opened. The import button is, which is the difference.
    expect(find.byType(PopupMenuItem<String>), findsNothing);
  });

  testWidgets('tapping it starts the import without opening the menu',
      (tester) async {
    var imports = 0;
    await _pump(tester, onImport: () => imports++);

    await tester.tap(find.byKey(const Key('month-import')));
    await tester.pumpAndSettle();

    expect(imports, 1, reason: 'one tap, one import');
    expect(find.byType(PopupMenuItem<String>), findsNothing,
        reason: 'and it did not have to open the chevron to do it');
  });

  testWidgets('with nothing to import there is no button', (tester) async {
    await _pump(tester);

    expect(find.byKey(const Key('month-import')), findsNothing,
        reason: 'a button that does nothing is worse than no button');
    expect(find.byKey(const Key('month-menu')), findsOneWidget,
        reason: 'the menu itself stays');
  });
}
