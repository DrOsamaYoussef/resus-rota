// Done at the end of the wizard opens the app.
//
// Measured on dd369ec: Start from scratch, five Nexts, six doctors added from the
// dialog, Done - and the screen went white for twelve seconds with no error and
// no request. A reload came back on Today, which is what made it look like a
// rendering hiccup instead of the end of the flow being wired to the wrong door.
//
// The cause: the first-run gate hands the wizard an onDone and builds it as the
// navigator's home, but the wizard only calls onDone when it is `embedded`;
// otherwise its Done pops the route. Popping the only route leaves an empty
// navigator - a white screen - and the gate never learns the wizard finished.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/app.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/shell.dart';

/// The real fonts. Without them the test framework draws every glyph as a wide
/// block, and a layout that fits for him overflows here by 42 px - a fact about
/// the test's font, not about the screen (measured 31 December).
Future<void> _loadFonts() async {
  const dirs = [
    '/workspace/sdk/flutter/bin/cache/artifacts/material_fonts',
    '/workspace/toolchain/flutter/bin/cache/artifacts/material_fonts',
  ];
  for (final dir in dirs) {
    if (!Directory(dir).existsSync()) continue;
    final loader = FontLoader('Roboto');
    for (final file in ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf']) {
      final path = '$dir/$file';
      if (!File(path).existsSync()) continue;
      loader.addFont(Future.value(ByteData.view(File(path).readAsBytesSync().buffer)));
    }
    await loader.load();
    break;
  }
  final tajawal = FontLoader('Tajawal');
  for (final file in ['assets/fonts/Tajawal-Regular.ttf', 'assets/fonts/Tajawal-Bold.ttf']) {
    if (!File(file).existsSync()) continue;
    tajawal.addFont(Future.value(ByteData.view(File(file).readAsBytesSync().buffer)));
  }
  await tajawal.load();
  // The icon font too: without it every icon is an empty box, which is a fact
  // about the test and not about the screen a head sees after Done.
  final icons = File(
      '/workspace/sdk/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) {
    final iconLoader = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.view(icons.readAsBytesSync().buffer)));
    await iconLoader.load();
  }
}

void main() {
  setUpAll(_loadFonts);
  testWidgets('Done at the end of the first-run wizard lands on the app',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ResusRotaApp(store: store));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2800)); // the splash

    // Start from scratch.
    final fresh = find.byKey(const Key('first-run-start-fresh'));
    expect(fresh, findsOneWidget, reason: 'the first-run choice is on screen');
    await tester.tap(fresh);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Step one will not open until the department and its hospital are named:
    // the sheet is headed with both, and the wizard says so instead of moving.
    final fields = find.byType(TextField);
    expect(fields, findsWidgets, reason: 'the hospital step has its fields');
    await tester.enterText(fields.at(0), 'Emergency Department');
    await tester.enterText(fields.at(1), 'King Fahd Hospital');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Five steps, each confirmed by Next, the last one by Done.
    for (var i = 0; i < 5; i++) {
      final next = find.text('Next');
      final done = find.text('Done');
      final button = next.evaluate().isNotEmpty ? next : done;
      if (button.evaluate().isEmpty) break;
      await tester.tap(button.first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }
    // The doctors step will not open Done until the department has a doctor:
    // the button is disabled, not hidden. Six, the number the report was
    // measured with.
    for (var d = 1; d <= 6; d++) {
      await tester.tap(find.text('Add doctor').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final nameField = find.byType(TextField).first;
      await tester.enterText(nameField, 'Dr Test $d');
      await tester.pump();
      // A doctor with no allowed shift cannot be saved: the dialog says "Tick
      // at least one shift he can work" and keeps itself open.
      final codeChip = find.text('A');
      if (codeChip.evaluate().isNotEmpty) {
        await tester.tap(codeChip.last);
        await tester.pump();
      }
      await tester.tap(find.text('Save').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    final doneButton = find.text('Done');
    if (doneButton.evaluate().isNotEmpty) {
      await tester.tap(doneButton.first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
    }
    await tester.pump(const Duration(milliseconds: 1200));

    // The month screen's shell, not an empty navigator. A white screen has no
    // HomeShell in it, and this is the assertion that failed before the fix.
    expect(find.byType(HomeShell), findsOneWidget,
        reason: 'Done opens the app instead of emptying the navigator');
    expect(find.text('Today'), findsWidgets);
    expect(store.config?.doctors.length, 6, reason: 'the six doctors survived');
    // The picture of the screen Done opens, so the claim is something a reader
    // can look at and not only a widget count.
    await expectLater(find.byType(MaterialApp),
        matchesGoldenFile('ui_sweep/first-run-done-390.png'));
  });
}
