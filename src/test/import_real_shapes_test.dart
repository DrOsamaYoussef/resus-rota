import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/import/code_mapper.dart';
import 'package:resus_rota/src/import/grid_finder.dart';
import 'package:resus_rota/src/import/roster_import.dart';
import 'package:resus_rota/src/import/sheet_grid.dart';
import 'package:resus_rota/src/model/model.dart';

/// The shapes a real department sheet has, taken from the department's own two
/// workbooks and rebuilt here with names that are not people.
///
/// Every case below is something the real files do and a clean synthetic sheet
/// would not: a serial column that is out of order, a 32nd day column with no
/// day number, a legend below the table and weekday letters above it, a code
/// with no hours, a doctor with no shifts at all, a doctor away for most of the
/// month, and sixteen leave strings spelled sixteen ways.
const _year = 2026;
const _month = 1;

const _names = ['Dr. One', 'Dr. Two', 'Dr. Three', 'Dr. Four', 'Dr. Five',
  'Dr. Six', 'Dr. Seven', 'Dr. Eight', 'Dr. Nine'];

DepartmentConfig _dept({bool withSupervision = true, bool withRule = true}) =>
    DepartmentConfig(
      id: 'ed',
      name: 'ED',
      hospital: 'A Hospital',
      headName: 'Dr Head',
      headTitle: 'Consultant',
      coverage: withRule
          ? {
              for (var w = 1; w <= 6; w++) w: ['A', 'A*', 'B*', 'C'],
              7: ['A', 'A', 'B', 'B*', 'C'],
            }
          : const {},
      shiftCodes: [
        const ShiftCode(code: 'A', startMin: 7 * 60, endMin: 15 * 60),
        const ShiftCode(code: 'A*', startMin: 11 * 60, endMin: 19 * 60),
        const ShiftCode(code: 'B', startMin: 15 * 60, endMin: 23 * 60),
        const ShiftCode(code: 'B*', startMin: 19 * 60, endMin: 3 * 60, night: true),
        const ShiftCode(code: 'C', startMin: 23 * 60, endMin: 7 * 60, night: true),
        if (withSupervision)
          const ShiftCode(
              code: 'S',
              startMin: 7 * 60,
              endMin: 15 * 60,
              noHours: true,
              kind: 'supervision'),
      ],
      rules: const DeptRules(),
      doctors: [
        for (var i = 0; i < 9; i++)
          Doctor(id: 'd$i', name: _names[i], targetShifts: 18),
      ],
    );

SheetGrid _grid(List<List<String?>> rows) {
  final cells = <GridCell>[];
  for (var r = 0; r < rows.length; r++) {
    for (var c = 0; c < rows[r].length; c++) {
      final t = rows[r][c];
      if (t == null || t.isEmpty) continue;
      cells.add(GridCell(row: r, col: c, text: t));
    }
  }
  return SheetGrid.fromCells(cells);
}

String _weekday(int day) {
  const letters = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return letters[DateTime(_year, _month, day).weekday - 1];
}

/// The real layout: title block, "No." over "Days", weekday letters, "Date"
/// over the day numbers, nine doctor rows, then the legend below them.
SheetGrid _sheet({
  required List<List<String?>> rows,
  List<List<String?>> legend = const [
    ['LEGEND:'],
    ['A:07:00H-15:00H', 'A*:11:00H-19:00H', 'B:15:00H-23:00H'],
    ['B*:19:00H-03:00H', 'C:23:00H-07:00H', 'S: SUPERVISION'],
  ],
  int extraDayColumns = 0,
  List<String?> serials = const ['1', '2', '3', '4', '6', '5', '6', '7', '8'],
}) {
  final days = 31;
  final cols = days + extraDayColumns;
  return _grid([
    ['A HOSPITAL'],
    ['DEPARTMENT OF ACCIDENT AND EMERGENCY'],
    ['DUTY ROTA FOR JANUARY 2026'],
    [null],
    ['No.', 'Days', for (var d = 1; d <= days; d++) _weekday(d),
      for (var x = 0; x < extraDayColumns; x++) 'Sun'],
    [null, 'Date', for (var d = 1; d <= days; d++) '$d',
      for (var x = 0; x < extraDayColumns; x++) null],
    for (var i = 0; i < rows.length; i++) [serials[i], ...rows[i]],
    [null],
    ...legend,
  ]);
}

