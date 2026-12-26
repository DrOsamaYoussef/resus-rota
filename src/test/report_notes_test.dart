import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/ui/widgets.dart';

/// The month's report: what the engine reported, written where a head reads it.
///
/// The generator has always emitted these facts and NoteLine has always existed;
/// no screen mounted it, so a month that was short, over a ceiling or refused
/// its overtime looked exactly like a month that was fine. These tests hold the
/// three things that make the report usable: a known code reads as a sentence
/// with its numbers, an open post names the day and the code, and a code with no
/// sentence yet still shows its own name rather than a blank line or an object
/// dump - because a head cannot tell a missing translation from a fault in the
/// month.
Widget _app(Widget child) => MaterialApp(
      locale: const Locale('en'),
      supportedLocales: L10n.supported,
      localizationsDelegates: const [L10nDelegate()],
      home: Scaffold(body: Center(child: child)),
    );

/// The vocabulary the generator and the month engine emit today, taken from
/// their call sites. A new code that is neither drawn nor given a sentence
/// still renders - as its own name - which is what the test below notices.
const _emitted = <String>[
  'unfilledPost',
  'arrangementsTried',
  'surplusPlaced',
  'shortfall',
  'overCeiling',
  'shortOfNumbers',
  'surplusFairness',
  'overTarget',
  'overPosts',
  'overtimeGap',
  'overtimePlaced',
  'overtimeUnfilled',
  'overtimeRefused',
  'overtimeLastResort',
  'overtimeWithoutShortfall',
  'repairShort',
  'repairLocked',
];

/// The codes NoteLine draws with its own case. They compose their own words -
/// a doctor's name, a measure phrase, the engine's reason code - so they are
/// not expected to have a `note_<code>` key of their own.
const _drawn = <String>[
  'unfilledPost',
  'arrangementsTried',
  'repairShort',
  'repairLocked',
  'overCeiling',
];

void main() {
  testWidgets('a note with a known code reads as a sentence and its numbers',
      (tester) async {
    await tester.pumpWidget(_app(const NoteLine(
        note: ReportNote('shortfall', {'value': 3}))));
    await tester.pumpAndSettle();

    expect(find.textContaining('the cover is short'), findsOneWidget,
        reason: 'the engine code is written in the reader\'s language');
    expect(find.textContaining('3'), findsOneWidget,
        reason: 'and the number the engine reported travels with it');
    expect(find.textContaining('shortfall'), findsNothing,
        reason: 'the sentence is shown instead of the code, not beside it');
  });

  testWidgets('an open post names the day and the code', (tester) async {
    await tester.pumpWidget(_app(const NoteLine(note: ReportNote('unfilledPost',
        {'day': '2027-01-04', 'code': 'B*', 'reason': 'nobodyFree'}))));
    await tester.pumpAndSettle();

    expect(find.textContaining('2027-01-04'), findsOneWidget);
    expect(find.textContaining('B*'), findsOneWidget);
  });

  testWidgets('a code with no sentence yet still says what it is',
      (tester) async {
    await tester.pumpWidget(_app(const NoteLine(
        note: ReportNote('somethingNew', {'value': 7}))));
    await tester.pumpAndSettle();

    // Never blank: the code itself is the fallback, with its plain values.
    expect(find.textContaining('somethingNew'), findsOneWidget);
    expect(find.textContaining('7'), findsOneWidget);
    // And never an object dump: no braces, no map syntax.
    expect(find.textContaining('{'), findsNothing);
  });

  testWidgets('every code the engine emits today is drawn or has a sentence',
      (tester) async {
    expect(_emitted.toSet().containsAll(_drawn), isTrue,
        reason: 'every drawn code is a code the engine emits');
    expect(_drawn.length, lessThan(_emitted.length),
        reason: 'some codes fall through to the default branch, which needs a '
            'sentence');

    const l = L10n(Locale('en'), <String, String>{});
    final missing = <String>[
      for (final code in _emitted)
        if (!_drawn.contains(code) && l.t('note_$code') == 'note_$code') code,
    ];
    expect(missing, isEmpty,
        reason: 'a code that is neither drawn nor given a sentence renders as '
            'its own name, which reads to a head as a fault in the month');
  });
}
