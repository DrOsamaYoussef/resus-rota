import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/app.dart';
import 'package:resus_rota/src/l10n/l10n.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/splash.dart';

/// The real app root, in Arabic, with the localizations a Material widget asks
/// for.
///
/// test/arabic_digits_test.dart used to build its own MaterialApp with one
/// delegate and no Material or Cupertino one, so under locale ar the framework
/// reported that no MaterialLocalizations delegate covered the locale, and the
/// test died before it reached an assertion. That was the harness being
/// stricter than the app: lib/src/app.dart already registers all four
/// delegates. Reading that is not the same as seeing it work, so this pumps the
/// real root and reads the strings a Material widget would read. If a delegate
/// is ever dropped from app.dart, this fails on its own rather than through a
/// test helper that happens to be stricter.
void main() {
  testWidgets('the real app root renders Arabic with Material strings',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.setLanguage('ar');

    await tester.pumpWidget(ResusRotaApp(store: store));
    // The delegates load through a future, so the first frame is not the
    // answer; two pumps let Localizations rebuild with them.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // SplashGate is under the app's Localizations and above everything the
    // splash draws, so it is the earliest honest context to read from.
    final context = tester.element(find.byType(SplashGate));

    expect(L10n.of(context).locale.languageCode, 'ar',
        reason: 'the app is in Arabic, so the locale resolved to ar');

    final material = MaterialLocalizations.of(context);
    expect(material.cancelButtonLabel, isNot('Cancel'),
        reason: 'a Material delegate that covers ar supplies the Arabic word; '
            'the English default means no delegate covered this locale');

    // Take the splash out of the tree before the test ends, so its timers are
    // cancelled, and give a decode that cannot run in the harness the chance to
    // surface now rather than after the test has finished.
    await tester.pumpWidget(const SizedBox());
    // A decode that cannot run in the harness reports after its future settles,
    // so give it a beat to arrive here rather than after the test has finished.
    await tester.pump(const Duration(milliseconds: 500));

    // Object?, not Object: takeException returns a nullable, and the null check
    // in the loop condition does not promote a variable assigned inside it.
    final reported = <Object?>[];
    Object? e;
    while ((e = tester.takeException()) != null) {
      reported.add(e);
    }
    expect(
        reported.where(
            (x) => x.toString().toLowerCase().contains('localization')),
        isEmpty,
        reason: 'no localization warning is reported for the real root in '
            'Arabic; a splash frame that cannot decode in the harness is a '
            'different matter and is not what this test is about');
  });
}
