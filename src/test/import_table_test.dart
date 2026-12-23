import 'package:flutter_test/flutter_test.dart';
import 'package:resus_rota/src/import/code_mapper.dart';
import 'package:resus_rota/src/import/grid_finder.dart';
import 'package:resus_rota/src/import/roster_import.dart';
import 'package:resus_rota/src/import/sheet_grid.dart';
import 'package:resus_rota/src/model/model.dart';

/// Package 4: reading an old roster out of a sheet.
///
/// The sheets here are built the way a department builds one: a title block
/// above the grid, weekday letters over day numbers, a total column at the end,
/// a legend below the table, and codes the app has never seen. No name is real:
/// the doctors are Alpha to Lambda and the hospital is a direction.
const _hospital = 'Example Hospital';
const _year = 2027;
const _month = 1; // January 2027: 31 days, starts on a Friday.

const _names = [
  'Alpha', 'Beta', 'Gamma', 'Delta', 'Epsilon', 'Zeta',
  'Eta', 'Theta', 'Iota', 'Kappa', 'Lambda',
];

DepartmentConfig _department({Map<int, List<String>>? coverage}) =>
    DepartmentConfig(
      id: 'dept-ed',
      name: 'ED',
      hospital: _hospital,
      headName: 'Dr Head',
      headTitle: 'Consultant',
      weekendDays: const [6, 7],
      coverage: coverage ??
          {
            1: ['D', 'N'],
            2: ['D', 'N'],
            3: ['D', 'N'],
            4: ['D', 'N'],
            5: ['D', 'N'],
            6: ['D', 'N'],
            7: ['D', 'N'],
          },
      shiftCodes: const [
        ShiftCode(code: 'D', startMin: 7 * 60, endMin: 19 * 60),
        ShiftCode(code: 'N', startMin: 19 * 60, endMin: 7 * 60, night: true),
      ],
      rules: const DeptRules(),
      doctors: [
        for (var i = 0; i < 11; i++)
          Doctor(id: 'd$i', name: 'Dr. ${_names[i]}', targetShifts: 14),
      ],
    );

/// A sheet as rows of text. A null or empty cell is a blank.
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

String _weekdayLetters(int day) {
  const letters = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return letters[DateTime(_year, _month, day).weekday - 1];
}

List<String?> _headerRow() => [
      'Doctor',
      for (var d = 1; d <= 31; d++) _weekdayLetters(d),
      'Total',
    ];

List<String?> _numberRow() => [
      null,
      for (var d = 1; d <= 31; d++) '$d',
      null,
    ];

List<String?> _doctorRow(String name, Map<int, String> cells, {int? total}) => [
      name,
      for (var d = 1; d <= 31; d++) cells[d],
      '${total ?? cells.length}',
    ];

SheetGrid _sheet({
  required List<List<String?>> rows,
  List<List<String?>>? legend,
  String hospital = '$_hospital Hospital',
}) =>
    _grid([
      ['Resus-Rota department roster'],
      [hospital, 'Department: ED'],
      [null],
      _headerRow(),
      _numberRow(),
      ...rows,
      [null],
      ...?legend,
    ]);