List<String?> _doctorRow(String name, Map<int, String> cells, {int serial = 1}) {
  final row = <String?>[name];
  for (var d = 1; d <= 31; d++) {
    row.add(cells[d]);
  }
  return row;
}

void main() {
  group('the shapes the real workbooks have', () {
    test('the serial column is not the name column and is never a number', () {
      final grid = _sheet(rows: [
        _doctorRow('Dr. One', {1: 'A', 2: 'A'}),
        _doctorRow('Dr. Two', {1: 'B*'}),
      ]);
      final table = GridFinder.find(grid);
      expect(table.nameCol, 1);
      final read = RosterReader.read(
          grid: grid, config: _dept(), year: _year, month: _month);
      // The count comes off the grid; the serial beside the name is ignored.
      expect(read.rows.first.rawName, 'Dr. One');
      expect(read.rows.first.countedShifts, 2);
      expect(read.rows.first.sheetNumber, isNull);
    });

    test('a 32nd day column with no day number is not a day', () {
      final grid = _sheet(
        rows: [
          _doctorRow('Dr. One', {1: 'A'}),
        ],
        extraDayColumns: 1,
      );
      final read = RosterReader.read(
          grid: grid, config: _dept(), year: _year, month: _month);
      expect(read.dayColumns.length, 31);
      expect(read.problems, isEmpty);
    });

    test('the legend is read below the table, and the day headers are not', () {
      final grid = _sheet(rows: [
        _doctorRow('Dr. One', {1: 'A'}),
      ]);
      final table = GridFinder.find(grid);
      final legend = CodeMapper.legendOf(grid, table);
      expect(legend['a'], '07:00H-15:00H');
      expect(legend['s'], 'SUPERVISION');
      // The weekday letters above the grid are not definitions.
      expect(legend.containsKey('fri'), isFalse);
      expect(legend.containsKey('days'), isFalse);
      expect(legend.containsKey('no.'), isFalse);
    });

    test('S is a code with no hours, and places without inventing a time', () {
      final grid = _sheet(rows: [
        _doctorRow('Dr. One', {1: 'S', 2: 'A'}),
      ]);
      final read = RosterReader.read(
          grid: grid, config: _dept(), year: _year, month: _month);
      expect(read.codes.kindOf('S'), CodeKind.shift);
      expect(read.codes.codeOf('S'), 'S');
      expect(read.rows.first.countedShifts, 2);
      final month = read.toSchedule();
      final day1 = month.days['2026-01-01']!;
      expect(day1.any((s) => s.code == 'S'), isFalse,
          reason: 'the rule asks for A, A*, B* and C on that day');
    });

    test('without the code in the department, S is refused with its count', () {
      // Seventeen cells across the year, and a legend that does not define it.
      final cells = <int, String>{};
      for (var d = 1; d <= 17; d++) {
        cells[d] = 'S';
      }
      final grid = _sheet(
        rows: [_doctorRow('Dr. One', cells)],
        legend: const [
          ['LEGEND:'],
          ['A:07:00H-15:00H', 'B*:19:00H-03:00H', 'C:23:00H-07:00H'],
        ],
      );
      final read = RosterReader.read(
          grid: grid,
          config: _dept(withSupervision: false),
          year: _year,
          month: _month);
      final s = read.codes.decisionFor('S')!;
      expect(s.decided, isFalse);
      expect(s.reasonKey, 'codeUnknown');
      expect(s.cells, 17);
      expect(read.ready, isFalse);
      expect(read.rows.first.countedShifts, 0);
    });

    test('the sixteen leave strings the department writes are all refused', () {
      const written = [
        'LEAVE', 'B.LEAVE', 'B. LEAVE', 'B. Leave', 'ANNUAL LEAVE',
        'ANNUAL leave', 'Eme. Leave', 'HAJJ LEAVE', 'MISSION',
        'ADMINISTRATION', 'Administration', 'PART- TIME', 'B.Leave',
        'ANNUAL  LEAVE', 'Leave', 'part-time',
      ];
      final cells = <int, String>{
        for (var i = 0; i < written.length; i++) i + 1: written[i],
      };
      final grid = _sheet(rows: [_doctorRow('Dr. One', cells)]);
      final read = RosterReader.read(
          grid: grid, config: _dept(), year: _year, month: _month);
      final refused = [
        for (final d in read.codes.decisions)
          if (!d.decided) d.text
      ];
      // Every one of them waits for a person, and none is guessed from another.
      for (final text in written) {
        expect(refused, contains(text), reason: '"$text" was not refused');
        expect(read.codes.decisionFor(text)!.cells, 1);
      }
      expect(read.ready, isFalse);
      expect(read.rows.first.countedShifts, 0);
    });

    test('a legend-defined leave string is a suggestion, confirmed by a person',
        () {
      final grid = _sheet(
        rows: [
          _doctorRow('Dr. One', {1: 'ANNUAL LEAVE', 2: 'A'}),
        ],
        legend: const [
          ['LEGEND:'],
          ['ANNUAL LEAVE: annual leave', 'A:07:00H-15:00H'],
        ],
      );
      final table = GridFinder.find(grid);
      final map =
          CodeMapper.propose(grid: grid, table: table, config: _dept());
      final d = map.decisionFor('ANNUAL LEAVE')!;
      expect(d.decided, isFalse);
      expect(d.suggested, CodeKind.leave);
      map.decide('ANNUAL LEAVE', CodeKind.leave);
      final read = RosterReader.read(
          grid: grid,
          config: _dept(),
          year: _year,
          month: _month,
          codes: map);
      final row = read.rows.first;
      expect(row.leaveByDay.keys.toList(), [1]);
      expect(row.countedShifts, 1, reason: 'a leave day is never worked');
    });

    test('a doctor with no shifts reads as zero and does not stop the month',
        () {
      final grid = _sheet(rows: [
        _doctorRow('Dr. One', {1: 'A'}),
        _doctorRow('Dr. Two', const {}),
      ]);
      final read = RosterReader.read(
          grid: grid, config: _dept(), year: _year, month: _month);
      expect(read.rows.length, 2);
      expect(read.rows[1].countedShifts, 0);
      expect(read.ready, isFalse, reason: 'nobody owns a row yet');
      final month = RosterImport(
        config: read.config,
        year: read.year,
        month: read.month,
        daysInMonth: read.daysInMonth,
        dayColumns: read.dayColumns,
        rows: [
          read.rows[0].withDoctor('d0', target: 18),
          read.rows[1].withDoctor('d1', target: 18),
        ],
        coverDiffs: read.coverDiffs,
        headerLines: read.headerLines,
        legend: read.legend,
        codes: read.codes,
      ).toSchedule();
      expect(month.report.perDoctor['d0'], 1);
      expect(month.report.perDoctor['d1'], 0);
    });

    test('a doctor away for most of the month keeps his leave and his shifts',
        () {
      // Away 1 to 24, six shifts after it: the shape the real January has.
      final cells = <int, String>{
        for (var d = 1; d <= 24; d++) d: 'ANNUAL LEAVE',
        for (var d = 25; d <= 30; d++) d: 'C',
      };
      final grid = _sheet(
        rows: [_doctorRow('Dr. One', cells)],
        legend: const [
          ['LEGEND:'],
          ['ANNUAL LEAVE: annual leave', 'C:23:00H-07:00H'],
        ],
      );
      final table = GridFinder.find(grid);
      final map =
          CodeMapper.propose(grid: grid, table: table, config: _dept());
      map.decide('ANNUAL LEAVE', CodeKind.leave);
      final read = RosterReader.read(
          grid: grid,
          config: _dept(),
          year: _year,
          month: _month,
          codes: map);
      final row = read.rows.first;
      expect(row.countedShifts, 6);
      final owned = read.rows.first.withDoctor('d0', target: 18);
      final alone = RosterImport(
        config: read.config,
        year: read.year,
        month: read.month,
        daysInMonth: read.daysInMonth,
        dayColumns: read.dayColumns,
        rows: [owned],
        coverDiffs: read.coverDiffs,
        headerLines: read.headerLines,
        legend: read.legend,
        codes: read.codes,
      );
      final ranges = alone.leaveByDoctor()['d0']!;
      expect(ranges.length, 1);
      expect(ranges.first.from, '2026-01-01');
      expect(ranges.first.to, '2026-01-24');
      expect(owned.shortfall, 12);
    });
  });
}
