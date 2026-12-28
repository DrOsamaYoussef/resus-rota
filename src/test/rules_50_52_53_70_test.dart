// Rules 50, 52, 53 and 70.
//
// 50: the approved month exports to a workbook of one sheet named for its
// month, carrying the department's own grid. (The year-in-one-file and the
// assumptions list are not built - see the coverage map.)
//
// 52: a month that arrives as a workbook is read as a month, and nothing is
// written until it is decided; the department's import mapping travels with it.
//
// 53: the imported month opens as the month being built and is edited like any
// other, and opening it changes no other month.
//
// 70: the reader is not tuned to one shape - the table may start anywhere, days
// may be weekday names, the codes need not be A, B, C, and a cell may hold a
// leave word.

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:resus_rota/src/export/xlsx_writer.dart';
import 'package:resus_rota/src/import/roster_import.dart';
import 'package:resus_rota/src/import/sheet_grid.dart';
import 'package:resus_rota/src/import/workbook_import.dart';
import 'package:resus_rota/src/import/xlsx_archive.dart';
import 'package:resus_rota/src/model/model.dart';
import 'package:resus_rota/src/store/store.dart';

const _a = ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60);
const _b = ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, night: true);

DepartmentConfig _department({
  List<ShiftCode>? codes,
  Map<int, List<String>>? coverage,
}) =>
    DepartmentConfig(
      id: 'dept-ed',
      name: 'ED',
      hospital: 'Example Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
      weekendDays: const [5, 6],
      coverage: coverage ?? {for (var w = 1; w <= 7; w++) w: const ['A', 'B*']},
      shiftCodes: codes ?? const [_a, _b],
      doctors: const [
        Doctor(id: 'doc-a', name: 'Dr Alpha', targetShifts: 6),
        Doctor(id: 'doc-b', name: 'Dr Beta', targetShifts: 6),
      ],
    );

MonthSchedule _month(DepartmentConfig config, int year, int month) {
  final days = <String, List<Slot>>{};
  final last = DateTime(year, month + 1, 0).day;
  for (var d = 1; d <= last; d++) {
    final even = d.isEven;
    days[dateKey(DateTime(year, month, d))] = [
      Slot(code: 'A', doctorId: even ? 'doc-a' : 'doc-b'),
      Slot(code: 'B*', doctorId: even ? 'doc-b' : 'doc-a'),
    ];
  }
  return MonthSchedule(
    year: year,
    month: month,
    days: days,
    report: GenerationReport(
      required: days.length * 2,
      filled: days.length * 2,
      targets: {for (final doc in config.doctors) doc.id: doc.targetShifts},
      capacity: config.doctors.fold(0, (a, d) => a + d.targetShifts),
      baseRequirement: days.length * 2,
      requirement: days.length * 2,
    ),
    seed: year * 100 + month,
    solverVersion: 'test',
  );
}

/// A sheet that is not the app's own shape: the table starts at row 4, the days
/// are weekday names, and the codes are X and Y rather than A and B.
SheetGrid _foreignSheet() {
  const weekdays = ['Fri', 'Sat', 'Sun', 'Mon', 'Tue', 'Wed', 'Thu'];
  final cells = <GridCell>[
    const GridCell(row: 0, col: 0, text: 'Example Hospital - Emergency'),
    const GridCell(row: 1, col: 0, text: 'January 2027'),
    const GridCell(row: 3, col: 0, text: 'Name'),
    for (var d = 1; d <= 31; d++)
      GridCell(row: 3, col: d, text: weekdays[(d - 1) % 7]),
    const GridCell(row: 4, col: 0, text: 'Dr Alpha'),
    const GridCell(row: 5, col: 0, text: 'Dr Beta'),
  ];
  for (var d = 1; d <= 31; d++) {
    cells.add(GridCell(row: 4, col: d, text: d % 7 == 0 ? 'OFF' : 'X'));
    cells.add(GridCell(row: 5, col: d, text: d % 2 == 0 ? 'Y' : 'X'));
  }
  return SheetGrid.fromCells(cells);
}

/// The breaches as the one line the sheet shows, so a test can assert on the
/// sentence without caring how many rules the tap stepped over.
String? breachesText(List<SlotEditBreach> breaches) => breaches.isEmpty
    ? null
    : breaches.map((b) => 'rule ${b.rule}: ${b.detail}').join('; ');

