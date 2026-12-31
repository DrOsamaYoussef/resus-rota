// A tap on a day in the seven-day strip opens that day's month.
//
// Reported on 31 December 2026, the last day of the month: tapping a day in the
// strip opened January 2027 instead of the December day the reader pressed. The
// strip reaches past the end of the month in hand, so at the end of a month the
// two can disagree - and the screen the tap opens is the answer to the tap.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/app.dart';
import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';

DepartmentConfig _department() => DepartmentConfig(
      id: 'dept-strip',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [5, 6],
      coverage: const {
        1: ['A'],
        2: ['A'],
        3: ['A'],
        4: ['A'],
        5: ['A'],
        6: ['A'],
        7: ['A'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
      ],
      rules: const DeptRules(),
      doctors: const [Doctor(id: 'd1', name: 'Dr One', targetShifts: 31)],
    );

MonthSchedule _december() => MonthSchedule(
      year: 2026,
      month: 12,
      days: {
        for (var d = 1; d <= 31; d++)
          '2026-12-${d.toString().padLeft(2, '0')}': [Slot(code: 'A', doctorId: 'd1')],
      },
      report: const GenerationReport(required: 31, filled: 31),
      state: MonthState.approved,
      solverVersion: 'ortools-9.15.6755/cpsat-1',
    );

/// The real fonts, so the picture is one a person can read: a strip of blocks is
/// a fact about the test and is not evidence of anything.
Future<void> _loadFonts() async {
  const dirs = [
    '/workspace/sdk/flutter/bin/cache/artifacts/material_fonts',
    '/workspace/toolchain/flutter/bin/cache/artifacts/material_fonts',
  ];
  for (final dir in dirs) {
    if (!Directory(dir).existsSync()) continue;
    final loader = FontLoader('Roboto');
    for (final file in ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf']) {
      final path = '$dir/$file';
      if (!File(path).existsSync()) continue;
      loader.addFont(Future.value(ByteData.view(File(path).readAsBytesSync().buffer)));
    }
    await loader.load();
    break;
  }
  final tajawal = FontLoader('Tajawal');
  for (final file in ['assets/fonts/Tajawal-Regular.ttf', 'assets/fonts/Tajawal-Bold.ttf']) {
    if (!File(file).existsSync()) continue;
    tajawal.addFont(Future.value(ByteData.view(File(file).readAsBytesSync().buffer)));
  }
  await tajawal.load();
  final icons = File(
      '/workspace/sdk/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) {
    final iconLoader = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.view(icons.readAsBytesSync().buffer)));
    await iconLoader.load();
  }
}

void main() {
  setUpAll(_loadFonts);
  testWidgets('the day pressed is the day opened, at the end of a month',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveDepartment(_department());
    await store.setActiveDepartment('dept-strip');
    await store.saveMonthForActive(_december());
    // An approved month, because that is the state the strip is read in and the
    // state the reader was in when he pressed the day.
    final saved = store.monthFor(2026, 12) ?? _december();
    final outcome = await store.approveMonth('dept-strip', saved,
        overrideReason: 'the strip is what this test reads, not the numbers');
    expect(outcome.approved, isTrue, reason: 'the month the strip is read on');

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ResusRotaApp(store: store));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2800));

    // Today, on the last day of December 2026: the strip's first cell is the
    // 31st and it belongs to the month on screen.
    expect(find.text('December 2026'), findsWidgets,
        reason: 'Today opens on the month in hand');

    // The strip's own cell for the 31st: the last '31' in the tree, not the
    // one in the "Thu 31 December" line above it.
    // No golden here on purpose: the On duty card prints the current time to
    // the minute, so a picture of this screen differs on every run and a golden
    // would fail for a reason that has nothing to do with the strip.
    expect(find.text('January'), findsWidgets,
        reason: 'the cells past the end of the month say which month they are in');

    final cell = find.text('31').last;
    expect(cell, findsOneWidget, reason: 'the strip carries the 31st');
    await tester.tap(cell);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('December 2026'), findsWidgets,
        reason: 'the month of the day pressed, not the next one');
    expect(find.text('January 2027'), findsNothing,
        reason: 'a tap on the 31st must not open the next month');
  });
}
