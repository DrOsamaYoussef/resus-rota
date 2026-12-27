import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/ui/shell.dart';
import 'package:resus_rota/src/validation/validator.dart';

/// His rule, 27 December 2026: one fact is one line. A sentence a rule repeats
/// over several days is gathered into one line carrying the days it covers, the
/// count sits on a line of its own, and the line has one shape whatever the
/// number of days.
///
/// The grouping tests use a sentence with no day in it, because the day must
/// come from the breach and never from the prose; the last test takes the real
/// cover sentence from the map and checks the day is placed before it.
void main() {
  late L10n en;
  late L10n ar;

  setUpAll(() async {
    en = await const L10nDelegate().load(const Locale('en'));
    ar = await const L10nDelegate().load(const Locale('ar'));
  });

  const sentence = 'on the cover and no doctor is allowed to work it';

  RuleBreach day(String d, {String? doctor}) => RuleBreach(
        sentence,
        doctor: doctor,
        date: '2026-01-$d',
      );

  List<RuleBreach> everyDayOfJanuary() => [
        for (var d = 1; d <= 31; d++) day(d.toString().padLeft(2, '0')),
      ];

  test('thirty-one identical days are one line, and the day keeps its place',
      () {
    final lines = breachLines(en, everyDayOfJanuary());
    expect(lines, hasLength(1),
        reason: 'the same sentence 31 times is one fact about 31 days');
    // The same shape as a one-day row: days second, sentence last.
    expect(
        lines.single,
        '${en.dateKeyLabel('2026-01-01')}-${en.dateKeyLabel('2026-01-31')}'
        ' - $sentence');
  });

  test('a split set of days reads as its runs', () {
    const days = ['01', '02', '03', '04', '05', '06', '12', '13', '14', '22'];
    final line = breachLines(en, [for (final d in days) day(d)]).single;
    expect('\u00b7'.allMatches(line), hasLength(2),
        reason: 'three runs: 1-6, 12-14 and 22');
    expect(line, contains(en.dateKeyLabel('2026-01-22')));
    expect(line, endsWith(' - $sentence'));
  });

  test('a day reported twice is one day, not a range', () {
    final line = breachLines(en, [day('04'), day('04')]).single;
    expect(line, '${en.dateKeyLabel('2026-01-04')} - $sentence',
        reason: 'the same day twice is one day; a range from it to itself '
            'would say two days happened');
  });

  test('a date that is not yyyy-MM-dd is printed, not dropped', () {
    final line = breachLines(en, [day('4/1/2026')]).single;
    expect(line, contains('4/1/2026'),
        reason: 'a day this screen cannot read is still a day the head reads');
  });

  test('a line with no day has no empty place where the day would be', () {
    final line = breachLines(en, [const RuleBreach(sentence)]).single;
    expect(line, sentence);
    expect(' - '.allMatches(line), hasLength(0));
  });

  test('the days are gathered in the reader\'s language too', () {
    final lines = breachLines(ar, everyDayOfJanuary());
    expect(lines, hasLength(1));
    expect(lines.single, contains(ar.dateKeyLabel('2026-01-31')));
  });

  test('two doctors on the same reason keep a line each', () {
    final lines = breachLines(en, [
      day('04', doctor: 'Dr One'),
      day('05', doctor: 'Dr One'),
      day('04', doctor: 'Dr Two'),
    ]);
    expect(lines, hasLength(2),
        reason: 'rule 23 is per doctor: one doctor\'s days gather, two doctors '
            'do not');
    expect(lines[0],
        'Dr One - ${en.dateKeyLabel('2026-01-04')}-'
        '${en.dateKeyLabel('2026-01-05')} - $sentence');
    expect(lines[1], 'Dr Two - ${en.dateKeyLabel('2026-01-04')} - $sentence');
  });

  test('one breach on one day keeps the shape it had', () {
    final lines = breachLines(en, [day('04', doctor: 'Dr One')]);
    expect(lines.single,
        'Dr One - ${en.dateKeyLabel('2026-01-04')} - $sentence');
  });

  test('the count carries its word: 5 breaches, 1 breach', () {
    // His rule, 27 December 2026: the number under the list said nothing about
    // what it counted. It reads as a phrase now, in both numbers.
    expect(en.breachCount(5), '5 breaches');
    expect(en.breachCount(1), '1 breach');
    // The Arabic shapes, written out: the plural for a count that is not one,
    // and the singular phrase for one, with the number isolated like every
    // other number the app prints.
    expect(ar.breachCount(5), '${ar.isolateDigits('5')} مخالفات');
    expect(ar.breachCount(1), 'مخالفة واحدة');
  });

  testWidgets('the count line hides at zero and shows at one and five',
      (tester) async {
    Future<List<String>> shown(int count, Locale locale) async {
      await tester.pumpWidget(MaterialApp(
        locale: locale,
        // The same four delegates the app registers: L10nDelegate alone leaves
        // no MaterialLocalizations under an Arabic locale, and Scaffold throws
        // before the assertion runs.
        localizationsDelegates: const [
          L10nDelegate(),
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: Scaffold(body: BreachCountLine(count: count)),
      ));
      await tester.pumpAndSettle();
      return tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? '')
          .where((t) => t.isNotEmpty)
          .toList();
    }

    expect(await shown(0, const Locale('en')), isEmpty,
        reason: 'a count of nothing is not a line');
    expect(await shown(1, const Locale('en')), ['1 breach']);
    expect(await shown(5, const Locale('en')), ['5 breaches']);
    final arabic = await shown(5, const Locale('ar'));
    expect(arabic, hasLength(1));
    expect(arabic.single, contains(ar.isolateDigits('5')));
  });

  test('the cover sentence is the map\'s own, and the day sits before it', () {
    // The app's sentence, not a copy of it: the screen must show what the map
    // says, including the reason it gives the doctor, and the day must come
    // from the breach rather than from the prose.
    final text = en.breachText('coverNoOneAllowed', const {'code': 'D'}, '');
    expect(text, isNotEmpty);
    final line = breachLines(en, [
      RuleBreach('fallback',
          date: '2026-01-06',
          key: 'coverNoOneAllowed',
          args: const {'code': 'D'}),
    ]).single;
    expect(line, '${en.dateKeyLabel('2026-01-06')} - $text');
  });

  test('in Arabic, the Latin parts keep their own direction', () {
    final line = breachLines(ar, [day('04', doctor: 'Dr One')]).single;
    for (final part in line.split(' - ')) {
      final latin = RegExp(r'[A-Za-z]').hasMatch(part);
      expect(part.startsWith('\u2066') && part.endsWith('\u2069'), latin,
          reason: 'a Latin part inside an Arabic page is drawn in the page\'s '
              'direction without its own isolate, and "off by 1.65" comes out '
              '"off 1 by 1.65"; an Arabic part is left with the page');
    }
  });

  test('an English page is untouched', () {
    final line = breachLines(en, [day('04', doctor: 'Dr One')]).single;
    expect(line.contains('\u2066'), isFalse);
  });
}