void main() {
  test('rule 50 - the approved month exports to a workbook named for it', () {
    // The change that makes this fail: a workbook whose sheet is not named for
    // the month it holds, or one that leaves the department's own grid out.
    final config = _department();
    final january = XlsxWriter.month(config, _month(config, 2027, 1));
    final february = XlsxWriter.month(config, _month(config, 2027, 2));

    final januaryBook = XlsxArchive.open(january);
    expect(januaryBook.sheets, hasLength(1),
        reason: 'one month, one sheet');
    expect(januaryBook.sheets.single.name, 'JANUARY 2027');

    final februaryBook = XlsxArchive.open(february);
    expect(februaryBook.sheets.single.name, 'FEBRUARY 2027',
        reason: 'the sheet is named for its own month');

    final text = januaryBook.parts.values.join('\n');
    expect(text, contains('Dr Alpha'),
        reason: 'the workbook carries the department\'s own grid');
    expect(text, contains('Dr Beta'));
  });

  test('rule 52 - a workbook is read as a month, and nothing is written first',
      () async {
    // The change that makes this fail: reading a sheet straight into the store,
    // so a month would exist before anyone decided it.
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = AppStore();
    final config = _department();
    await store.saveDepartment(config);

    final read = RosterReader.read(
      grid: _foreignSheet(),
      config: config,
      year: 2027,
      month: 1,
    );
    expect(read.problems, isEmpty, reason: 'the sheet reads: ${read.problems}');
    expect(store.months, isEmpty,
        reason: 'reading a sheet writes nothing until it is decided');

    final draft = read.toSchedule();
    await store.saveMonth(config.id, draft);
    expect(store.monthForDepartment(config.id, 2027, 1), isNotNull);
  });

  test('rule 53 - the imported month opens as the month being built', () async {
    // The change that makes this fail: an imported month that cannot be edited,
    // or an edit that reaches into another month.
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = AppStore();
    final config = _department();
    await store.saveDepartment(config);
    final other = _month(config, 2027, 2);
    await store.saveMonth(config.id, other);

    final read = RosterReader.read(
      grid: _foreignSheet(),
      config: config,
      year: 2027,
      month: 1,
    );
    await store.saveMonth(config.id, read.toSchedule());
    final imported = store.monthForDepartment(config.id, 2027, 1)!;
    final date = imported.orderedDates.first;
    final line = breachesText(await store.editSlot(
      schedule: imported,
      date: date,
      slotIndex: 0,
      newDoctorId: 'doc-b',
      by: 'Dr Head',
    ));
    expect(store.monthForDepartment(config.id, 2027, 1)!.audit, hasLength(1),
        reason: 'the imported month is edited like any other: $line');
    expect(store.monthForDepartment(config.id, 2027, 2)!.audit, isEmpty,
        reason: 'editing it changes no other month');
  });

  test('rule 70 - the reader is not tuned to one shape', () {
    // The change that makes this fail: a reader that only finds a table at the
    // top of the sheet, only reads numbered days, or only knows A and B.
    final config = _department(
      codes: const [
        ShiftCode(code: 'X', startMin: 7 * 60, endMin: 15 * 60),
        ShiftCode(code: 'Y', startMin: 19 * 60, endMin: 3 * 60, night: true),
      ],
      coverage: const {1: ['X', 'Y']},
    );
    final read = RosterReader.read(
      grid: _foreignSheet(),
      config: config,
      year: 2027,
      month: 1,
    );
    expect(read.problems, isEmpty, reason: 'the shape is read: ${read.problems}');
    final draft = read.toSchedule();
    final codes = {
      for (final slots in draft.days.values)
        for (final slot in slots) slot.code,
    };
    expect(codes, contains('X'), reason: 'the sheet\'s own codes are read');
    expect(codes, contains('Y'));
    expect(codes.contains('OFF'), isFalse,
        reason: 'a leave word is not a shift code');
    // Every name on the sheet is read and offered, exactly as the sheet spells
    // it: the reader suggests a match and applies nothing (rule 70 item 5).
    expect(read.rows.map((r) => r.rawName), contains('Dr Alpha'));
    expect(read.rows.map((r) => r.rawName), contains('Dr Beta'));
    expect(read.rows.map((r) => r.suggestedDoctorId), contains('doc-a'),
        reason: 'a name spelled exactly like a doctor is suggested for him');
  });
}
