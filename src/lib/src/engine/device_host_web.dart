/// The web build has no WebView, so it has no device solver.
///
/// This is the same shape as the real host and it says no to everything, so
/// `generate.dart` needs no branch for the platform: the route asks the device,
/// the device says it cannot, and the month comes from the server or the
/// scaffold exactly as it did before.
library;

import 'package:flutter/widgets.dart';

import 'device_solve.dart';

class DeviceSolveHost {
  static bool get supported => false;

  Widget? get widget => null;

  Future<bool> start() async => false;

  Future<DeviceSolveOutcome> solve(Map<String, dynamic> request) async =>
      const DeviceSolveOutcome.failed('this build has no WebView to solve in');

  Future<void> stop() async {}

  Future<void> dispose() async {}
}
