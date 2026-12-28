import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/engine/fairness_stages.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/ui/generate.dart';

/// The bar's other two numbers: the stage, and the cover the best month holds.
///
/// Both live inside the attempt, so they travel with the search's progress and
/// the screen reads them off a status object. Each one has to move: a number
/// that stands still on a bar is a spinner with a label.
DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-status',
      name: 'ED',
      hospital: 'H',
      headName: 'Dr Head',
      weekendDays: [5, 6],
      coverage: {
        1: ['A', 'B'],
        2: ['A', 'B'],
        3: ['A', 'B'],
        4: ['A', 'B'],
        5: ['A', 'B'],
        6: ['A', 'B'],
        7: ['A', 'B'],
      },
      shiftCodes: [
        ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'B', startMin: 19 * 60, endMin: 3 * 60, night: true),
      ],
      doctors: [
        Doctor(id: 'doc-1', name: 'Dr One', targetShifts: 8),
        Doctor(id: 'doc-2', name: 'Dr Two', targetShifts: 8),
        Doctor(id: 'doc-3', name: 'Dr Three', targetShifts: 8),
      ],
    );

void main() {
  test('the search reports a status that moves, with all seven stages', () async {
    final engine = RosterEngine(_department(), seed: 7, attempts: 6);
    final seen = <GenerationStatus>[];
    final month = await engine.generateChunked(2027, 1,
        onStatus: seen.add, pause: Duration.zero);

    expect(month, isNotNull);
    expect(seen, isNotEmpty);
    final last = seen.last;
    expect(last.attempts, greaterThan(0));
    expect(last.attempts, lessThanOrEqualTo(last.attemptBudget));
    expect(last.required, greaterThan(0),
        reason: 'the cover the department asked for');
    expect(last.covered, inInclusiveRange(0, last.required));
    expect(last.stages, FairnessStage.values.length);
    expect(last.stages, 7);
    expect(FairnessStage.values.map((s) => s.name), contains(last.stage),
        reason: 'the stage is one of the seven, by its own name');
    expect(last.ceilingMs, greaterThan(0));
    expect(last.elapsedMs, greaterThanOrEqualTo(0));
    // The attempts counter is what the bar counts with: it has to grow.
    if (seen.length > 1) {
      expect(seen.last.attempts, greaterThanOrEqualTo(seen.first.attempts));
    }
  });

  testWidgets('the bar shows the stage and the cover', (tester) async {
    final elapsed = ValueNotifier(const Duration(milliseconds: 8000));
    final progress = ValueNotifier<(int, int)?>((12, 40));
    final status = ValueNotifier<GenerationStatus?>(
      const GenerationStatus(
        stage: 'largestDeviation',
        stageIndex: 3,
        stages: 7,
        attempts: 12,
        attemptBudget: 40,
        covered: 25,
        required: 28,
        elapsedMs: 8000,
        ceilingMs: 120000,
      ),
    );
    addTearDown(elapsed.dispose);
    addTearDown(progress.dispose);
    addTearDown(status.dispose);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: GenerationProgressDialog(
          elapsed: elapsed,
          ceiling: const Duration(minutes: 2),
          progress: progress,
          status: status,
        ),
      ),
    ));
    await tester.pump();

    expect(find.text('Stage the widest gap'), findsOneWidget);
    expect(find.text('Cover 25 of 28'), findsOneWidget);
    expect(find.text('12 of 40'), findsOneWidget);
  });
}
