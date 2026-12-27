import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/ui/month_table.dart';

/// The month's card carries a chevron that folds it.
///
/// Root cause: the card had no toggle at all - it drew three blocks under the
/// grid with nothing to fold them - so a reader who wanted the month scrolled
/// past the numbers every time. Affected: the Month tab, on every department.
/// The header now carries a chevron: open by default, folding to the one line
/// that says how short the month is.
void main() {
  DepartmentConfig department() => DepartmentConfig(
        id: 'dept-card',
        name: 'Emergency Department',
        hospital: 'Example Hospital',
        headName: 'Dr Head',
        weekendDays: const [6, 7],
        coverage: <int, List<String>>{
          for (var d = 1; d <= 7; d++) d: const ['A', 'N'],
        },
        shiftCodes: const [
          ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
          ShiftCode(code: 'N', startMin: 20 * 60, endMin: 8 * 60, label: 'Night'),
        ],
        doctors: [
          for (var i = 1; i <= 4; i++)
            Doctor(id: 'doc-$i', name: 'Dr $i', targetShifts: 14),
        ],
      );

  testWidgets('the card folds and opens', (tester) async {
    final config = department();
    final month = RosterEngine(config, seed: 202702).generate(2026, 12);

    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: MonthSummaryCard(schedule: month, config: config),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final toggle = find.byKey(const Key('month-card-toggle'));
    expect(toggle, findsOneWidget, reason: 'the card carries its own chevron');
    expect(find.byIcon(Icons.expand_less), findsOneWidget,
        reason: 'it starts open');

    // Open: the "at their number" block is on screen.
    expect(find.textContaining('at'), findsWidgets);

    await tester.tap(toggle);
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.expand_more), findsOneWidget,
        reason: 'after the press it is folded');
    // The fold keeps the shortfall line and drops the two deeper blocks.
    expect(find.textContaining('days short of the cover you set'), findsWidgets,
        reason: 'the shortfall stays visible when folded');

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.expand_less), findsOneWidget,
        reason: 'and it opens again');
  });
}
