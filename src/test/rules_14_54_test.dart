// Rules 14 and 54.
//
// 14: a generated month is on screen as a preview before it can be approved.
// Rule 13 says a generated month is a draft until it is saved or approved, so
// the save that follows generation is the draft being kept, not the month being
// committed. What the test measures is the preview: generating sets it, and at
// that moment the month is a draft that cannot export and carries no approval.
//
// 54: a month read in from a sheet is marked as imported, and the mark survives
// being written and read back - never as one closed here.

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/import/roster_import.dart';
import 'package:resus_rota/src/import/sheet_grid.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';

const _a = ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60);
const _b = ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, night: true);

DepartmentConfig _department() => DepartmentConfig(
      id: 'dept-ed',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
      weekendDays: const [5, 6],
      coverage: {for (var w = 1; w <= 7; w++) w: const ['A', 'B*']},
      shiftCodes: const [_a, _b],
      doctors: const [
        Doctor(id: 'doc-a', name: 'Dr Alpha', targetShifts: 6),
        Doctor(id: 'doc-b', name: 'Dr Beta', targetShifts: 6),
      ],
      // Rule 2: a month is not built for a department whose steps were never
      // confirmed. This fixture is a set-up department, so it says so.
      confirmedSteps: {'hospital', 'codes', 'cover', 'limits', 'doctors'},
    );

/// A plain sheet: a name column and thirty-one numbered day columns.
SheetGrid _sheet() {
  final cells = <GridCell>[
    const GridCell(row: 0, col: 0, text: 'Name'),
    for (var d = 1; d <= 31; d++)
      GridCell(row: 0, col: d, text: '$d'),
    const GridCell(row: 1, col: 0, text: 'Dr Alpha'),
    const GridCell(row: 2, col: 0, text: 'Dr Beta'),
  ];
  for (var d = 1; d <= 31; d++) {
    cells.add(GridCell(row: 1, col: d, text: d.isEven ? 'A' : 'B*'));
    cells.add(GridCell(row: 2, col: d, text: d.isEven ? 'B*' : 'A'));
  }
  return SheetGrid.fromCells(cells);
}

void main() {
  test('rule 14 - a generated month is on screen as a preview first', () async {
    // The change that makes this fail: generating without putting the month in
    // the preview, so the head would only see it after it was already saved.
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = AppStore();
    await store.saveDepartment(_department());
    expect(store.preview, isNull);

    final result = await store.generateMonth(year: 2027, month: 1);
    expect(result.schedule, isNotNull, reason: 'the month was built');
    expect(store.preview, isNotNull,
        reason: 'the month is in the preview the screen shows');
    final preview = store.preview!;
    expect(preview.year, 2027);
    expect(preview.month, 1);
    expect(preview.state, MonthState.draft,
        reason: 'a generated month is a draft until it is saved or approved');
    expect(preview.isApproved, isFalse);
    expect(preview.canExport, isFalse,
        reason: 'nothing can be exported from it before it is approved');
  });

  test('rule 54 - an imported month is marked as imported', () {
    // The change that makes this fail: reading a sheet into a month that says
    // nothing about where it came from, so it looks like one closed here.
    final config = _department();
    final read = RosterReader.read(
      grid: _sheet(),
      config: config,
      year: 2027,
      month: 1,
    );
    expect(read.problems, isEmpty, reason: 'the sheet reads cleanly');
    final draft = read.toSchedule();
    expect(draft.imported, isTrue,
        reason: 'a month that arrived as a workbook says so');
    expect(draft.state, MonthState.draft);
    expect(draft.isApproved, isFalse,
        reason: 'importing never closes a month here');

    final again = MonthSchedule.fromJson(draft.toJson());
    expect(again.imported, isTrue, reason: 'the mark survives being written');

    // A month built here is not marked.
    final built = MonthSchedule(
      year: 2027,
      month: 1,
      days: const {},
      report: const GenerationReport(required: 0, filled: 0),
    );
    expect(built.imported, isFalse);
    expect(built.toJson().containsKey('imported'), isFalse,
        reason: 'a month built here writes no such field');
  });
}
