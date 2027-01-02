// The Month grid's bottom row is about people, not posts.
//
// His words, 26 December 2026 00:40, restated 2 January 2027: the bottom row of
// the month shows how many doctors are actually on duty that day - one number,
// not a fraction - and the last cell shows the total shifts placed. The post
// coverage (3/3 a day, 93/93 for March) belongs to the "This month" panel, where
// it already is, not to the row a head reads under the grid.
//
// March 2027 is his own month: 7 doctors x 18 = 126 shifts, and a cover of 3
// posts a day = 93. The row must read the doctors, not the 3/3.

import 'dart:io';
import 'dart:typed_data';

import 'font_paths.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/ui/month_table.dart';

DepartmentConfig _march2027() => DepartmentConfig(
      id: 'dept-bottom-row',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: <int, List<String>>{
        for (var d = 1; d <= 7; d++) d: const ['A', 'B', 'C'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
        ShiftCode(code: 'B', startMin: 16 * 60, endMin: 24 * 60, label: 'Late'),
        ShiftCode(code: 'C', startMin: 0, endMin: 8 * 60, label: 'Night'),
      ],
      doctors: [
        for (var i = 1; i <= 7; i++)
          Doctor(id: 'doc-$i', name: 'Dr $i', targetShifts: 18),
      ],
      confirmedSteps: const {'hospital', 'codes', 'cover', 'limits', 'doctors'},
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

  testWidgets('the bottom row counts doctors on duty, and the total is shifts',
      (tester) async {
    final config = _march2027();
    final month = RosterEngine(config, seed: 202703).generate(2027, 3);
    final dates = [
      for (var d = 1; d <= 31; d++) DateTime(2027, 3, d),
    ];

    // What the row must say, counted here from the month itself rather than
    // read back out of the widget.
    var shiftsPlaced = 0;
    final onDuty = <String, int>{};
    for (final entry in month.days.entries) {
      final ids = <String>{};
      for (final slot in entry.value) {
        final id = slot.doctorId;
        if (id == null) continue;
        shiftsPlaced++;
        ids.add(id);
      }
      onDuty[entry.key] = ids.length;
    }
    // ignore: avoid_print
    print('MARCH 2027 (dept-bottom-row, seed 202703): shifts placed '
        '$shiftsPlaced, doctors per day '
        '${onDuty.values.reduce((a, b) => a < b ? a : b)}..'
        '${onDuty.values.reduce((a, b) => a > b ? a : b)}');

    tester.view.physicalSize = const Size(390, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SingleChildScrollView(
          child: MonthTable(
            schedule: month,
            config: config,
            dates: dates,
            maxBodyHeight: 360,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    // The label is people, not posts.
    expect(find.text('On duty'), findsOneWidget,
        reason: 'the row says what it counts');

    // The total cell is the month's shifts, not the core cover.
    final total = tester.widget<Text>(find.byKey(const Key('bottom-total')));
    // ignore: avoid_print
    print('BOTTOM TOTAL CELL: "${total.data}"');
    expect(total.data, '$shiftsPlaced',
        reason: 'the last cell is the shifts placed in the month');
    expect(find.text('93/93'), findsNothing,
        reason: 'the cover moved to the This month panel, not this row');
    expect(find.text('3/3'), findsNothing,
        reason: 'a day cell is one number, never a fraction');

    // Every day cell is a real count of the doctors standing on it.
    var checked = 0;
    for (final date in dates) {
      final key = dateKey(date);
      final finder = find.byKey(Key('bottom-day-$key'));
      if (finder.evaluate().isEmpty) continue; // off the visible columns
      final cell = tester.widget<Text>(finder);
      expect(cell.data, '${onDuty[key]}',
          reason: 'the cell on $key counts the doctors on that day');
      expect(cell.data, isNot(contains('/')));
      checked++;
    }
    // ignore: avoid_print
    print('DAY CELLS CHECKED: $checked');

    await expectLater(find.byType(MaterialApp),
        matchesGoldenFile('ui_sweep/month-bottom-row-390.png'));
  });
}
