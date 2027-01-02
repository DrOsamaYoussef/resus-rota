// The one place the interface reads the wall clock.
//
// 2 January 2027: three failures in one family came from a screen reading two
// clocks. Today's card was handed a clock (`ResusRotaApp(now: ...)`), the month
// tab beside it read `DateTime.now()` directly, and a screen held still on
// 31 December 2026 printed "Thu 31 December" over "January 2027". Fixing one
// call site at a time let the same bug back in three times, so the read lives
// here and `test/ui_clock_is_one_test.dart` fails if `DateTime.now()` appears
// anywhere else under src/lib/src/ui/.
//
// A test pins the clock with [setUiClockForTest]; null means the device clock.
import 'package:flutter/foundation.dart';

DateTime Function()? _testClock;

/// THE ALLOWED CLOCK READ - the only `DateTime.now()` under src/lib/src/ui/.
DateTime appNow() => _testClock?.call() ?? DateTime.now();

/// Pin the interface clock for a test. Call with null in tearDown.
@visibleForTesting
void setUiClockForTest(DateTime Function()? clock) => _testClock = clock;
