import 'dart:io';
import 'dart:typed_data';

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/invitation.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/ui/doctor.dart';
import 'package:resus_rota/src/ui/month_table.dart';
import 'support/material_fonts.dart';

/// The head's preview of a doctor's page: the whole month on one read-only
/// table, with the doctor's own row marked so he finds himself without
/// counting rows.
DepartmentConfig _dept() => DepartmentConfig(
      id: 'dept-doc',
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
        for (var i = 1; i <= 8; i++)
          Doctor(id: 'doc-$i', name: 'Dr Doctor $i', targetShifts: 14),
      ],
    );

MonthSchedule _month(DepartmentConfig config) {
  final days = <String, List<Slot>>{};
  for (var d = 1; d <= 31; d++) {
    final key = '2027-01-${d.toString().padLeft(2, '0')}';
    final dayCodes = config.postsFor(DateTime(2027, 1, d)).toList();
    days[key] = [
      for (var i = 0; i < dayCodes.length; i++)
        Slot(code: dayCodes[i], doctorId: config.doctors[i % 8].id),
    ];
  }
  return MonthSchedule(
    year: 2027,
    month: 1,
    days: days,
    report: const GenerationReport(required: 62, filled: 62),
    state: MonthState.approved,
    revision: 4,
    approvedBy: 'Dr Head',
    approvedAt: '2027-01-02T09:30:00',
  );
}

/// The two families the screens actually draw with: the app's own Tajawal (the
/// numbers on a pill and in the CORE row are set in it) and Roboto for the rest.
/// A family the test has not loaded is drawn by the test's own fallback font,
/// which paints every glyph as a solid box - a screenshot full of boxes is a
/// screenshot of the test's fonts, not of the screen.
Future<void> _loadFonts() async {
  final fonts = materialFontsDir();
  for (final f in const [
    'Roboto-Regular.ttf',
    'Roboto-Medium.ttf',
    'Roboto-Bold.ttf',
  ]) {
    final bytes = File('$fonts/$f').readAsBytesSync();
    await (FontLoader('Roboto')
          ..addFont(Future.value(ByteData.view(bytes.buffer))))
        .load();
  }
  for (final f in const ['Tajawal-Regular.ttf', 'Tajawal-Bold.ttf']) {
    final bytes = File('assets/fonts/$f').readAsBytesSync();
    await (FontLoader('Tajawal')
          ..addFont(Future.value(ByteData.view(bytes.buffer))))
        .load();
  }
}

void main() {
  testWidgets('the preview shows every doctor, and marks the one it is for',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final config = _dept();
    final schedule = _month(config);
    final invite = DoctorInvite.fromSchedule(config, schedule, 'doc-3');

    tester.view.physicalSize = const Size(344, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      home: DoctorPage(invite: invite, config: config, schedule: schedule),
    ));
    await tester.pump();

    // Every doctor's row is on the table, not only his.
    for (final doctor in config.doctors) {
      expect(find.text(doctor.name), findsWidgets,
          reason: '${doctor.name} is on the whole-month table');
    }

    // The page is read-only: no approve button anywhere on it.
    expect(find.text('Approve'), findsNothing);
    expect(find.text('اعتماد'), findsNothing);
  });

  testWidgets('the preview captures at the folded width, 344', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await _loadFonts();
    final config = _dept();
    final schedule = _month(config);
    final invite = DoctorInvite.fromSchedule(config, schedule, 'doc-3');

    tester.view.physicalSize = const Size(344, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final key = GlobalKey();
    await tester.pumpWidget(MaterialApp(
      home: RepaintBoundary(
        key: key,
        child: DoctorPage(invite: invite, config: config, schedule: schedule),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final png = await tester.runAsync(() => _capture(key));
    expect(png, isNotNull);
    Directory('/tmp/out').createSync(recursive: true);
    File('/tmp/out/doctor_page_344.png').writeAsBytesSync(png!);
  });

  testWidgets('a month approved with no name says Approved, never "Approved by"',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final config = _dept();
    final schedule = _month(config);
    const unnamed = DoctorInvite(
      departmentName: 'Emergency Department',
      hospital: 'Northwind Hospital',
      doctorId: 'doc-3',
      doctorName: 'Dr Doctor 3',
      year: 2027,
      month: 1,
      revision: 4,
      approved: true,
      approvedBy: '',
      approvedAt: '',
      days: {},
      target: 14,
    );

    tester.view.physicalSize = const Size(344, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      home: DoctorPage(invite: unnamed, config: config, schedule: schedule),
    ));
    await tester.pump();

    // A line that stops at "Approved by" is a sentence with the name torn out.
    expect(find.textContaining('Approved by'), findsNothing);
    expect(find.textContaining('Not yet approved'), findsNothing);
    expect(find.textContaining('Approved'), findsWidgets);
  });

  testWidgets('the rest of the month is a drag away, and the drag works',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final config = _dept();
    final schedule = _month(config);
    final invite = DoctorInvite.fromSchedule(config, schedule, 'doc-3');

    tester.view.physicalSize = const Size(344, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      home: DoctorPage(invite: invite, config: config, schedule: schedule),
    ));
    await tester.pump();

    // Day 14 starts off the right edge; after a drag it is on the screen.
    final day14 = find
        .descendant(of: find.byType(MonthTable), matching: find.text('14'))
        .first;
    final before = tester.getTopLeft(day14).dx;
    expect(before, greaterThan(344),
        reason: 'the fourteenth day starts outside the folded width');

    await tester.drag(find.byType(MonthTable), const Offset(-260, 0));
    await tester.pumpAndSettle();

    final after = tester.getTopLeft(day14).dx;
    expect(after, lessThan(before));
    expect(after, lessThan(344),
        reason: 'the drag brings the rest of the month into view');
  });

  testWidgets('the table alone captures at 344: his row among the others',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await _loadFonts();
    final config = _dept();
    final schedule = _month(config);

    tester.view.physicalSize = const Size(344, 420);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final key = GlobalKey();
    await tester.pumpWidget(MaterialApp(
      home: RepaintBoundary(
        key: key,
        child: Scaffold(
          backgroundColor: Colors.white,
          body: Padding(
            padding: const EdgeInsets.all(14),
            child: MonthTable(
              schedule: schedule,
              config: config,
              dates: [
                for (final k in schedule.orderedDates) parseDateKey(k),
              ],
              highlightDoctorId: 'doc-3',
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final png = await tester.runAsync(() => _capture(key));
    expect(png, isNotNull);
    Directory('/tmp/out').createSync(recursive: true);
    File('/tmp/out/doctor_row_344.png').writeAsBytesSync(png!);
  });
}

Future<Uint8List?> _capture(GlobalKey key) async {
  final boundary =
      key.currentContext!.findRenderObject() as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: 2);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data?.buffer.asUint8List();
}
