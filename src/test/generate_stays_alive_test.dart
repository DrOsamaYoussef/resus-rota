import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/engine/background.dart';
import 'package:resus_rota/src/engine/generator.dart';
import 'package:resus_rota/src/engine/ledger.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/month.dart';
import 'package:resus_rota/src/ui/shell.dart';

/// The head's complaint: press Generate, the screen freezes for seconds, and
/// the only sign the work is happening arrives after it has finished.
///
/// The fix is that the build leaves the screen's thread. What this holds is the
/// part that can be shown in a test: the frame that says "building" reaches the
/// screen while the build is still running, and it is gone when the build
/// answers. The engine below is a stand-in that takes a known time, so the test
/// measures the wait instead of hoping for one.
///
/// Where: the month screen. The button left Today on 24 December (it is a link
/// there now), and it lives on the month card, which is where a rebuild belongs.
/// The behaviour is the same one; only its address changed.
class _SlowGeneration extends BackgroundGeneration {
  _SlowGeneration({required this.waits});

  final List<Duration> waits;

  @override
  Future<MonthSchedule?> run(DepartmentConfig config, int year, int month,
      {int seed = 0,
      MonthSchedule? previousMonth,
      MonthSchedule? existing,
      DateTime? frozenUntil,
      YearLedger? ledger,
      int attempts = 600,
      void Function(int done, int total)? onProgress,
      // The interface carries the search's own status beside the count (the
      // bar's stage and cover). This fake builds a month in one go, so it has
      // nothing to say about the search and takes the parameter to keep the
      // override complete.
      void Function(GenerationStatus status)? onStatus}) async {
    for (final w in waits) {
      await Future<void>.delayed(w);
    }
    return RosterEngine(config,
            seed: seed, previousMonth: previousMonth, existing: existing)
        .generate(year, month);
  }
}

void main() {
  DepartmentConfig department() => const DepartmentConfig(
        id: 'dept-alive',
        name: 'Emergency Department',
        hospital: 'Example Hospital',
        headName: 'Dr Head',
        weekendDays: [6, 7],
        coverage: {
          1: ['A', 'N'],
          2: ['A', 'N'],
          3: ['A', 'N'],
          4: ['A', 'N'],
          5: ['A', 'N'],
          6: ['A', 'N'],
          7: ['A', 'N'],
        },
        shiftCodes: [
          ShiftCode(code: 'A', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
          ShiftCode(code: 'N', startMin: 20 * 60, endMin: 8 * 60, label: 'Night'),
        ],
        doctors: [
          Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
          Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
          Doctor(id: 'doc-three', name: 'Dr Three', targetShifts: 14),
          Doctor(id: 'doc-four', name: 'Dr Four', targetShifts: 14),
        ],
        // Rule 2: a month is not built for a department whose steps were never
        // confirmed, and this fixture is a department that has been set up.
        confirmedSteps: {'hospital', 'codes', 'cover', 'limits', 'doctors'},
      );

  Future<AppStore> readyStore() async {
    SharedPreferences.setMockInitialValues({});
    final store = AppStore();
    await store.load();
    await store.saveDepartment(department());
    await store.setActiveDepartment('dept-alive');
    return store;
  }


  testWidgets('the month card says it is building while the build still runs',
      (tester) async {
    final store = await readyStore();
    // A month already built, so the month screen shows the card and its
    // rebuild button rather than the empty state.
    await store.saveMonthForActive(
        RosterEngine(department(), seed: 202612).generate(2026, 12));
    store.generation = _SlowGeneration(waits: const [
      Duration(seconds: 1),
      Duration(seconds: 1),
      Duration(seconds: 1),
    ]);

    await tester.pumpWidget(AppScope(
      store: store,
      child: MaterialApp(
        home: const HomeShell(),
      ),
    ));
    await tester.pump();

    // The month destination, by its own label on the bar.
    await tester.tap(find.text('Month').last);
    // pump, not pumpAndSettle: the shell owns a clock and the month table
    // animates, so settling is not guaranteed and this test is not about it.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Rebuilding moved into the month's own menu when the screen was rebuilt to
    // the approved design: the door is the chevron beside Approve. The test
    // follows the door to where it now lives instead of the old button.
    final menu = find.byKey(const Key('month-menu'));
    // Approve moved under the grid (his decision, 27 December), and the menu
    // rides beside it, so the row is below the fold and the page's lazy list has
    // not built it. The door is the same door; the test scrolls the month's own
    // list to reach it. It is not a weakened assertion: the test still presses
    // the door and still checks that the month is rebuilt.
    await tester.scrollUntilVisible(menu, 300,
        scrollable: find
            .descendant(
                of: find.byType(MonthPage),
                matching: find.byType(Scrollable))
            .first);
    await tester.pump();
    expect(menu, findsOneWidget,
        reason: 'the month screen has no menu, so there is no way to build the '
            'month a second time');
    await tester.ensureVisible(menu);
    await tester.pump();

    await tester.tap(menu);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final rebuild = find.text('Generate again');
    expect(rebuild, findsOneWidget,
        reason: 'the menu does not offer to build the month again');
    await tester.tap(rebuild);
    // One frame only: the build is still waiting on the stand-in.
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget,
        reason: 'the screen showed nothing while the month was being built, '
            'so the button looked dead for the whole wait');
    expect(find.text('Building the month'), findsOneWidget);

    // Let the stand-in finish, then the indicator has to be gone.
    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}

