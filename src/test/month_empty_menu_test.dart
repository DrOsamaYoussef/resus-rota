// The chevron menu, on the state that has no bar.
//
// His words, 2 January 2027: «بس القايمة تكون موجودة قبل توليد الشهر نفسه» - the
// menu must exist before the month is generated, not only after. Main's build
// instruction the same morning: the chevron appears in the empty state, Import
// an old roster is live, and Generate again, Delete this month and Printable
// page are drawn but disabled, because they act on a month that does not exist.
//
// This holds that: the chevron is on the empty screen, it opens, and only the
// import row can be pressed.

import 'dart:io';
import 'dart:typed_data';

import 'font_paths.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/shell.dart';

DepartmentConfig _department() => DepartmentConfig(
      id: 'dept-empty-menu',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: <int, List<String>>{
        for (var d = 1; d <= 7; d++) d: const ['A'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
      ],
      doctors: [
        for (var i = 1; i <= 3; i++)
          Doctor(id: 'doc-$i', name: 'Dr $i', targetShifts: 20),
      ],
      confirmedSteps: const {'hospital', 'codes', 'cover', 'limits', 'doctors'},
    );

bool _robotoLoaded = false;
bool _tajawalLoaded = false;
bool _iconsLoaded = false;

Future<void> _loadFonts() async {
  await loadGoldenFonts();
}

Future<void> _openEmptyMonth(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  final store = AppStore();
  await store.load();
  final config = _department();
  await store.saveDepartment(config);
  await store.setActiveDepartment(config.id);

  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(AppScope(
      store: store,
      child: const MaterialApp(
          debugShowCheckedModeBanner: false, home: HomeShell())));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Month'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(_loadFonts);

  testWidgets('with no month generated the chevron menu is on the screen',
      (tester) async {
    await _openEmptyMonth(tester);

    final chevron = find.byKey(const Key('month-menu-empty'));
    expect(chevron, findsOneWidget,
        reason: 'the menu must exist before the month is generated');

    // Both doors to the import stand together and neither covers the other.
    final door = find.byKey(const Key('month-import-empty'));
    expect(door, findsOneWidget,
        reason: 'the door under Generate stays, he approved it this morning');
    final a = tester.getRect(door);
    final b = tester.getRect(chevron);
    // ignore: avoid_print
    print('EMPTY STATE at 390x844: import button ${a.left},${a.top} '
        '${a.width}x${a.height}; chevron ${b.left},${b.top} '
        '${b.width}x${b.height}');
    expect(a.overlaps(b), isFalse, reason: 'the two doors do not fight');
    expect(b.right, lessThanOrEqualTo(390.0),
        reason: 'a chevron past the edge is a menu he cannot open');

    await tester.tap(chevron);
    await tester.pumpAndSettle();

    final items = tester
        .widgetList<PopupMenuItem<String>>(find.byType(PopupMenuItem<String>))
        .toList();
    // ignore: avoid_print
    print('EMPTY MENU ITEMS: '
        '${items.map((i) => '${i.value}:${i.enabled}').join(', ')}');
    expect(items.map((i) => i.value),
        containsAll(<String>['regenerate', 'import', 'delete', 'print']),
        reason: 'all four rows are drawn, not just the one that works');
    for (final item in items) {
      expect(item.enabled, item.value == 'import',
          reason: '${item.value} is '
              '${item.value == 'import' ? 'live' : 'disabled until a month exists'}');
    }

    await expectLater(find.byType(MaterialApp),
        matchesGoldenFile('ui_sweep/month-empty-menu-390.png'));
  });
}
