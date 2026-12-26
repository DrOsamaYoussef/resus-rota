import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
// Used to stand in for the OS picker only. The real XFile, workbook and store
// are used from the first byte of the selected file through a device reload.
// ignore: depend_on_referenced_packages
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:resus_rota/src/import/workbook_import.dart';
import 'package:resus_rota/src/import/xlsx_archive.dart';
import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/theme/theme.dart';
import 'package:resus_rota/src/ui/import_month.dart';
import 'package:resus_rota/src/ui/month.dart';

final _fixtureDir = 'test/fixtures/excel_import';

class _Picker extends FileSelectorPlatform {
  final XFile? file;
  int calls = 0;
  _Picker(this.file);
  @override
  Future<XFile?> openFile(
      {List<XTypeGroup>? acceptedTypeGroups,
      String? initialDirectory,
      String? confirmButtonText}) async {
    calls++;
    return file;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    // Widget tests otherwise use the square Ahem test font, even when ThemeData
    // asks for Tajawal. Exercise the folded viewport with the shipped metrics.
    final fonts = FontLoader('Tajawal')
      ..addFont(rootBundle.load('assets/fonts/Tajawal-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Tajawal-Bold.ttf'));
    await fonts.load();
  });
  final confirm = find.byKey(const Key('confirm-workbook-import'));
  final start = find.byKey(const Key('start-workbook-import'));
  final picks = FileSelectorPlatform.instance;
  Future<AppStore> empty() async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    return store;
  }

  test(
      'different layout follows dates from actual Excel cells and embedded art relationships',
      () {
    final book = XlsxArchive.open(
        File('$_fixtureDir/alternate-layout.xlsx').readAsBytesSync());
    final sheet = SheetPlan.read(book).single;
    expect(sheet.period, DateTime.utc(2027, 3));
    expect(sheet.logos.single, startsWith('data:image/png;base64,'));
    expect(sheet.legend['mx'], 'Night 21:15 to 06:45');
    final config = firstDepartment(
        sheets: [sheet],
        id: 'new',
        name: 'Night clinic',
        hospital: 'Alder Hospital',
        logo: sheet.logos.single);
    expect(config.doctors.map((d) => d.name), ['Reed Example', 'Sky Example']);
    final read = sheet.preview(config)!;
    expect(read.ready, isTrue);
    expect(
        read.dayColumns.map((e) => e.value), List.generate(31, (i) => i + 1));
    expect(read.placed, 31);
    expect(config.shiftCodes.single.startMin, 21 * 60 + 15);
    expect(config.shiftCodes.single.endMin, 6 * 60 + 45);
    expect(read.toSchedule().state, MonthState.draft);
  });

  Future<_Picker> mount(WidgetTester tester, String? name, AppStore store,
      void Function(bool) onResult,
      {bool first = true}) async {
    final file = name == null
        ? null
        : XFile.fromData(File('$_fixtureDir/$name').readAsBytesSync(),
            name: name);
    const fontPath = String.fromEnvironment('IMPORT_ICON_FONT');
    if (fontPath.isNotEmpty) {
      await tester.runAsync(() async {
        final icons = FontLoader('MaterialIcons')
          ..addFont(Future.value(
              ByteData.sublistView(File(fontPath).readAsBytesSync())));
        await icons.load();
      });
    }
    final picker = _Picker(file);
    FileSelectorPlatform.instance = picker;
    addTearDown(() => FileSelectorPlatform.instance = picks);
    await tester.binding.setSurfaceSize(const Size(344, 882));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(RepaintBoundary(
      key: const Key('import-pixels'),
      child: AppScope(
          store: store,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: paletteById(store.themeId).toThemeData(),
            supportedLocales: L10n.supported,
            localizationsDelegates: const [
              L10nDelegate(),
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate
            ],
            home: Builder(
                builder: (context) => Scaffold(
                    body: FilledButton(
                        key: const Key('start-workbook-import'),
                        onPressed: () async {
                          if (first) {
                            onResult(
                                await importFirstRosterFlow(context, store));
                          } else {
                            await importRosterFlow(context, store, 2027, 1);
                          }
                        },
                        child: const Text('Open workbook')))),
          )),
    ));
    await tester.pumpAndSettle();
    return picker;
  }

  Future<void> captureReview(WidgetTester tester, String path) async {
    if (path.isEmpty) return;
    await tester.runAsync(() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const Key('import-pixels')));
      final image = await boundary.toImage();
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!
          .buffer
          .asUint8List();
      File(path).writeAsBytesSync(bytes);
      image.dispose();
    });
  }

  testWidgets(
      'clean device imports two independent unapproved months without typing',
      (tester) async {
    final store = await empty();
    bool? result;
    final picker =
        await mount(tester, 'two-months.xlsx', store, (r) => result = r);
    await tester.tap(start);
    await tester.pumpAndSettle();
    expect(picker.calls, 1);
    expect(store.config, isNull);
    expect(store.months, isEmpty);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
    expect(find.byKey(const Key('import-sheet-0')), findsOneWidget);
    expect(find.byKey(const Key('import-sheet-1')), findsOneWidget);
    await captureReview(tester, const String.fromEnvironment('IMPORT_CAPTURE'));
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(result, isTrue);
    final loaded = AppStore();
    await loaded.load();
    expect(loaded.config!.hospital, 'Northwind Hospital');
    expect(loaded.config!.name, 'Stepdown');
    expect(
        loaded.config!.doctors.map((d) => d.name), ['Rowan Test', 'Sage Test']);
    expect(loaded.config!.coverage, isEmpty);
    expect(loaded.config!.shiftCodes.single.durationMinutes, 720);
    expect(loaded.months.keys.toSet(), {'2027-01', '2027-02'});
    for (final (month, days) in [(1, 31), (2, 28)]) {
      final roster = loaded.monthFor(2027, month)!;
      expect(roster.isApproved, isFalse);
      expect(roster.days.length, days);
      expect(
          roster.days.values
              .expand((slots) => slots)
              .where((s) => s.filled)
              .length,
          days);
      expect(roster.terms.numbers.values.reduce((a, b) => a + b), days);
      expect(roster.terms.offDays.values.expand((days) => days).length, days);
      expect(roster.terms.importMapping, {'CX': 'shift', 'OFF': 'dayOff'});
      expect(
          roster.terms.settings!['workbookImport']['shiftCodes'], {'CX': 'CX'});
    }
  });

  testWidgets('an unreadable roster is never skipped without a choice',
      (tester) async {
    final store = await empty();
    bool? result;
    await mount(tester, 'unreadable-schedule.xlsx', store, (r) => result = r);
    await tester.tap(start);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    expect(store.months, isEmpty);
    final skip = find.byKey(const Key('skip-unreadable-sheet-1'));
    expect(skip.hitTestable(), findsOneWidget);
    await captureReview(
        tester, const String.fromEnvironment('IMPORT_CAPTURE_UNREADABLE'));
    await tester.tap(skip);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(result, isTrue);
    expect(store.months.keys, ['2027-01']);
  });

  testWidgets('an existing month is left alone when importing another month',
      (tester) async {
    final store = await empty();
    final sheets = SheetPlan.read(XlsxArchive.open(
        File('$_fixtureDir/two-months.xlsx').readAsBytesSync()));
    final config = firstDepartment(
        sheets: sheets,
        id: 'stepdown',
        name: 'Stepdown',
        hospital: 'Northwind Hospital');
    await store.saveConfig(config);
    await store.saveMonth(
        config.id, sheets.first.preview(config)!.toSchedule());
    final existing = store.monthFor(2027, 1)!.toJson();
    await mount(tester, 'two-months.xlsx', store, (_) {}, first: false);
    await tester.tap(start);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.tap(find.byKey(const Key('import-sheet-0')));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(store.monthFor(2027, 1)!.toJson(), existing);
    expect(store.monthFor(2027, 2)!.isApproved, isFalse);
    expect(tester.widget<MonthPage>(find.byType(MonthPage)).schedule.month, 2);
  });

  testWidgets('cancel at review is read-only', (tester) async {
    final store = await empty();
    bool? result;
    await mount(tester, 'alternate-layout.xlsx', store, (r) => result = r);
    await tester.tap(start);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(result, isFalse);
    expect(store.config, isNull);
    expect(store.months, isEmpty);
  });
}
