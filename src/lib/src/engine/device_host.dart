/// The WebView that hosts the phone's solver, per platform.
///
/// There is a real one on the phone and a stub everywhere else, chosen at
/// compile time the way `background.dart` chooses between an isolate and the
/// page's own thread. The web build has no WebView and no `dart:io`, so it gets
/// the stub and never compiles the file that would break it.
library;

export 'device_host_io.dart' if (dart.library.html) 'device_host_web.dart';
