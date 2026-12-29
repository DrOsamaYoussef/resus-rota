// The grid's two new answers: a shift moves by drag, and an approved month's
// cell says it was edited by hand.
//
// His decision of 29 December 2026: a swap between two doctors needs the
// colleague first and then the head, and an approved month's grid learns that a
// cell was changed. His order of the same day, 00:47: a shift moves by drag
// rather than by week arrows.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';
import 'package:resus_rota/src/ui/month_table.dart';

DepartmentConfig _department() => const DepartmentConfig(
      id: 'dept-drag',
      name: 'Emergency Department',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      weekendDays: [6, 7],
      coverage: {
        1: ['A'], 2: ['A'], 3: ['A'], 4: ['A'], 5: ['A'], 6: ['A'], 7: ['A'],
      },
      // The core row prints A under every short day, so the two codes the cells
      // hold are ones it never prints: only they name a single cell.
      shiftCodes: [
        ShiftCode(code: 'B', startMin: 8 * 60, endMin: 16 * 60, label: 'Day'),
        ShiftCode(code: 'C', startMin: 15 * 60, endMin: 23 * 60, label: 'Late'),
      ],
      doctors: [
        Doctor(id: 'doc-one', name: 'Dr One', targetShifts: 14),
        Doctor(id: 'doc-two', name: 'Dr Two', targetShifts: 14),
      ],
    );

/// Day one holds two shifts, one per doctor; every other day is empty, so a
/// drag has exactly one pair of cells it can start from and land on.
MonthSchedule _month({
  MonthState state = MonthState.draft,
  List<AuditEntry> audit = const [],
}) {
  final days = <String, List<Slot>>{};
  for (var d = 1; d <= 31; d++) {
    final key = '2026-12-${d.toString().padLeft(2, '0')}';
    days[key] = d == 1
        ? <Slot>[
            Slot(code: 'B', doctorId: 'doc-one'),
            Slot(code: 'C', doctorId: 'doc-two'),
          ]
        : const <Slot>[];
  }
  return MonthSchedule(
    year: 2026,
    month: 12,
    days: days,
    report: const GenerationReport(required: 31, filled: 2),
    terms: const MonthTerms(numbers: {'doc-one': 14, 'doc-two': 14}),
    state: state,
    audit: audit,
  );
}

Widget _host(
  AppStore store,
  MonthSchedule month, {
  void Function(String from, String to)? onSwapCells,
  void Function(String doctorId, String key)? onEditCell,
}) =>
    AppScope(
      store: store,
      child: MaterialApp(
        home: Scaffold(
          body: MonthTable(
            schedule: month,
            config: _department(),
            dates: [for (final key in month.orderedDates) parseDateKey(key)],
            focusDay: DateTime(2026, 12, 1),
            onEditCell: onEditCell,
            onSwapCells: onSwapCells,
          ),
        ),
      ),
    );

Future<AppStore> _store() async {
  SharedPreferences.setMockInitialValues({});
  final store = AppStore();
  await store.load();
  await store.saveDepartment(_department());
  return store;
}

