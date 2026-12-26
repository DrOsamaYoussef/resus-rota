import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/l10n/l10n.dart';

/// Item 18: one conversion for numbers and dates, in both languages.
///
/// A date written inside an Arabic sentence came out with its digits reversed,
/// because the bidi algorithm lays a run of digits out with the right-to-left
/// sentence around it. The fix is one function - [L10n.digits] - that isolates
/// the run so it stays left to right, and every screen formats its numbers and
/// dates through it. These tests hold that line: the Arabic date is isolated,
/// the English date is untouched, and the widget really renders the Arabic one
/// inside a right-to-left app.
Widget _app(String language, Widget child) => MaterialApp(
      locale: Locale(language),
      supportedLocales: L10n.supported,
      // The same four delegates the app registers (lib/src/app.dart:34-39). With
      // L10nDelegate alone there is no MaterialLocalizations under an Arabic
      // locale - DefaultMaterialLocalizations only covers English - so Scaffold
      // throws while building and the test dies before it reaches an assertion.
      localizationsDelegates: const [
        L10nDelegate(),
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Directionality(
        textDirection:
            language == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(body: Center(child: child)),
      ),
    );

void main() {
  testWidgets('an Arabic date renders with its digits in order', (tester) async {
    late L10n l10n;
    await tester.pumpWidget(_app(
      'ar',
      Builder(builder: (context) {
        l10n = L10n.of(context);
        return Text(l10n.dayDate(DateTime(2026, 12, 21)));
      }),
    ));
    await tester.pumpAndSettle();

    final shown = l10n.dayDate(DateTime(2026, 12, 21));

    // The outcome, not a fragment: the day is one complete isolate, opened
    // before the digits and closed after them, and the digits inside it are in
    // order. The earlier version looked for the terminator in front of the
    // digits - a fragment that a correct string never contains - and failed on
    // a correct date.
    final run = RegExp(r'\u2066([0-9]+)\u2069').firstMatch(shown);
    expect(run, isNotNull,
        reason: 'the day is isolated as one complete run, opener before the '
            'digits and terminator after them');
    expect(run!.group(1), '21',
        reason: 'the digits are in order inside the isolate, so 21 cannot be '
            'laid out as 12');
    expect(shown, startsWith('\u2066'));
    expect(shown, contains(l10n.month(12)));

    // And the widget on screen is the same string, not a second formatting.
    expect(find.text(shown), findsOneWidget);
  });

  testWidgets('English is left exactly as it was', (tester) async {
    late L10n l10n;
    await tester.pumpWidget(_app(
      'en',
      Builder(builder: (context) {
        l10n = L10n.of(context);
        return Text(l10n.dayDate(DateTime(2026, 12, 21)));
      }),
    ));
    await tester.pumpAndSettle();

    expect(l10n.dayDate(DateTime(2026, 12, 21)), '21 December');
    expect(l10n.number(129), '129');
    expect(find.text('21 December'), findsOneWidget);
  });

  test('numbers, dates and timestamps go through the one conversion', () {
    // The conversion is exercised without a widget, so the rule is checked on
    // the function itself and not only on one screen. An empty map is enough:
    // the digits and the isolation are what is under test, not the words.
    const ar = L10n(Locale('ar'), <String, String>{});
    const en = L10n(Locale('en'), <String, String>{});

    expect(ar.number(12), '\u206612\u2069');
    expect(en.number(12), '12');
    expect(ar.number(-3), '\u2066-3\u2069');
    expect(ar.digits('11:05'), '\u206611:05\u2069');
    expect(ar.digits('ED'), 'ED', reason: 'a word has no digits to isolate');

    // The stored timestamp is read through the same door, and each value in it
    // is isolated on its own. Asking for each one separately rather than
    // counting isolates in the joined string: the count depends on how the
    // pieces were glued together, and the digits-only pattern never matched the
    // clock at all, because a clock has a colon in it. That is what made this
    // assertion read two where it expected three, on a correct string.
    final stamp = ar.stamp(DateTime(2026, 12, 21, 4, 35).toIso8601String());
    expect(ar.digits('21'), '\u206621\u2069');
    expect(ar.digits('2026'), '\u20662026\u2069');
    expect(ar.digits('04:35'), '\u206604:35\u2069');
    expect(stamp, contains(ar.digits('21')),
        reason: 'the day carries its own isolate');
    expect(stamp, contains(ar.digits('2026')),
        reason: 'the year carries its own isolate');
    expect(stamp, contains(ar.digits('04:35')),
        reason: 'the clock carries its own isolate, colon and all');
  });
}
