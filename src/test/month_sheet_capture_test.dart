import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/export/sheet_pdf.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/ui/month_sheet.dart';

DepartmentConfig _dept() => DepartmentConfig(
      id: 'dept-sheet',
      name: 'Emergency Department',
      hospital: 'Northwind General Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
      weekendDays: [5, 6],
      coverage: {
        for (var w = 1; w <= 6; w++) w: ['A', 'B'],
        7: ['A', 'A', 'B'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'B', startMin: 15 * 60, endMin: 23 * 60),
      ],
      doctors: const [
        Doctor(id: 'doc-a', name: 'Dr Alpha', targetShifts: 8),
        Doctor(id: 'doc-b', name: 'Dr Beta', targetShifts: 8),
      ],
    );

MonthSchedule _month() {
  final days = <String, List<Slot>>{};
  for (var d = 1; d <= 31; d++) {
    final key = '2027-01-${d.toString().padLeft(2, '0')}';
    days[key] = [
      Slot(code: 'A', doctorId: 'doc-a'),
      Slot(code: 'B', doctorId: 'doc-b'),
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

void main() {
  testWidgets('the staged sheet captures to a PNG, and that PNG prints as a PDF',
      (tester) async {
    const fonts = '/workspace/flutter/bin/cache/artifacts/material_fonts';
    for (final f in const ['Roboto-Regular.ttf', 'Roboto-Medium.ttf']) {
      final bytes = File('$fonts/$f').readAsBytesSync();
      await (FontLoader('Roboto')
              ..addFont(Future.value(ByteData.view(bytes.buffer))))
          .load();
    }

    final config = _dept();
    final schedule = _month();
    final size = MonthSheet.paperSizePx('A4');
    tester.view.physicalSize = Size(size.width, size.height);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final key = GlobalKey();
    await tester.pumpWidget(MaterialApp(
      home: DefaultTextStyle(
        style: const TextStyle(fontFamily: 'Roboto', fontSize: 12),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            const SizedBox.expand(),
            SheetStage(
              boundaryKey: key,
              config: config,
              schedule: schedule,
            ),
          ],
        ),
      ),
    ));
    // One frame builds the stage, the next paints it: no waiting on wall-clock
    // time, which is what made the overlay version hang.
    await tester.pump();

    // Encoding an image happens off the test's fake clock: without runAsync
    // the future never completes and the file hangs instead of failing.
    final png = await tester.runAsync(() => captureBoundary(key, pixelRatio: 2));
    final bytes = png!;
    expect(bytes.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10],
        reason: 'a PNG, by its own signature');
    expect(bytes.length, greaterThan(10000));

    final pdf = await tester.runAsync(() => sheetPdfFromPng(bytes, paperSize: 'A4'));
    final document = pdf!;
    expect(String.fromCharCodes(document.sublist(0, 5)), '%PDF-',
        reason: 'the print is the same pixels on paper');
    // The PDF wraps the same pixels; its size is its own business, so the test
    // asks only that it is a real document and not an empty page.
    expect(document.length, greaterThan(5000));
  });
}
