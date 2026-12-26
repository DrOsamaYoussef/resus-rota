// Item 50 - Arabic and English, with one written rule for digits and dates.
//
// Where the rule comes from: the build order's item 18, "Arabic and English,
// with one written rule for digits and dates" (the plan of 22 December 2026,
// which records that the first Flutter build failed on reversed digits and that
// the written rule was still owed), carried into PRODUCT_SPEC.md as R-10 and
// enforced there by G-20: forbidden, a sentence, a label or a date that exists
// in one language only, or a date whose digits reverse; mandatory, every
// sentence a user reads is translatable and dates follow one written rule.
//
// The rules document itself (v1.20) states no language rule - rule 50 there is
// print, export and share - so this file does not cite it for one, and the rule
// is stated once, in lib/src/l10n/l10n.dart, above `t`.
//
// What this file proves, and how:
//  1. the two maps carry the same keys, so no sentence can exist in one
//     language only (G-20);
//  2. every key a screen asks for is in both maps, including the families a key
//     is built for (month_12, weekday_3, kind_shift, importP_...);
//  3. every file that carries Arabic outside the maps is registered in
//     `inlineProse`, and no entry in that list has gone stale - this is the
//     audit the plan of 22 December asked for, the one that can see every
//     sentence a reader reads;
//  4. the digits rule itself: a number inside an Arabic sentence is isolated as
//     a left-to-right run - in a translated template, in a count, in a date, in
//     a month-and-year and in a rule label - and English is untouched;
//  5. no screen writes a number straight into a `Text`, and no screen lays out
//     by left and right. Both are source scans: they prove what the source says,
//     not what a particular frame renders, and they are written to fail on the
//     next screen that forgets the rule rather than on the ones that keep it.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/theme/theme.dart';
import 'package:resus_rota/src/ui/month_table.dart';

const String _l10nFile = 'lib/src/l10n/l10n.dart';

List<File> _dartFiles(String dir) => Directory(dir)
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith('.dart'))
    .toList();

/// The keys of one map in l10n.dart, in the order they are written.
List<String> _keys(String source, String map) {
  final start = source.indexOf('const Map<String, String> $map = {');
  expect(start, greaterThan(0), reason: 'the map $map is in $_l10nFile');
  final end = source.indexOf('\n};', start);
  expect(end, greaterThan(start), reason: 'the map $map has an end');
  final body = source.substring(start, end);
  return [
    for (final m
        in RegExp(r"^\s*'([A-Za-z0-9_]+)':", multiLine: true).allMatches(body))
      m.group(1)!,
  ];
}

