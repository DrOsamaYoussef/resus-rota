import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:resus_rota/src/ui/splash.dart';

/// The start screen must fill the screen, not float in the middle of it.
///
/// The frames are 1170x2532 and are drawn contained, so a viewport that is not
/// that ratio letterboxes them. What makes that band invisible is the ground
/// behind them being the artwork's own edge tone: with any other dark the
/// letterbox reads as a different colour and the splash looks like a box
/// sitting in the middle of the page, which is what the owner saw on the site.
///
/// Two things are pinned here: the splash surface covers the whole viewport at
/// a phone width and at a wide one, and the ground is the colour measured off
/// the artwork rather than a colour chosen by hand.
void main() {
  Future<void> pumpAt(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: SplashPage(onDone: () {})));
    await tester.pump();
    // Decoding the frames is not what this test is about, and a decode that
    // cannot run in the harness must not hide the layout assertion.
    for (var i = 0; i < 10 && tester.takeException() != null; i++) {}
  }

  Future<void> dispose(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
  }

  for (final size in const [Size(390, 844), Size(1200, 800)]) {
    testWidgets(
        'the splash covers the whole viewport at '
        '${size.width.toInt()}x${size.height.toInt()}', (tester) async {
      await pumpAt(tester, size);

      expect(tester.getSize(find.byType(SplashPage)), size,
          reason: 'the page itself must fill the viewport');

      final grounds = find.descendant(
          of: find.byType(SplashPage), matching: find.byType(ColoredBox));
      expect(grounds, findsAtLeastNWidgets(1));
      expect(tester.widget<ColoredBox>(grounds.first).color, SplashPage.ground,
          reason: 'the ground must be the artwork edge tone, not another dark');
      expect(tester.getSize(grounds.first), size,
          reason: 'the ground must be full-bleed behind the contained frames');

      await dispose(tester);
    });
  }

  testWidgets('the ground is the colour measured off the artwork',
      (tester) async {
    // (30, 77, 59) read from the corner pixels of every splash frame.
    expect(SplashPage.ground, const Color(0xFF1E4D3B));
  });

  testWidgets('the frames are contained and centred', (tester) async {
    await pumpAt(tester, const Size(390, 844));
    final images = tester.widgetList<Image>(find.byType(Image)).toList();
    expect(images, isNotEmpty);
    for (final image in images) {
      expect(image.fit, BoxFit.contain);
      expect(image.alignment, Alignment.center);
    }
    await dispose(tester);
  });
}
