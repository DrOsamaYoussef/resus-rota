import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/today.dart';
import 'package:resus_rota/src/ui/widgets.dart';

/// The Today screen's geometry, read from the layout engine instead of a
/// screenshot.
///
/// A picture measures pixels in a browser; the layout engine measures the
/// widget, which is the thing being fixed. Every number printed here is CSS
/// logical pixels at 390x844, the design's own frame - the same units the
/// approved design is drawn in, so a comparison needs no conversion.
void main() {
  DepartmentConfig department() => const DepartmentConfig(
        id: 'dept-geo',
        name: 'Emergency Department',
        hospital: 'Rev I Hospital',
        headName: 'Dr Head',
        weekendDays: [6, 7],
        coverage: {
          1: ['A', 'B', 'C'],
          2: ['A', 'B', 'C'],
          3: ['A', 'B', 'C'],
          4: ['A', 'B', 'C'],
          5: ['A', 'B', 'C'],
          6: ['A', 'B', 'C'],
          7: ['A', 'B', 'C'],
        },
        shiftCodes: [
          ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60, label: 'Day'),
          ShiftCode(code: 'B', startMin: 15 * 60, endMin: 23 * 60, label: 'Evening'),
          ShiftCode(code: 'C', startMin: 23 * 60, endMin: 7 * 60, label: 'Night'),
        ],
        doctors: [
          Doctor(id: 'doc-one', name: 'Dr Alpha', targetShifts: 21, phone: '+966500000001', unavailableDates: ['2026-12-15']),
          Doctor(id: 'doc-two', name: 'Dr Beta', targetShifts: 21, phone: '+966500000002', unavailableDates: ['2026-12-16']),
          Doctor(id: 'doc-three', name: 'Dr Gamma', targetShifts: 21, phone: '+966500000003'),
          Doctor(id: 'doc-four', name: 'Dr Delta', targetShifts: 21, phone: '+966500000004'),
          Doctor(id: 'doc-five', name: 'Dr Epsilon', targetShifts: 21, phone: '+966500000005'),
          Doctor(id: 'doc-six', name: 'Dr Zeta', targetShifts: 21, phone: '+966500000006'),
          Doctor(id: 'doc-seven', name: 'Dr Eta', targetShifts: 21, phone: '+966500000007'),
          Doctor(id: 'doc-eight', name: 'Dr Theta', targetShifts: 21, phone: '+966500000008'),
        ],
      );

  setUpAll(() async {
    // The test runner's own font draws every glyph as a box of the font size,
    // so line heights measured under it are not the app's. Load the real
    // Roboto the build ships with, and the numbers below are the numbers the
    // browser draws.
    // The font is on the machine that runs the measurement, not on a CI
    // runner: a path baked in here turned the whole suite red on GitHub for a
    // file that only exists in the workspace. When it is absent the test still
    // runs, on the test font, and says so - the numbers it prints are then the
    // structural ones, not the line heights.
    const dir =
        '/workspace/toolchain/flutter/bin/cache/artifacts/material_fonts';
    if (!Directory(dir).existsSync()) {
      // ignore: avoid_print
      print('GEOMETRY: no Roboto at $dir, running on the test font - line '
          'heights below are NOT the app\'s');
      return;
    }
    for (final entry in {
      'Roboto': ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf'],
    }.entries) {
      final loader = FontLoader(entry.key);
      for (final file in entry.value) {
        final bytes = File('$dir/$file').readAsBytesSync();
        loader.addFont(Future.value(ByteData.view(bytes.buffer)));
      }
      await loader.load();
    }
  });

  testWidgets('the Today geometry, printed in CSS logical pixels', (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    SharedPreferencesTestHarness.install();
    final store = AppStore();
    await store.load();
    await store.saveDepartment(department());
    await store.setActiveDepartment('dept-geo');

    final schedule =
        RosterEngine(department(), seed: 202612).generate(2026, 12);

    await tester.pumpWidget(AppScope(
      store: store,
      child: MaterialApp(
        home: Scaffold(
          body: TodayScreen(
            header: const SizedBox.shrink(),
            store: store,
            config: department(),
            schedule: schedule,
            month: DateTime(2026, 12),
            now: () => DateTime(2026, 12, 15, 14, 20),
          ),
        ),
      ),
    ));
    await tester.pump();

    String sz(String label, Size s) =>
        '$label: ${s.width.toStringAsFixed(1)} x ${s.height.toStringAsFixed(1)} CSS';

    final onDuty = find.widgetWithText(SectionCard, 'On duty');
    print(sz('CARD On duty', tester.getSize(onDuty)));

    final chip = find.byType(ShiftChip).first;
    print(sz('CHIP', tester.getSize(chip)));

    final names = find.text('Dr Alpha');
    if (names.evaluate().isNotEmpty) {
      print(sz('NAME line', tester.getSize(names.first)));
    }
    for (final code in ['A', 'B', 'C']) {
      final row = find.byKey(ValueKey('shift-row-$code'));
      if (row.evaluate().isNotEmpty) print(sz('ROW $code', tester.getSize(row)));
    }
    final cardTop = tester.getTopLeft(onDuty).dy;
    final cardBottom = tester.getBottomLeft(onDuty).dy;
    final rowATop = tester.getTopLeft(find.byKey(const ValueKey('shift-row-A'))).dy;
    print('MEASURED HEADER: ${(rowATop - cardTop).toStringAsFixed(1)} CSS  (card top ${cardTop.toStringAsFixed(1)} -> row A top ${rowATop.toStringAsFixed(1)})');
    final leaveText = find.textContaining('On leave today');
    if (leaveText.evaluate().isNotEmpty) {
      final leaveTop = tester.getTopLeft(leaveText.first).dy;
      print('MEASURED FOOTER: ${(cardBottom - leaveTop).toStringAsFixed(1)} CSS  (leave line top ${leaveTop.toStringAsFixed(1)} -> card bottom ${cardBottom.toStringAsFixed(1)})');
    } else {
      print('MEASURED FOOTER: not measurable - the leave line is absent in this fixture');
    }
    print('MEASURED CARD: ${(cardBottom - cardTop).toStringAsFixed(1)} CSS  (${cardTop.toStringAsFixed(1)} -> ${cardBottom.toStringAsFixed(1)})');
    final nextRow = find.byKey(const Key('on-duty-next'));
    if (nextRow.evaluate().isNotEmpty) print(sz('ROW next (B)', tester.getSize(nextRow)));
    // gaps: the top of each row minus the bottom of the one above it
    double? prevBottom;
    for (final code in ['A', 'B', 'C']) {
      final row = find.byKey(ValueKey('shift-row-$code'));
      if (row.evaluate().isEmpty) continue;
      final top = tester.getTopLeft(row).dy;
      final bottom = tester.getBottomLeft(row).dy;
      if (prevBottom != null) {
        print('GAP ${code}: ${(top - prevBottom).toStringAsFixed(1)} CSS');
      }
      prevBottom = bottom;
    }
    final body = find.byType(SectionCard).first;
    print(sz('CARD frame', tester.getSize(body)));
    print('--- every text on the card:');
    for (final e in find.descendant(of: onDuty, matching: find.byType(Text)).evaluate()) {
      final w = e.widget as Text;
      final data = w.data ?? w.textSpan?.toPlainText();
      if (data != null && data.isNotEmpty) {
        print('  "$data" -> ${tester.getSize(find.byWidget(w)).height.toStringAsFixed(1)} CSS tall');
      }
    }
  });
}

/// SharedPreferences with nothing stored, so the store loads clean.
class SharedPreferencesTestHarness {
  static void install() {
    SharedPreferences.setMockInitialValues({});
  }
}