void main() {
  test('the two maps carry the same keys, and none of them twice', () {
    final source = File(_l10nFile).readAsStringSync();
    final en = _keys(source, '_en');
    final ar = _keys(source, '_ar');

    expect(en.length, en.toSet().length,
        reason: 'an English key is written once');
    expect(ar.length, ar.toSet().length,
        reason: 'an Arabic key is written once');

    final onlyEnglish = en.toSet().difference(ar.toSet()).toList()..sort();
    final onlyArabic = ar.toSet().difference(en.toSet()).toList()..sort();
    expect(onlyEnglish, isEmpty,
        reason: 'these keys are English only, so the sentence they carry does '
            'not exist in Arabic: $onlyEnglish');
    expect(onlyArabic, isEmpty,
        reason: 'these keys are Arabic only, so the sentence they carry does '
            'not exist in English: $onlyArabic');
    expect(en, isNotEmpty, reason: 'the maps are the app\'s sentences');
  });

  test('every key a screen asks for is in both maps', () {
    final source = File(_l10nFile).readAsStringSync();
    final en = _keys(source, '_en').toSet();
    final ar = _keys(source, '_ar').toSet();

    final literal = <String>{};
    final families = <String>{};
    for (final file in _dartFiles('lib')) {
      final text = file.readAsStringSync();
      for (final m
          in RegExp(r"\.t\('([A-Za-z0-9_]+)'\)").allMatches(text)) {
        literal.add(m.group(1)!);
      }
      // A key the code builds from a value: "month_$m", "kind_$k",
      // "importP_${p.key}". The family has to exist in both maps even though no
      // single key can be read out of the source.
      for (final m
          in RegExp(r"\.t\('([A-Za-z0-9_]+?)\$\{?").allMatches(text)) {
        families.add(m.group(1)!);
      }
    }

    expect(literal, isNotEmpty,
        reason: 'the scan found the screens\' keys at all');
    final missing = <String>[
      for (final key in literal)
        if (!en.contains(key) || !ar.contains(key)) key,
    ]..sort();
    expect(missing, isEmpty,
        reason: 'these keys are asked for by a screen and are missing from a '
            'map, so that screen shows the key itself: $missing');

    for (final prefix in families) {
      expect(en.where((k) => k.startsWith(prefix)), isNotEmpty,
          reason: 'the family "${prefix}..." is built by the code and no '
              'English key starts with it');
      expect(ar.where((k) => k.startsWith(prefix)), isNotEmpty,
          reason: 'the family "${prefix}..." is built by the code and no '
              'Arabic key starts with it');
    }

    // The closed families, complete rather than sampled: twelve months and
    // seven weekdays in the three forms the screens use.
    for (var m = 1; m <= 12; m++) {
      for (final key in ['month_$m']) {
        expect(en.contains(key) && ar.contains(key), isTrue,
            reason: '$key is missing from a map');
      }
    }
    for (var w = 1; w <= 7; w++) {
      for (final key in [
        'weekday_$w',
        'weekday_short_$w',
        'weekday_letter_$w',
      ]) {
        expect(en.contains(key) && ar.contains(key), isTrue,
            reason: '$key is missing from a map');
      }
    }
  });

  test('every sentence a reader sees is in the maps or registered as inline',
      () {
    final arabic = RegExp('[\u0600-\u06FF]');
    final registered = inlineProse.toSet();
    final found = <String>{};

    for (final file in _dartFiles('lib')) {
      final path = file.path.replaceAll('\\', '/');
      if (path == _l10nFile) continue;
      if (!arabic.hasMatch(file.readAsStringSync())) continue;
      found.add(path.startsWith('lib/') ? path.substring(4) : path);
    }

    final unregistered = found.difference(registered).toList()..sort();
    expect(unregistered, isEmpty,
        reason: 'these files carry Arabic outside the key maps and are not in '
            'L10n.inlineProse, so the audit cannot see the sentences they '
            'show: $unregistered. Move the sentence into both maps, or register '
            'the file with the reason it is not a key.');

    final stale = registered.difference(found).toList()..sort();
    expect(stale, isEmpty,
        reason: 'these files are registered in L10n.inlineProse and no longer '
            'carry Arabic, so the list is describing a screen that changed: '
            '$stale');

    for (final entry in registered) {
      expect(File('lib/$entry').existsSync(), isTrue,
          reason: 'L10n.inlineProse names lib/$entry, which does not exist');
    }
  });

  group('the digits rule', () {
    // The real maps, loaded the way the app loads them - not
    // `L10n(Locale('ar'), <String, String>{})`.
    //
    // An empty map is not an Arabic table: t() answers `_m[key] ?? _en[key]`,
    // so a key the empty map does not carry comes back in English while the
    // locale says Arabic. A test built on one compares an Arabic sentence with
    // an English string and can never pass.
    late L10n ar;
    late L10n en;
    setUpAll(() async {
      ar = await const L10nDelegate().load(const Locale('ar'));
      en = await const L10nDelegate().load(const Locale('en'));
    });

    test('a digit written in the sentence is isolated by t', () {
      // Where the isolation happens: inside t(), on the digits the value itself
      // carries. This key carries a date in its own text, so it is the honest
      // one to prove that with.
      final sentence = ar.t('startDateBad');
      expect(sentence, contains('\u20662027-02-15\u2069'),
          reason: 'the date the sentence carries is one left-to-right run: '
              '$sentence');
      expect(en.t('startDateBad'), contains('2027-02-15'));
      expect(en.t('startDateBad'), isNot(contains('\u2066')),
          reason: 'English carries no isolate at all');
    });

    test('a number substituted into a template is isolated by the caller', () {
      // A placeholder is not a digit, so t() has nothing to isolate in "the
      // month carries {n} shifts": the number is substituted after t() returns,
      // and the caller wraps it with digits(). That is the composition every
      // screen uses - widgets.dart fills aboveTheMinimum and belowTheMinimum
      // exactly this way - so this test holds the composition, not a wish that
      // the value had an isolate written into it around the placeholder.
      final template = ar.t('aboveTheMinimum');
      expect(RegExp('[\u0600-\u06FF]').hasMatch(template), isTrue,
          reason: 'the sentence really is the Arabic one: $template');
      expect(template, contains('{n}'),
          reason: 'the placeholder is where the number goes');
      expect(template, isNot(contains('\u2066')),
          reason: 'the value carries no digit of its own, so t() isolates none');

      final sentence = template.replaceAll('{n}', ar.digits('129'));
      expect(sentence, contains('\u2066129\u2069'),
          reason: 'the number is one left-to-right run inside the Arabic '
              'sentence, so 129 cannot be laid out as 921');

      final english =
          en.t('aboveTheMinimum').replaceAll('{n}', en.digits('129'));
      expect(english, contains('129'));
      expect(english, isNot(contains('\u2066')));
    });

    test('each run is isolated on its own, and the sentence is not wrapped',
        () {
      final sentence = ar.isolateDigits('فيه 21 شيفت و 3 أيام');
      expect(sentence, contains('\u206621\u2069'));
      expect(sentence, contains('\u20663\u2069'));
      expect(sentence, startsWith('فيه '),
          reason: 'the words stay outside the isolates: wrapping the whole '
              'sentence would make it a left-to-right paragraph and turn the '
              'Arabic around');
      expect(sentence, isNot(contains('\u2066فيه')));
      expect(ar.isolateDigits('لا أرقام هنا'), 'لا أرقام هنا');
      expect(en.isolateDigits('21 shifts'), '21 shifts');
    });

    test('a number, a count, a date, a month and a rule label', () {
      expect(ar.digits('21'), '\u206621\u2069');
      expect(ar.digits('11:05'), '\u206611:05\u2069');
      expect(en.digits('21'), '21');

      expect(ar.count('shift', 3), '\u20663\u2069 شيفتات');
      expect(en.count('shift', 3), '3 shifts');
      expect(en.count('shift', 1), '1 shift');

      final day = ar.dayDate(DateTime(2026, 12, 5));
      expect(day, contains('\u20665\u2069'));
      expect(day, contains(ar.month(12)));
      expect(day, isNot(contains('12')));
      expect(en.dayDate(DateTime(2026, 12, 5)), '5 December');

      final month = ar.monthYear(2026, 12);
      expect(month, contains(ar.month(12)));
      expect(month, contains('\u20662026\u2069'));
      expect(en.monthYear(2026, 12), 'December 2026');

      expect(ar.ruleLabel(33), contains('\u206633\u2069'));
      expect(en.ruleLabel(33), 'Rule 33');
    });

    test('a stored date is read, never printed, and survives a round trip', () {
      final label = ar.dateKeyLabel('2026-12-05');
      expect(label, contains(ar.month(12)));
      expect(label, contains('\u20665\u2069'));
      expect(label, isNot(contains('2026-12-05')),
          reason: 'the ISO form is the record, not what a head reads');

      // A value that has been through a sentence can come back with the bidi
      // characters still in it; it must still parse.
      final marked = '\u20662026\u2069-\u206612\u2069-\u206605\u2069';
      expect(ar.dateKeyLabel(marked), label);
      // A local timestamp, so the clock in it is the clock the app shows
      // whatever timezone the machine running the tests is in.
      expect(ar.stamp(DateTime(2026, 12, 5, 4, 35).toIso8601String()),
          contains(ar.digits('04:35')));
    });

    test('a breach sentence isolates the hours and the cap it names', () {
      final sentence = ar.breachText(
        'hoursDay',
        {'h': '11.5', 'cap': '12'},
        '11.5 hours in one day against a ceiling of 12',
      );
      expect(sentence, contains('\u206611.5\u2069'),
          reason: 'an hour with a decimal point is one run, not two');
      expect(sentence, contains('\u206612\u2069'));
    });
  });

  test('no screen writes a number straight into a Text', () {
    // The door: any of these, inside the literal, means the number went through
    // the rule. t() is included because it isolates the digit runs of the
    // sentence it returns.
    final door = RegExp(
        r'l\.(digits|isolateDigits|number|count|dayDate|dateKeyLabel|stamp|monthYear|t)\(');
    final text = RegExp(r"Text\(\s*'((?:[^'\\]|\\.)*)'");
    final offenders = <String>[];

    for (final file in _dartFiles('lib/src/ui')) {
      final source = file.readAsStringSync();
      for (final m in text.allMatches(source)) {
        final literal = m.group(1)!;
        if (!literal.contains(r'$')) continue;
        if (door.hasMatch(literal)) continue;
        final line = '\n'.allMatches(source.substring(0, m.start)).length + 1;
        offenders.add('${file.path}:$line  $literal');
      }
    }

    expect(offenders, isEmpty,
        reason: 'these Texts put a value straight into the widget without the '
            'one rule for digits and dates, so in Arabic the number can come '
            'out reversed:\n${offenders.join('\n')}');
  });

  test('no screen lays out by left and right', () {
    // A Row mirrors in a right-to-left locale; a padding, an alignment, a border
    // and a text alignment written as left or right do not. The same screens
    // carried all four, which is what he saw on an Arabic screen.
    final forbidden = <RegExp>[
      RegExp(r'EdgeInsets\.only\([^)]*\b(?:left|right):'),
      RegExp(r'Alignment\.center(?:Left|Right)'),
      RegExp(r'TextAlign\.(?:left|right)'),
      RegExp(r'\b(?:left|right):\s*BorderSide'),
      RegExp(r'Positioned\([^)]*\b(?:left|right):'),
    ];
    final offenders = <String>[];

    for (final file in _dartFiles('lib/src/ui')) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        for (final rule in forbidden) {
          if (rule.hasMatch(lines[i])) {
            offenders.add('${file.path}:${i + 1}  ${lines[i].trim()}');
            break;
          }
        }
      }
    }

    expect(offenders, isEmpty,
        reason: 'these lines lay a screen out by left and right, so the screen '
            'does not mirror in Arabic. Use the directional form - '
            'EdgeInsetsDirectional, AlignmentDirectional, TextAlign.start/end, '
            'BorderDirectional, PositionedDirectional:\n'
            '${offenders.join('\n')}');
  });

  testWidgets('the month grid in Arabic is right to left and its days are runs',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // A small department and a month of it, invented here as every fixture in
    // this suite is: nothing of a real department.
    const department = DepartmentConfig(
      id: 'dept-item50',
      name: 'Example Department',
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
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
      ],
    );

    final month = RosterEngine(department, seed: 202612).generate(2026, 12);
    final dates = [for (final key in month.orderedDates) parseDateKey(key)];

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ar'),
      supportedLocales: L10n.supported,
      localizationsDelegates: const [
        L10nDelegate(),
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: paletteById('clinical_navy').toThemeData(),
      home: Scaffold(
        body: MonthTable(
          schedule: month,
          config: department,
          dates: dates,
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final context = tester.element(find.byType(MonthTable));
    expect(Directionality.of(context), TextDirection.rtl,
        reason: 'an Arabic app lays its screens out right to left');

    final l = L10n.of(context);
    expect(l.isArabic, isTrue);
    // The first day's number in the header is the isolated form, not the raw
    // one: this is the cell that used to reverse on an Arabic screen.
    expect(find.text(l.digits('1')), findsWidgets,
        reason: 'the day number is written through the one rule');

    // And nothing else on the screen carries a bare number: every number in an
    // Arabic screen is a run of its own, which is the rule stated once.
    final bare = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data ?? '')
        .where((s) => RegExp(r'^[0-9]+$').hasMatch(s))
        .toList();
    expect(bare, isEmpty,
        reason: 'these Texts hold a number that did not go through the rule: '
            '$bare');
  });
}