void main() {
  group('finding the table', () {
    test('the table is found under its title block, with its day columns', () {
      final grid = _sheet(rows: [
        _doctorRow('Dr. Alpha', {1: 'D', 2: 'N'}),
        _doctorRow('Dr. Beta', {3: 'D'}),
      ]);
      final table = GridFinder.find(grid);
      expect(table.found, isTrue, reason: table.problem ?? '');
      expect(table.nameCol, 0);
      expect(table.firstDoctorRow, 5);
      expect(table.endDoctorRow, 7);
      expect(table.dayCols.length, 31);
      expect(table.dayNumberRow, 4);
      expect(table.weekdayRow, 3);
      expect(table.totalCol, 32);
      expect(table.doctorRows, 2);
      expect(table.headerLines.join(' | '), contains('Example Hospital'));
    });

    test('a sheet with no row of day headers is refused, not guessed at', () {
      final grid = _grid([
        ['Resus-Rota'],
        ['Dr. Alpha', 'D', 'N'],
        ['Dr. Beta', 'N'],
      ]);
      final table = GridFinder.find(grid);
      expect(table.found, isFalse);
      expect(table.problem, contains('no row of day headers'));
    });

    test('the day numbers are read from the row under the weekday letters', () {
      final grid = _sheet(rows: [_doctorRow('Dr. Alpha', {1: 'D'})]);
      final table = GridFinder.find(grid);
      final numbers = [
        for (final col in table.dayCols)
          int.parse(grid.textAt(table.dayNumberRow!, col)),
      ];
      expect(numbers.first, 1);
      expect(numbers.last, 31);
    });
  });

  group('deciding the codes', () {
    test('a code the sheet does not define is refused, with its count', () {
      final cells = <int, String>{for (var d = 1; d <= 17; d++) d: 'S'};
      final grid = _sheet(rows: [
        _doctorRow('Dr. Alpha', cells),
        _doctorRow('Dr. Beta', {18: 'D'}),
      ]);
      final table = GridFinder.find(grid);
      final map =
          CodeMapper.propose(grid: grid, table: table, config: _department());
      final s = map.decisionFor('S')!;
      expect(s.decided, isFalse);
      expect(s.reasonKey, 'codeUnknown');
      expect(s.cells, 17);
      expect(map.complete, isFalse);
      expect(map.pendingTexts, ['S']);
    });

    test("the department's own code is decided, without a guess", () {
      final grid = _sheet(rows: [
        _doctorRow('Dr. Alpha', {1: 'D', 2: 'N'}),
      ]);
      final table = GridFinder.find(grid);
      final map =
          CodeMapper.propose(grid: grid, table: table, config: _department());
      expect(map.complete, isTrue);
      expect(map.kindOf('D'), CodeKind.shift);
      expect(map.codeOf('N'), 'N');
    });

    test('a legend defines a code, and the person still confirms it', () {
      final grid = _sheet(
        rows: [
          _doctorRow('Dr. Alpha', {1: 'S', 2: 'D'}),
        ],
        legend: [
          ['N = Night', 'S = Sick leave'],
        ],
      );
      final table = GridFinder.find(grid);
      final map =
          CodeMapper.propose(grid: grid, table: table, config: _department());
      final s = map.decisionFor('S')!;
      expect(s.definition, 'Sick leave');
      expect(s.suggested, CodeKind.leave);
      expect(s.decided, isFalse);
      map.decide('S', CodeKind.leave);
      expect(map.complete, isTrue);
      expect(map.kindOf('S'), CodeKind.leave);
    });

    test('a legend written as two cells is read as a definition', () {
      final grid = _sheet(
        rows: [
          _doctorRow('Dr. Alpha', {1: 'S'}),
        ],
        legend: [
          ['S', 'Sick leave', 'N', 'Night'],
        ],
      );
      final table = GridFinder.find(grid);
      final legend = CodeMapper.legendOf(grid, table);
      expect(legend['s'], 'Sick leave');
      expect(legend['n'], 'Night');
    });
  });

  group('reading the roster', () {
    SheetGrid eighteenNames() {
      // Eleven doctors under eighteen spellings: the importer must ask.
      const spellings = <String>[
        'Dr. Alpha', 'Dr Alpha', 'DR. ALPHA', 'Dr.Alpha', 'Dr.  Alpha',
        'Dr. Beta', 'Dr Beta', 'Dr. Gamma', 'Dr. Delta', 'Dr. Epsilon',
        'Dr. Zeta', 'Dr. Eta', 'Dr. Theta', 'Dr. Iota', 'Dr. Kappa',
        'Dr. Lambda', 'Dr. Lamda', 'Dr. Lambada',
      ];
      return _sheet(rows: [
        for (var i = 0; i < spellings.length; i++)
          _doctorRow(spellings[i], {1 + i: 'D', 2 + i: 'N'}),
      ]);
    }

    test('eighteen names for eleven doctors: every row is a question', () {
      final read = RosterReader.read(
          grid: eighteenNames(),
          config: _department(),
          year: _year,
          month: _month);
      expect(read.rows.length, 18);
      expect(read.unowned.length, 18);
      expect(read.ready, isFalse);
      // Only the exact spelling is suggested, and a suggestion is not an owner.
      expect(read.rows.first.suggestedDoctorId, 'd0');
      expect(read.rows[1].suggestedDoctorId, isNull);
      expect(read.rows.first.doctorId, isNull);
    });

    test('a row nobody owns is a row the import does not place', () {
      final read = RosterReader.read(
          grid: eighteenNames(),
          config: _department(),
          year: _year,
          month: _month);
      final schedule = read.toSchedule();
      final placed = schedule.days.values
          .expand((slots) => slots)
          .where((s) => s.filled)
          .length;
      expect(placed, 0);
    });

    test('a leave day is leave, and is never counted as worked', () {
      final grid = _sheet(rows: [
        _doctorRow('Dr. Alpha', {1: 'S', 2: 'S', 3: 'D'}),
      ]);
      final table = GridFinder.find(grid);
      final map =
          CodeMapper.propose(grid: grid, table: table, config: _department());
      map.decide('S', CodeKind.leave);
      final read = RosterReader.read(
          grid: grid,
          config: _department(),
          year: _year,
          month: _month,
          codes: map);
      final row = read.rows.first;
      expect(row.countedShifts, 1, reason: 'only the D is a worked day');
      expect(row.leaveByDay.keys.toList(), [1, 2]);
      final owned = read.rows.first.withDoctor('d0');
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
      expect(ranges.first.from, '2027-01-01');
      expect(ranges.first.to, '2027-01-02');
    });

    test('the sheet number is a suggestion beside the counted shifts', () {
      final grid = _sheet(rows: [
        _doctorRow('Dr. Alpha', {1: 'D', 2: 'N', 3: 'D'}, total: 21),
      ]);
      final read = RosterReader.read(
          grid: grid, config: _department(), year: _year, month: _month);
      final row = read.rows.first;
      expect(row.sheetNumber, 21);
      expect(row.countedShifts, 3);
      expect(read.suggestedNumbers, isEmpty);
      final owned = read.rows.first.withDoctor('d0', target: 14);
      expect(owned.shortfall, 11);
    });

    test('the cover the sheet has is compared with the rule, per weekday', () {
      final read = RosterReader.read(
          grid: _sheet(rows: [
            _doctorRow('Dr. Alpha', {1: 'D', 2: 'N'}),
          ]),
          config: _department(),
          year: _year,
          month: _month);
      expect(read.requirement, 62);
      expect(read.placed, 2);
      expect(read.coverDiffs, isNotEmpty);
      expect(read.coverDiffs.every((d) => d.difference != 0), isTrue);
    });

    test('a header naming another hospital is flagged, not trusted', () {
      final read = RosterReader.read(
          grid: _sheet(
            hospital: 'Some Other Hospital',
            rows: [_doctorRow('Dr. Alpha', {1: 'D'})],
          ),
          config: _department(),
          year: _year,
          month: _month);
      expect(read.hospitalLine, isNull);
      expect(read.warnings.map((w) => w.key), contains('headerHospital'));
    });

    test('a header naming another year is flagged', () {
      final read = RosterReader.read(
          grid: _sheet(
            hospital: '$_hospital Hospital - roster for 2026',
            rows: [_doctorRow('Dr. Alpha', {1: 'D'})],
          ),
          config: _department(),
          year: _year,
          month: _month);
      expect(read.warnings.map((w) => w.key), contains('headerYear'));
    });

    test('an empty sheet cannot become a blank month', () {
      final read = RosterReader.read(
          grid: _grid([
            ['Resus-Rota'],
            [null],
          ]),
          config: _department(),
          year: _year,
          month: _month);
      expect(read.ready, isFalse);
      expect(read.problems.map((p) => p.key), contains('noTable'));
      expect(read.rows, isEmpty);
    });
  });

  group('opening the imported month', () {
    RosterImport ready() {
      final grid = _sheet(rows: [
        _doctorRow('Dr. Alpha', {1: 'D', 2: 'N', 3: 'D'}, total: 3),
        _doctorRow('Dr. Beta', {1: 'N', 4: 'D'}, total: 2),
        _doctorRow('Dr. Gamma', {1: 'N'}, total: 1),
      ]);
      final read = RosterReader.read(
          grid: grid, config: _department(), year: _year, month: _month);
      return RosterImport(
        config: read.config,
        year: read.year,
        month: read.month,
        daysInMonth: read.daysInMonth,
        dayColumns: read.dayColumns,
        rows: [
          read.rows[0].withDoctor('d0', target: 14),
          read.rows[1].withDoctor('d1', target: 14),
          read.rows[2].withDoctor('d2', target: 14),
        ],
        coverDiffs: read.coverDiffs,
        headerLines: read.headerLines,
        legend: read.legend,
        codes: read.codes,
        hospitalLine: read.hospitalLine,
        problems: read.problems,
        warnings: read.warnings,
      );
    }

    test('the month opens as a draft that names the sheet it came from', () {
      final import = ready();
      expect(import.ready, isTrue);
      final month = import.toSchedule();
      expect(month.state, MonthState.draft);
      expect(month.solverVersion, 'imported-sheet-1');
      expect(month.provisional, isFalse);
      expect(month.days.length, 31);
      expect(month.report.filled, 6);
      expect(month.report.perDoctor['d0'], 3);
      expect(month.report.perDoctor['d1'], 2);
      expect(month.report.baseRequirement, 62);
      // The roster holds the rule's 62 posts and the sheet's extra one.
      expect(month.report.required, 63);
      expect(month.report.surplusPlaced, 1);
      expect(
          month.days['2027-01-01']!.firstWhere((s) => s.code == 'D').doctorId,
          'd0');
    });

    test('the imported month is what the next month learns from', () {
      final import = ready();
      final ledger = import.ledger();
      expect(ledger.year, _year);
      expect(ledger.of('d0').total, 3);
      expect(ledger.of('d1').total, 2);
      expect(ledger.of('d0').nights, 1);
    });

    test('a sheet post the rule does not ask for is kept and counted', () {
      final month = ready().toSchedule();
      final day1 = month.days['2027-01-01']!;
      expect(day1.where((s) => s.code == 'N').length, 2);
      expect(day1.where((s) => s.filled).length, 3);
      expect(month.report.surplusPlaced, 1);
    });
  });
}
