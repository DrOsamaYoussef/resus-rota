// A date a person types is read, and a date that cannot be read says why.
//
// Measured 31 December 2026: typing 31/12/2026 into Start date left the doctor
// dialog open with no message on screen - the app only accepted yyyy-mm-dd, and
// the refusal was printed in a line under a dialog taller than the phone.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/app.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/ui/setup.dart';

/// The real fonts: without them the wizard's bar overflows by 42 px, which is a
/// fact about the test font and not about the screen.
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
  group('the reader', () {
    test('reads the way the department writes a date', () {
      expect(parseTypedDate('31/12/2026'), DateTime(2026, 12, 31));
      expect(parseTypedDate('1/2/2027'), DateTime(2027, 2, 1));
      expect(parseTypedDate('01.02.2027'), DateTime(2027, 2, 1));
      expect(parseTypedDate('01-02-2027'), DateTime(2027, 2, 1));
    });

    test('still reads an ISO date as ISO: four digits are a year', () {
      expect(parseTypedDate('2027-02-15'), DateTime(2027, 2, 15));
    });

    test('refuses what is not a date, and what is not a day in that month', () {
      expect(parseTypedDate('31/02/2026'), isNull);
      expect(parseTypedDate('2026-13-01'), isNull);
      expect(parseTypedDate('next tuesday'), isNull);
      expect(parseTypedDate(''), isNull);
    });
  });

  testWidgets('the dialog saves 31/12/2026 instead of staying open silently',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ResusRotaApp(store: store));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2800));
    await tester.tap(find.byKey(const Key('first-run-start-fresh')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), 'Emergency Department');
    await tester.enterText(fields.at(1), 'King Fahd Hospital');
    await tester.pump();
    for (var i = 0; i < 5; i++) {
      final next = find.text('Next');
      if (next.evaluate().isEmpty) break;
      await tester.tap(next.first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    await tester.tap(find.text('Add doctor').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final dialogFields = find.byType(TextField);
    await tester.enterText(dialogFields.at(0), 'Dr Test');
    // Start date: name, phone, email, role, target, then the two dates.
    await tester.enterText(dialogFields.at(5), '31/12/2026');
    await tester.pump();
    await tester.tap(find.text('A').last);
    await tester.pump();
    await tester.tap(find.text('Save').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    final doctors = store.config?.doctors ?? const <Doctor>[];
    expect(doctors, hasLength(1), reason: 'the dialog closed and kept the doctor');
    expect(doctors.single.startDate, '2026-12-31',
        reason: 'the typed date is stored in the form the engine compares');
  });
}
