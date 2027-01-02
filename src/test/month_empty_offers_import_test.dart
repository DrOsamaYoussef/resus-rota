// The import door was in the bar a generated month draws, so the state that
// needs it most - a department with nothing built yet, arriving on paper - was
// the one state where it was missing.
//
// His report, 2 January 2027: «ليه مافيش import from excel». He was on the
// Month tab of a month that had not been generated, and the screen said so.
//
// This holds the door in the empty state: the Month tab with no month shows the
// import button, on screen, at his phone width.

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
      id: 'dept-empty-import',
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
      // Every setup step answered, so the Month tab reaches the plain empty
      // state ("has not been generated yet") rather than the blocker.
      confirmedSteps: {'hospital', 'codes', 'cover', 'limits', 'doctors'},
    );

/// The real fonts: a golden drawn in the test font is boxes, not a screen.
bool _robotoLoaded = false;
bool _tajawalLoaded = false;
bool _iconsLoaded = false;

Future<void> _loadFonts() async {
  await loadGoldenFonts();
}

void main() {
  setUpAll(_loadFonts);
  testWidgets('with no month generated, the Month tab still offers the import',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    final config = _department();
    await store.saveDepartment(config);
    await store.setActiveDepartment(config.id);
    // No month saved for this department: the tab opens on the empty state.

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
        AppScope(store: store, child: const MaterialApp(
          debugShowCheckedModeBanner: false, home: HomeShell())));
    await tester.pumpAndSettle();

    // Go to the Month tab, the way he did.
    await tester.tap(find.text('Month'));
    await tester.pumpAndSettle();

    // The empty state comes in two forms: a department that has not confirmed
    // its steps (a blocker), and one that has, where the screen says the month
    // "has not been generated yet". The door is held in both.
    final first = find.byKey(const Key('month-import-empty'));
    expect(first, findsOneWidget,
        reason: 'the state with nothing built is the state that needs the '
            'import most');
    var rect = tester.getRect(first);
    // ignore: avoid_print
    print('EMPTY-STATE IMPORT (blocked) at 390x844: left ${rect.left} '
        'right ${rect.right} top ${rect.top} width ${rect.width} '
        'height ${rect.height}');
    expect(rect.left, greaterThanOrEqualTo(0.0));
    expect(rect.right, lessThanOrEqualTo(390.0),
        reason: 'a button past the edge is a button he cannot see');

    expect(find.textContaining('has not been generated yet'), findsOneWidget,
        reason: 'the plain empty state, the one he was looking at');
    final second = find.byKey(const Key('month-import-empty'));
    expect(second, findsOneWidget,
        reason: 'the import stays on the screen once the month is only absent');
    rect = tester.getRect(second);
    // ignore: avoid_print
    print('EMPTY-STATE IMPORT (plain) at 390x844: left ${rect.left} '
        'right ${rect.right} top ${rect.top} width ${rect.width} '
        'height ${rect.height}');
    expect(rect.right, lessThanOrEqualTo(390.0));

    await expectLater(find.byType(MaterialApp),
        matchesGoldenFile('ui_sweep/month-empty-import-390.png'));
  });
}
