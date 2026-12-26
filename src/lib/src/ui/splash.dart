import 'dart:async';

import 'package:flutter/material.dart';

import '../store/store.dart';

/// The app's own opening: the pulse draws, the name arrives, the tagline lands,
/// then stillness. The frames are the design's, not drawn here, and the ground
/// is the splash's own dark whatever palette the department picked - this is the
/// product's identity, not the department's.
///
/// The sequence is the approved one: 0, 250, 550, 900 ms, then still.
class SplashPage extends StatefulWidget {
  final VoidCallback onDone;
  final String languageCode;

  /// How long the last frame stays before the app takes over.
  final Duration hold;

  const SplashPage({
    super.key,
    required this.onDone,
    this.languageCode = 'en',
    this.hold = const Duration(milliseconds: 800),
  });

  /// The approved sequence. The first entry is when the splash appears.
  static const frames = [
    Duration.zero,
    Duration(milliseconds: 250),
    Duration(milliseconds: 550),
    Duration(milliseconds: 900),
  ];

  /// The splash's own ground, read off the artwork itself: every frame is
  /// 1170x2532 and its edge pixels are (30, 77, 59). The frames are drawn
  /// contained, so the ground is what shows beside them, and it has to be the
  /// artwork's own edge tone or that band reads as a different colour and the
  /// start screen looks like a box floating in the middle of the page.
  static const Color ground = Color(0xFF1E4D3B);

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> {
  /// Every frame is in the tree from the first build, so each is decoded before
  /// it is due. A frame that decodes late is a blank beat in the animation.
  static const _stamps = ['0', '250', '550', '900'];

  int _frame = 0;
  final List<Timer> _timers = [];

  @override
  void initState() {
    super.initState();
    for (var i = 1; i < SplashPage.frames.length; i++) {
      _timers.add(Timer(SplashPage.frames[i], () {
        if (mounted) setState(() => _frame = i);
      }));
    }
    _timers.add(Timer(
      SplashPage.frames.last + widget.hold,
      () {
        if (mounted) widget.onDone();
      },
    ));
  }

  @override
  void dispose() {
    for (final timer in _timers) {
      timer.cancel();
    }
    super.dispose();
  }

  String _asset(int frame) {
    final language = widget.languageCode == 'ar' ? 'ar' : 'en';
    return 'assets/splash/splash_${language}_${_stamps[frame]}.webp';
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      // The splash's own ground, fixed: it does not follow the palette. It is
      // the artwork's own edge tone (30, 77, 59), so a contained frame on a
      // viewport that is not 1170x2532 letterboxes into its own colour and the
      // splash covers the whole surface instead of reading as a box in the
      // middle of the screen.
      color: SplashPage.ground,
      child: SizedBox.expand(
        child: IndexedStack(
          index: _frame,
          alignment: Alignment.center,
          children: [
            for (var i = 0; i < _stamps.length; i++)
              Image.asset(
                _asset(i),
                fit: BoxFit.contain,
                alignment: Alignment.center,
                filterQuality: FilterQuality.high,
                gaplessPlayback: true,
              ),
          ],
        ),
      ),
    );
  }
}

/// The splash, then whatever comes after it.
class SplashGate extends StatefulWidget {
  final Widget child;
  const SplashGate({super.key, required this.child});

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> {
  bool _done = false;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    if (_done) return widget.child;
    return SplashPage(
      languageCode: store.languageCode,
      onDone: () => setState(() => _done = true),
    );
  }
}
