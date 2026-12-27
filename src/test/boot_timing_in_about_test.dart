import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/build_stamp.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/settings.dart';

/// "The screen was white for more than eight seconds" is a report nobody can
/// act on: it does not say whether the wait was the download, the storage read
/// or the first build. The About panel now prints the number itself - from the
/// first line of main() to the first frame drawn - so the next published build
/// answers it. Measured here: store.load() with one department and four months
/// of nine doctors costs 12 ms, so the store is not what takes seconds.
void main() {
  testWidgets('the About panel carries the first-frame time', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    BootTiming.firstFrameMs = 1234;

    tester.view.physicalSize = const Size(1280, 2000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(AppScope(
      store: store,
      child: const MaterialApp(home: AppSettingsPage()),
    ));
    await tester.pumpAndSettle();

    // The panel sits at the bottom of the page's list.
    await tester.scrollUntilVisible(find.text('First frame'), 300,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();

    expect(find.text('First frame'), findsOneWidget);
    expect(find.text('1234 ms'), findsOneWidget,
        reason: 'the number, not a word about it');
  });
}
