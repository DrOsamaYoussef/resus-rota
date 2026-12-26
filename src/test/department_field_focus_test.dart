import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/setup.dart';

/// The hospital field must keep what is typed into it, one key at a time.
///
/// A head types the hospital once, in the guided path, and the field held one
/// character and then dropped focus: the rest of the word went nowhere, and a
/// department could be saved with a one-letter hospital. This test types the
/// way a person does - a character, a frame, another character - and asserts
/// the field still has the focus and still holds the whole word.
void main() {
  testWidgets('the hospital field keeps a typed word and its focus',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();

    await tester.pumpWidget(AppScope(
      store: store,
      child: const MaterialApp(home: SetupPage()),
    ));
    await tester.pumpAndSettle();

    // The page opens on the department's own tab: the name, then the hospital.
    final fields = find.byType(TextField);
    expect(fields, findsAtLeastNWidgets(2));

    await tester.tap(fields.at(0));
    await tester.pump();
    await tester.enterText(fields.at(0), 'Accident and Emergency');
    await tester.pump();

    // Type the hospital one character at a time, as a person does.
    await tester.tap(fields.at(1));
    await tester.pump();
    final elementBefore = tester.element(find.byType(TextField).at(1));
    final nodeBefore = tester
        .widget<EditableText>(find.descendant(
            of: find.byType(TextField).at(1),
            matching: find.byType(EditableText)))
        .focusNode;
    const word = 'Example Regional Hospital';
    for (var i = 1; i <= word.length; i++) {
      await tester.enterText(fields.at(1), word.substring(0, i));
      await tester.pump();
    }

    final elementAfter = tester.element(find.byType(TextField).at(1));
    final nodeAfter = tester
        .widget<EditableText>(find.descendant(
            of: find.byType(TextField).at(1),
            matching: find.byType(EditableText)))
        .focusNode;
    expect(identical(elementBefore, elementAfter), isTrue,
        reason: 'the field element must not be recreated while typing: a new '
            'element means a new focus node, and the browser drops the caret');
    expect(identical(nodeBefore, nodeAfter), isTrue,
        reason: 'the focus node must survive the keystroke');
    final hospital = tester.widget<TextField>(find.byType(TextField).at(1));
    expect(hospital.controller?.text, word,
        reason: 'the hospital field must hold the whole word');
    final editable = tester.widget<EditableText>(find.descendant(
        of: find.byType(TextField).at(1), matching: find.byType(EditableText)));
    expect(editable.focusNode.hasFocus, isTrue,
        reason: 'the hospital field must still hold the focus');
  });
}
