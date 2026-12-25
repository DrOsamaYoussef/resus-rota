import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/ui/month_sheet.dart';
import 'support/material_fonts.dart';

/// A department the size of a real one: fourteen doctors, thirty-one days,
/// three posts on the busiest weekday. A two-doctor sheet cannot show whether
/// the table fills the page or whether a row's total is the row's own.
DepartmentConfig _dept() => DepartmentConfig(
      id: 'dept-sheet',
      name: 'Emergency Department',
      hospital: 'Northwind Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
      weekendDays: [5, 6],
      coverage: {
        for (var w = 1; w <= 5; w++) w: ['A', 'B'],
        6: ['A', 'B', 'C'],
        7: ['A', 'B'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'B', startMin: 15 * 60, endMin: 23 * 60),
        ShiftCode(code: 'C', startMin: 23 * 60, endMin: 7 * 60),
      ],
      doctors: [
        for (var i = 1; i <= 13; i++)
          Doctor(id: 'doc-$i', name: 'Dr Doctor $i', targetShifts: 14),
      ],
    );

/// Every post filled on every day: the on-duty row is then 14 doctors on a
/// weekday and 21 on the busiest day, and its total is a number the row itself
/// has to add up to.
MonthSchedule _month(DepartmentConfig config) {
  final codes = ['A', 'B'];
  final days = <String, List<Slot>>{};
  for (var d = 1; d <= 31; d++) {
    final key = '2027-01-${d.toString().padLeft(2, '0')}';
    final date = DateTime(2027, 1, d);
    final dayCodes = config.postsFor(date).toList();
    days[key] = [
      for (var i = 0; i < dayCodes.length; i++)
        Slot(code: dayCodes[i], doctorId: config.doctors[i % 13].id),
    ];
  }
  return MonthSchedule(
    year: 2027,
    month: 1,
    days: days,
    report: const GenerationReport(required: 62, filled: 62),
    state: MonthState.approved,
  );
}

Future<void> _loadFonts() async {
  final fonts = materialFontsDir();
  for (final f in const ['Roboto-Regular.ttf', 'Roboto-Medium.ttf']) {
    final bytes = File('$fonts/$f').readAsBytesSync();
    await (FontLoader('Roboto')
          ..addFont(Future.value(ByteData.view(bytes.buffer))))
        .load();
  }
}

Future<void> _stage(WidgetTester tester, DepartmentConfig config,
    MonthSchedule schedule, GlobalKey key) async {
  final size = MonthSheet.paperSizePx('A4');
  tester.view.physicalSize = Size(size.width, size.height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: DefaultTextStyle(
      style: const TextStyle(fontFamily: 'Roboto', fontSize: 12),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          const SizedBox.expand(),
          SheetStage(boundaryKey: key, config: config, schedule: schedule),
        ],
      ),
    ),
  ));
  await tester.pump();
}

void main() {
  testWidgets('the on-duty row totals its own row, not the core coverage',
      (tester) async {
    final config = _dept();
    final schedule = _month(config);
    final key = GlobalKey();
    await _stage(tester, config, schedule, key);

    // What the row says, cell by cell, read off the rendered sheet.
    final dates = schedule.orderedDates;
    var rowSum = 0;
    for (final date in dates) {
      var onDuty = 0;
      for (final slot in schedule.days[date]!) {
        if (slot.doctorId != null) onDuty++;
      }
      rowSum += onDuty;
    }
    expect(rowSum, greaterThan(0));

    // Every number on the sheet, with where it sits. The on-duty row is the
    // last one drawn, so its numbers are the ones with the greatest top.
    final numbers = <(double, String)>[];
    for (final element in find
        .descendant(of: find.byType(MonthSheet), matching: find.byType(Text))
        .evaluate()) {
      final text = (element.widget as Text).data;
      if (text == null || int.tryParse(text) == null) continue;
      final box = element.renderObject as RenderBox;
      numbers.add((box.localToGlobal(Offset.zero).dy, text));
    }
    expect(numbers, isNotEmpty);
    final lastTop = numbers.map((n) => n.$1).reduce((a, b) => a > b ? a : b);
    final lastRow = numbers
        .where((n) => (n.$1 - lastTop).abs() < 1)
        .map((n) => n.$2)
        .toList();
    expect(lastRow, contains('$rowSum'),
        reason: 'the last cell of the on-duty row is that row\'s own total');
  });

  testWidgets('the table fills the page: rows are taller than the old 6.7 mm',
      (tester) async {
    final config = _dept();
    final schedule = _month(config);
    final key = GlobalKey();
    await _stage(tester, config, schedule, key);

    final page = MonthSheet.paperSizePx('A4');
    // The first doctor's row and the last one: the distance between two row
    // tops is the row height the sheet chose.
    final first = tester.getTopLeft(find.text('Dr Doctor 1'));
    final second = tester.getTopLeft(find.text('Dr Doctor 2'));
    final rowH = second.dy - first.dy;
    expect(rowH, greaterThan(MonthSheet.mm(7.0)),
        reason: 'the rows share the page instead of a fixed 6.7 mm');

    // The table reaches the lower half of the paper rather than stopping at
    // the middle with blank space under it.
    final lastRow = tester.getBottomLeft(find.text('Dr Doctor 13'));
    expect(lastRow.dy, greaterThan(page.height * 0.55));
  });

  testWidgets('the staged sheet still captures to a PNG', (tester) async {
    await _loadFonts();
    final config = _dept();
    final schedule = _month(config);
    final key = GlobalKey();
    await _stage(tester, config, schedule, key);
    final png = await tester.runAsync(() => captureBoundary(key, pixelRatio: 2));
    expect(png, isNotNull);
    expect(png!.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);
    Directory('/tmp/out').createSync(recursive: true);
    File('/tmp/out/sheet_after.png').writeAsBytesSync(png);
  });
}
