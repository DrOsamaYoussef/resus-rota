// The empty-state chevron at his own width, in his own language.
//
// Measured on the integrator's run: the row of the two doors came out 404 px
// wide on a 390 screen in Arabic, so the chevron was cut off the edge. The
// English screen fitted, which is why the first test never saw it: the words
// are longer in Arabic, and a row that fits one language is not a row that
// fits the screen.

import 'dart:io';
import 'dart:typed_data';

import 'font_paths.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/shell.dart';

DepartmentConfig _department() => DepartmentConfig(
      id: 'dept-empty-menu-ar',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: const [6, 7],
      coverage: <int, List<String>>{
        for (var d = 1; d <= 7; d++) d: const ['A'],
      },
      shiftCodes: const [
        ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
      ],
      doctors: [
        for (var i = 1; i <= 3; i++)
          Doctor(id: 'doc-$i', name: 'Dr $i', targetShifts: 20),
      ],
      confirmedSteps: const {'hospital', 'codes', 'cover', 'limits', 'doctors'},
    );

bool _robotoLoaded = false;
bool _tajawalLoaded = false;
bool _iconsLoaded = false;

Future<void> _loadFonts() async {
  await loadGoldenFonts();
}

void main() {
  setUpAll(_loadFonts);

  testWidgets('in Arabic at 390 the two doors and the chevron fit the screen',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    final config = _department();
    await store.saveDepartment(config);
    await store.setActiveDepartment(config.id);
    await store.setLanguage('ar');

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(AppScope(
        store: store,
        // The delegates are what make `locale: ar` mean anything: without them
        // L10n.of(context) fell back to English, so this test measured English
        // words and its golden was the English screen under an Arabic name
        // (found 2 January 2027, when a layout fix left both files the same
        // 35,718 bytes). The app's own list, from app.dart.
        child: MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: const Locale('ar'),
            supportedLocales: L10n.supported,
            localizationsDelegates: const [
              L10nDelegate(),
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            // The app's own theme, which is where the Arabic face lives: without
            // it this screen drew every Arabic word as a box, because the
            // default test font has no Arabic glyphs and the golden was a
            // picture of tofu (found 2 January 2027).
            theme: ThemeData(fontFamily: 'Tajawal'),
            home: const HomeShell())));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.calendar_month_outlined).first);
    await tester.pumpAndSettle();

    final chevron = find.byKey(const Key('month-menu-empty'));
    final door = find.byKey(const Key('month-import-empty'));
    expect(chevron, findsOneWidget);
    expect(door, findsOneWidget);
    final a = tester.getRect(door);
    final b = tester.getRect(chevron);
    // ignore: avoid_print
    print('AR 390x844: import ${a.left}..${a.right} (w ${a.width}); '
        'chevron ${b.left}..${b.right} (w ${b.width}); '
        'row span ${a.left < b.left ? b.right - a.left : a.right - b.left}');
    expect(a.left, greaterThanOrEqualTo(0.0),
        reason: 'the import button starts inside the screen');
    expect(b.right, lessThanOrEqualTo(390.0),
        reason: 'the chevron ends inside the screen, in Arabic too');
    expect(a.overlaps(b), isFalse, reason: 'the two doors do not fight');

    await tester.tap(chevron);
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp),
        matchesGoldenFile('ui_sweep/month-empty-menu-ar-390.png'));
  });
}