/// A long press and a move, which is the gesture the grid listens for: a plain
/// drag would be read as a scroll.
Future<void> _dragOnto(WidgetTester tester, Finder from, Finder onto) async {
  final gesture = await tester.startGesture(tester.getCenter(from));
  await tester.pump(const Duration(milliseconds: 700));
  await gesture.moveTo(tester.getCenter(onto));
  await tester.pump();
  await gesture.up();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  testWidgets('a shift dragged onto another cell hands back both cells',
      (tester) async {
    final store = await _store();
    String? from;
    String? to;
    await tester.pumpWidget(_host(store, _month(), onSwapCells: (a, b) {
      from = a;
      to = b;
    }));
    await tester.pump();

    await _dragOnto(tester, find.text('B'), find.text('C'));

    expect(from, '2026-12-01#doc-one',
        reason: 'the cell the shift came from: its day and its doctor');
    expect(to, '2026-12-01#doc-two',
        reason: 'and the cell it was dropped on');
  });

  testWidgets('an empty cell is not a place a shift can land', (tester) async {
    final store = await _store();
    await tester.pumpWidget(_host(store, _month(), onSwapCells: (a, b) {}));
    await tester.pump();

    // Two cells hold a shift in this month, and only a cell that holds one is a
    // drop target: an empty cell has nothing to exchange, so it is not wired at
    // all rather than wired to do nothing.
    expect(find.byType(DragTarget<String>), findsNWidgets(2),
        reason: 'the two cells of day one, and no empty cell among them');
  });

  testWidgets('a table that only reads the month accepts no drag',
      (tester) async {
    final store = await _store();
    await tester.pumpWidget(_host(store, _month()));
    await tester.pump();

    expect(find.byType(DragTarget<String>), findsNothing,
        reason: 'no onSwapCells, so no cell is a drop target');
    // And the gesture that moves a shift elsewhere does nothing here: it does
    // not throw, and it opens nothing.
    await _dragOnto(tester, find.text('B'), find.text('C'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('an approved month marks the cell a hand edit landed on',
      (tester) async {
    final handle = tester.ensureSemantics();
    final store = await _store();
    final month = _month(state: MonthState.approved, audit: const [
      AuditEntry(
        at: '2026-12-29T12:00:00',
        by: 'Dr Head',
        date: '2026-12-01',
        code: 'B',
        fromCode: 'A',
        fromDoctorId: 'doc-one',
        toDoctorId: 'doc-one',
      ),
    ]);
    await tester.pumpWidget(_host(store, month));
    await tester.pump();

    expect(find.bySemanticsLabel('B, edited'), findsOneWidget,
        reason: 'the cell says it was edited, and says which shift it holds');
    handle.dispose();
  });

  testWidgets('a draft month carries no mark, even with the same trail',
      (tester) async {
    final handle = tester.ensureSemantics();
    final store = await _store();
    final month = _month(audit: const [
      AuditEntry(
        at: '2026-12-29T12:00:00',
        by: 'Dr Head',
        date: '2026-12-01',
        code: 'B',
        fromCode: 'A',
        fromDoctorId: 'doc-one',
        toDoctorId: 'doc-one',
      ),
    ]);
    await tester.pumpWidget(_host(store, month));
    await tester.pump();

    expect(find.bySemanticsLabel('B, edited'), findsNothing,
        reason: 'the mark is rule 4 of the approved month, not of the draft');
    handle.dispose();
  });

  testWidgets('the mark is still there after the app is reloaded',
      (tester) async {
    final handle = tester.ensureSemantics();
    final store = await _store();
    await store.saveMonth('dept-drag', _month());
    // A real edit through the store's own path, so the trail is the one the app
    // writes and not one a test typed.
    final breaches = await store.editSlot(
      schedule: store.monthFor(2026, 12)!,
      date: '2026-12-01',
      slotIndex: 0,
      newDoctorId: 'doc-one',
      newCode: 'C',
      by: 'Dr Head',
    );
    expect(breaches.where((b) => b.rule <= 0), isEmpty,
        reason: 'a draft month takes the edit: ${breaches.map((b) => b.detail)}');

    // A second store over the same stored bytes: what the app has after a
    // reload. The month is approved here, which is the state rule 4 marks.
    final reloaded = AppStore();
    await reloaded.load();
    final month = reloaded.monthFor(2026, 12)!.copyWith(state: MonthState.approved);
    expect(month.audit, isNotEmpty,
        reason: 'the trail was written, not only held in memory');

    await tester.pumpWidget(_host(reloaded, month));
    await tester.pump();
    expect(find.bySemanticsLabel('C, edited'), findsOneWidget,
        reason: 'the code the cell now holds, and the mark that it was changed');
    handle.dispose();
  });
}
