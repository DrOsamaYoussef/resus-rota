import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/setup.dart';

/// Two questions that were tangled in one test, asked separately.
///
/// The first is the keyboard: with the keyboard up, does the field the head is
/// typing in stay above it? That is his complaint of 23 December, and it is
/// about the editor, not about the window it is drawn in - so this one is asked
/// at the default test window, wide enough that nothing else can fail it.
///
/// The second is the window itself: does the setup screen lay out on a phone at
/// all? The first attempt at the keyboard test failed on a RenderFlex overflow
/// of 85 pixels in this screen's AppBar at 400 px, before it ever reached the
/// keyboard. That is a defect of its own, and it gets its own test so it can
/// never again hide inside another one.
void main() {
  DepartmentConfig department() => const DepartmentConfig(
        id: 'dept-layout',
        name: 'Emergency Department',
        hospital: 'Example Hospital',
        headName: 'Dr Head',
        weekendDays: [6, 7],
        coverage: {
          1: ['A'],
          2: ['A'],
          3: ['A'],
          4: ['A'],
          5: ['A'],
          6: ['A'],
          7: ['A'],
        },
        shiftCodes: [
          ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
        ],
        doctors: [
          Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
        ],
      );

  Future<AppStore> freshStore() async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveConfig(department());
    return store;
  }

  testWidgets('the setup screen lays out on a phone without overflowing',
      (tester) async {
    final store = await freshStore();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(AppScope(
      store: store,
      child: const MaterialApp(home: SetupPage()),
    ));
    await tester.pumpAndSettle();
    // The overflow is reported by the framework during layout; if the screen
    // fits, this test simply finishes and the render tree is what it is.
  });

  testWidgets('the doctor editor keeps the field above the keyboard',
      (tester) async {
    final store = await freshStore();

    // A wide window on purpose: this test is about the keyboard, and a narrow
    // window would fail it for a reason that belongs to the test above.
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1.0;
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(AppScope(
      store: store,
      child: const MaterialApp(home: SetupPage()),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(Tab).at(4));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.edit_outlined).first);
    await tester.pumpAndSettle();

    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();

    final field = tester.getRect(find.byType(TextField).first);
    const visibleBottom = 600.0 - 300.0;
    expect(field.bottom, lessThanOrEqualTo(visibleBottom),
        reason: 'the keyboard covers the bottom 300 px of the window; the field '
            'being typed in must stay above it');
  });
}
