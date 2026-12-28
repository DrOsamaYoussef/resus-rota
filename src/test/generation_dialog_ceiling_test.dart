import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/engine/generator.dart' show GenerationStatus;
import 'package:resus_rota/src/ui/generate.dart';

/// The bar's time line: how long it has taken, against what it is allowed.
///
/// "12.3 s" alone is a number with nothing to judge it by; the head is watching
/// a wait, and the wait has a ceiling. The ceiling is the department's own
/// budget, so it is passed in - and a caller that cannot say passes nothing,
/// because an invented limit is worse than no line.
void main() {
  Widget host(ValueNotifier<Duration> elapsed, {Duration? ceiling}) =>
      MaterialApp(
        home: Scaffold(
          body: GenerationProgressDialog(elapsed: elapsed, ceiling: ceiling),
        ),
      );

  testWidgets('the time is shown against the ceiling', (tester) async {
    final elapsed = ValueNotifier(const Duration(milliseconds: 12300));
    addTearDown(elapsed.dispose);
    await tester.pumpWidget(host(elapsed, ceiling: const Duration(minutes: 2)));
    await tester.pump();

    expect(find.text('12.3 s of 2:00'), findsOneWidget);
  });

  testWidgets('with no ceiling the line says only the time', (tester) async {
    final elapsed = ValueNotifier(const Duration(milliseconds: 12300));
    addTearDown(elapsed.dispose);
    await tester.pumpWidget(host(elapsed));
    await tester.pump();

    expect(find.text('12.3 s'), findsOneWidget);
    expect(find.textContaining(' of '), findsNothing);
  });

  testWidgets('a shot of the running bar', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final elapsed = ValueNotifier(const Duration(milliseconds: 41200));
    final progress = ValueNotifier<(int, int)?>((37, 200));
    final status = ValueNotifier<GenerationStatus?>(
      const GenerationStatus(
        stage: 'numbers',
        stageIndex: 1,
        stages: 7,
        attempts: 37,
        attemptBudget: 200,
        covered: 168,
        required: 186,
        elapsedMs: 41200,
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
          onStop: () {},
        ),
      ),
    ));
    await tester.pump();
    await expectLater(find.byType(MaterialApp),
        matchesGoldenFile('goldens/generation-bar.png'));
  });
}
