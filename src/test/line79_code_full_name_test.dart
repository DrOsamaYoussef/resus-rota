import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/ui/rota.dart';

/// Map row 79: the Code view cut a doctor's name to fit one line, so at 390 the
/// reader saw "Test O." where the record should say who was on the shift. The
/// decision was the whole name, on the two lines it needs.
///
/// Map row 82: the same view's day column overflowed by 7px under a font wider
/// than the one it was drawn with. The decision was to keep the width and cut
/// what does not fit with an ellipsis - which is why this test can render at 390
/// at all: before it, the day row overflowed and the render threw.
void main() {
  DepartmentConfig department() => const DepartmentConfig(
        id: 'dept-line79',
        name: 'Emergency Department',
        hospital: 'Example Hospital',
        headName: 'Dr Head',
        weekendDays: [6, 7],
        coverage: {
          1: ['A'], 2: ['A'], 3: ['A'], 4: ['A'], 5: ['A'], 6: ['A'], 7: ['A'],
        },
        shiftCodes: [
          ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
        ],
        doctors: [
          Doctor(id: 'doc-long', name: 'Dr Mohammed Al-Harbi', targetShifts: 20),
        ],
      );

  MonthSchedule month() {
    final days = <String, List<Slot>>{};
    for (var d = 1; d <= 28; d++) {
      days[dateKey(DateTime(2027, 2, d))] = [Slot(code: 'A', doctorId: 'doc-long')];
    }
    return MonthSchedule(
      year: 2027,
      month: 2,
      days: days,
      report: const GenerationReport(required: 0, filled: 0),
      state: MonthState.approved,
    );
  }

  testWidgets('the Code view prints the whole name at 390, and the day cell fits',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RotaTab(
          config: department(),
          approved: month(),
          label: 'February 2027',
          onShiftMonth: (_) {},
        ),
      ),
    ));
    await tester.pump();

    await tester.tap(find.text('Code'));
    await tester.pumpAndSettle();

    final names = tester.widgetList<Text>(find.text('Dr Mohammed Al-Harbi'));
    expect(names, isNotEmpty, reason: 'the record names the doctor in full');
    expect(names.every((t) => t.maxLines == 2 && (t.softWrap ?? true)), isTrue,
        reason: 'the name is allowed the second line instead of being cut');
    expect(find.text('Mohammed A.'), findsNothing,
        reason: 'the shortened name is what the row used to show');
  });
}
