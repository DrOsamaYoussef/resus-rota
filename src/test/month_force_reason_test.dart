// The force action must refuse an empty reason.
//
// A forced approval that leaves no reason recorded is the exact thing the
// requirement exists to prevent, so the dialog has to hold the head to it
// rather than save a blank string. This test presses confirm with the field
// empty and proves nothing was returned, then types a reason and proves one is.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/review.dart';
import 'package:resus_rota/src/ui/month.dart';

MonthReview _review() => MonthReview(
      revision: 1,
      deadlineHours: 72,
      sentAt: '2026-12-10T09:00:00.000',
      sentBy: 'head-1',
      sentTo: const ['doc-alpha'],
      responses: const {
        'doc-alpha': ReviewResponse(
          doctorId: 'doc-alpha',
          answer: ReviewAnswer.objected,
          at: '2026-12-10T11:00:00.000',
        ),
      },
      status: MonthStatus.inReview,
    );

/// A page with one button that asks for the reason and keeps what came back.
class _Host extends StatefulWidget {
  final List<String?> answers;
  const _Host(this.answers);
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    return Scaffold(
      body: Center(
        child: ElevatedButton(
          onPressed: () async {
            final r = await askForceReason(context, l, _review());
            widget.answers.add(r);
          },
          child: const Text('open'),
        ),
      ),
    );
  }
}

void main() {
  testWidgets('an empty reason is refused, and nothing is recorded',
      (tester) async {
    final answers = <String?>[];
    await tester.pumpWidget(MaterialApp(home: _Host(answers)));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);

    // Confirm with the field untouched.
    await tester.tap(find.text('Approve and record'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsOneWidget,
        reason: 'the dialog stays open: an empty reason does not close it');
    expect(answers, isEmpty,
        reason: 'nothing came back to the caller, so nothing can be written');
    expect(find.text('The reason is required.'), findsOneWidget,
        reason: 'and it says why it refused');

    // A reason, and now it closes with that reason.
    await tester.enterText(find.byType(TextField), '  the objection is noted  ');
    await tester.tap(find.text('Approve and record'));
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(answers.single, 'the objection is noted',
        reason: 'trimmed, so a field of spaces cannot pass as a reason');
  });

  testWidgets('backing out records nothing', (tester) async {
    final answers = <String?>[];
    await tester.pumpWidget(MaterialApp(home: _Host(answers)));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(answers.single, isNull);
  });
}
