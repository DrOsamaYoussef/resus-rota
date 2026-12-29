/// Reading an old roster out of a sheet and into a month.
///
/// The sheet supplies what it can prove: who worked which day, which code they
/// worked, how many shifts each doctor carries, the days a doctor was away, and
/// the cover each weekday actually got. It never supplies a doctor's identity -
/// a name on a sheet is a string, and eleven doctors can appear under eighteen
/// spellings - so every name is a question, and a row nobody owns is a row the
/// import does not place.
///
/// The numbers the sheet suggests are suggestions: the column is read and shown
/// beside the doctor's number, never trusted as the number.
library;

import 'dart:convert';

import '../engine/ledger.dart';
import '../model/model.dart';
import 'code_mapper.dart';
import 'grid_finder.dart';
import 'sheet_grid.dart';

/// One doctor's row as the sheet wrote it.
class ImportRow {
  /// The row in the sheet, so the screen can point at it.
  final int row;

  /// The name exactly as the sheet spells it.
  final String rawName;

  /// Who the person said this is. Null until they say.
  final String? doctorId;

  /// Who the name most resembles, when it is spelled exactly like a doctor in
  /// the department. A suggestion for the picker only: never applied.
  final String? suggestedDoctorId;

  /// Day of month -> the department code, for the days this doctor worked.
  final Map<int, String> shiftsByDay;

  /// Day of month -> the leave text the sheet used, for days away.
  final Map<int, String> leaveByDay;

  /// Days the sheet marks as a day off rather than leave or work.
  final List<int> offDays;

  /// Days this row leaves empty. A blank cell inside a doctor's row is not
  /// "nothing happened": it is a day the sheet does not describe, and a merged
  /// cell shows up exactly this way - one code on the first day and blanks
  /// after it. Skipping it silently made the month look short for days nobody
  /// had spoken about, so the row keeps them and the import stops on them.
  final List<int> blankDays;

  /// The number the sheet's own total column holds for this row, as written.
  final int? sheetNumber;

  /// The doctor's number as the department set it for this month, when the row
  /// has an owner.
  final int? target;

  /// Shifts counted off the grid for this row. Counted, not read from the sheet.
  int get countedShifts => shiftsByDay.length;

  const ImportRow({
    required this.row,
    required this.rawName,
    this.doctorId,
    this.suggestedDoctorId,
    this.shiftsByDay = const {},
    this.leaveByDay = const {},
    this.offDays = const [],
    this.blankDays = const [],
    this.sheetNumber,
    this.target,
  });

  ImportRow withDoctor(String? id, {int? target}) => ImportRow(
        row: row,
        rawName: rawName,
        doctorId: id,
        suggestedDoctorId: suggestedDoctorId,
        shiftsByDay: shiftsByDay,
        leaveByDay: leaveByDay,
        offDays: offDays,
        blankDays: blankDays,
        sheetNumber: sheetNumber,
        target: target ?? this.target,
      );

  /// Counted minus the number, when both are known. The sheet's own column is
  /// not used here: it is a suggestion, and the count is what the grid says.
  int? get shortfall => target == null ? null : target! - countedShifts;
}

/// How the sheet's cover compares with the department's rule, for one weekday
/// and one code.
class CoverDiff {
  final int weekday;
  final String code;

  /// What the rule asks for on that weekday.
  final int rule;

  /// What the sheet actually has on that weekday, counted over the month.
  final int sheet;

  const CoverDiff(
      {required this.weekday,
      required this.code,
      required this.rule,
      required this.sheet});

  int get difference => sheet - rule;
}

/// Everything one sheet says about one month, before anything is written.
class RosterImport {
  final DepartmentConfig config;
  final int year;
  final int month;
  final int daysInMonth;

  /// The day of the month each day column carries, in sheet order, as pairs of
  /// (column, day).
  final List<MapEntry<int, int>> dayColumns;

  final List<ImportRow> rows;

  /// The cover the sheet has per weekday per code, against the department's rule.
  final List<CoverDiff> coverDiffs;

  /// The text above the table: hospital, department, month, as the sheet wrote
  /// it. Shown to the person, never parsed into a month of its own.
  final List<String> headerLines;

  /// The sheet's own legend, token -> meaning.
  final Map<String, String> legend;

  /// The header line that names the department's hospital, when one does.
  final String? hospitalLine;

  /// The codes found in the sheet, with their decisions.
  final CodeMap codes;

  /// Why this sheet cannot be opened as a month. Empty when it can.
  final List<ImportProblem> problems;

  /// Things the person should look at that do not stop the import.
  final List<ImportProblem> warnings;

  const RosterImport({
    required this.config,
    required this.year,
    required this.month,
    required this.daysInMonth,
    required this.dayColumns,
    required this.rows,
    required this.coverDiffs,
    required this.headerLines,
    required this.legend,
    required this.codes,
    this.hospitalLine,
    this.problems = const [],
    this.warnings = const [],
  });

  /// True only when nothing is waiting: every code decided, every row owned, and
  /// no problem that stops it.
  bool get ready {
    if (problems.isNotEmpty) return false;
    if (!codes.complete) return false;
    for (final r in rows) {
      if (r.doctorId == null) return false;
      // A row with a day the sheet never describes is a question, not a month.
      if (r.blankDays.isNotEmpty) return false;
    }
    return true;
  }

  /// The rows that leave a day undescribed, in sheet order.
  List<ImportRow> get withBlanks => [
        for (final r in rows)
          if (r.blankDays.isNotEmpty) r
      ];

  /// The names still waiting for a person, in sheet order.
  List<ImportRow> get unowned => [
        for (final r in rows)
          if (r.doctorId == null) r
      ];

  /// The shifts the sheet holds, counted off the grid.
  int get placed => rows.fold(0, (sum, r) => sum + r.countedShifts);

  /// The cover the department's rule asks for in this month.
  int get requirement => coverageRequirement(config, year, month);

  /// The number each doctor's row suggests for the month being built: the
  /// sheet's own total when it has one, otherwise what the row actually holds.
  /// A suggestion for the screen; applying it is the head's decision.
  Map<String, int> get suggestedNumbers {
    final out = <String, int>{};
    for (final r in rows) {
      final id = r.doctorId;
      if (id == null) continue;
      out[id] = r.sheetNumber ?? r.countedShifts;
    }
    return out;
  }

  /// Leave, as ranges, per doctor. Read from the sheet, never written to the
  /// department by the import itself: leave belongs to the doctor's card, and
  /// the head saves that.
  Map<String, List<LeaveRange>> leaveByDoctor() {
    final out = <String, List<LeaveRange>>{};
    for (final r in rows) {
      final id = r.doctorId;
      if (id == null || r.leaveByDay.isEmpty) continue;
      final dayNumbers = r.leaveByDay.keys.toList()..sort();
      var start = dayNumbers.first;
      var previous = start;
      for (final d in dayNumbers.skip(1)) {
        if (d == previous + 1 && r.leaveByDay[d] == r.leaveByDay[previous]) {
          previous = d;
          continue;
        }
        out.putIfAbsent(id, () => []).add(_range(start, previous, r));
        start = d;
        previous = d;
      }
      out.putIfAbsent(id, () => []).add(_range(start, previous, r));
    }
    return out;
  }

  LeaveRange _range(int from, int to, ImportRow row) => LeaveRange(
        from: dateKey(DateTime(year, month, from)),
        to: dateKey(DateTime(year, month, to)),
        type: row.leaveByDay[from] ?? '',
      );

  /// The month this sheet describes, as a draft the head can open and look at.
  ///
  /// A sheet is not a generated month: it carries no seed, no engine and no
  /// verdict. It opens as a draft, names its source in [MonthSchedule.solverVersion],
  /// and the validator judges it like any other month - a month imported from a
  /// sheet is never described as clean because it came from a sheet.
  MonthSchedule toSchedule({Map<String, int>? numbers}) {
    final byDay = <String, List<Slot>>{};
    final owner = <int, String?>{
      for (final r in rows) r.row: r.doctorId,
    };
    for (var d = 1; d <= daysInMonth; d++) {
      final date = DateTime(year, month, d);
      final rule = config.postsFor(date);
      final slots = <Slot>[for (final code in rule) Slot(code: code)];
      for (final r in rows) {
        final id = owner[r.row];
        if (id == null) continue;
        final code = r.shiftsByDay[d];
        if (code == null) continue;
        Slot? target;
        for (final s in slots) {
          if (s.code == code && !s.filled) {
            target = s;
            break;
          }
        }
        if (target == null) {
          // The sheet had a post the rule does not ask for. It is kept and
          // counted as surplus rather than dropped: a month that silently loses
          // a post is the failure the requirement count exists to catch.
          target = Slot(code: code);
          slots.add(target);
        }
        target.doctorId = id;
      }
      byDay[dateKey(date)] = slots;
    }

    // Rule 70 item 3: the hours the sheet's legend stated for a code are the
    // hours this month is written with. The snapshot is copied before it is
    // touched - toJson() hands back the department's own lists, and a month
    // that edited them would change the department it was imported from.
    final settings =
        jsonDecode(jsonEncode(config.toJson())) as Map<String, dynamic>;
    final codeRows = (settings['shiftCodes'] as List?) ?? const [];
    for (final decision in codes.decisions) {
      final hours = decision.hours;
      final code = decision.code;
      if (hours == null || code == null) continue;
      for (final row in codeRows) {
        if (row is Map && row['code'] == code) {
          row['start'] = _hhmm(hours.startMin);
          row['end'] = _hhmm(hours.endMin);
        }
      }
    }

    final monthNumbers = numbers ??
        {
          for (final doctor in config.doctors) doctor.id: doctor.targetShifts,
        };
    // The sheet tells three kinds of day apart - worked, away, off - and the
    // month used to keep only the first. A doctor away for a week, or off for
    // two days, was handed a month that counted those days as missing shifts:
    // a number about his own leave, which is the number he would argue with.
    // Leave becomes the month's own absence record, off becomes its own list,
    // and the numbers follow what the sheet actually says.
    final absences = <MonthAbsence>[
      for (final entry in leaveByDoctor().entries)
        for (final range in entry.value)
          MonthAbsence(
            doctorId: entry.key,
            from: range.from,
            to: range.to,
            reason: range.type,
          ),
    ];
    final offDays = <String, List<String>>{};
    for (final row in rows) {
      final id = row.doctorId;
      if (id == null || row.offDays.isEmpty) continue;
      final keys = offDays.putIfAbsent(id, () => []);
      for (final day in row.offDays) {
        keys.add(dateKey(DateTime(year, month, day)));
      }
    }
    // The decisions the person made about the sheet's codes travel with the
    // month. Without them the month can show a code it cannot explain, and the
    // next person to open the import is asked the same questions again.
    final importMapping = <String, String>{
      for (final decision in codes.decisions)
        if (decision.decided) decision.text: decision.kind.name,
    };
    settings['workbookImport'] = {
      'header': headerLines,
      'legend': legend,
      'shiftCodes': {
        for (final decision in codes.decisions)
          if (decision.code != null) decision.text: decision.code
      },
      'doctors': [
        for (final row in rows)
          {'row': row.row + 1, 'name': row.rawName, 'doctorId': row.doctorId}
      ],
    };
    final draft = MonthSchedule(
      year: year,
      month: month,
      days: byDay,
      report: const GenerationReport(required: 0, filled: 0),
      state: MonthState.draft,
      imported: true,
      // An imported month is not a provisional build: it was not built here at
      // all. It carries its own mark (`imported`) and its own sentence, so the
      // provisional label would say the wrong thing about it. The default is
      // "not proven", and this path answers the question rather than leaving it
      // to the default.
      provisional: false,
      solverVersion: 'imported-sheet-1',
      terms: MonthTerms(
        numbers: monthNumbers,
        settings: settings,
        settingsVersion: config.settingsVersion,
        takenAt: DateTime.now().toIso8601String(),
        absences: absences,
        offDays: offDays,
        importMapping: importMapping,
        importHospital: hospitalLine,
      ),
    );
    return recountMonth(config, draft);
  }

  /// Minutes from midnight as the settings write a shift's time.
  static String _hhmm(int minutes) {
    final hour = (minutes ~/ 60).toString().padLeft(2, '0');
    final minute = (minutes % 60).toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  /// What the next month learns from this one: the year's counts so far, which
  /// is what the look-back rules read. Built from the month this sheet
  /// describes, so an imported month teaches the next month exactly as a
  /// generated one does.
  YearLedger ledger() =>
      YearLedger(year: year).add(config, toSchedule(), asRecord: true);
}

/// One thing the sheet says that stops it, or that a person should see.
class ImportProblem {
  /// A stable key the screen turns into a sentence in the reader's language.
  final String key;

  /// What the sheet wrote, when the problem is about a particular text.
  final String? detail;

  /// The row in the sheet, when the problem is about a row.
  final int? row;

  const ImportProblem(this.key, {this.detail, this.row});
}

/// Reads a grid into a [RosterImport].
class RosterReader {
  /// Reads the sheet for [year]/[month]. Every name is left unowned: the reader
  /// suggests an exact spelling match and nothing more.
  static RosterImport read({
    required SheetGrid grid,
    required DepartmentConfig config,
    required int year,
    required int month,
    CodeMap? codes,
    bool blanksAreOff = false,
  }) {
    final table = GridFinder.find(grid);
    final days = DateTime(year, month + 1, 0).day;
    final problems = <ImportProblem>[];
    final warnings = <ImportProblem>[];

    if (!table.found) {
      problems.add(ImportProblem('noTable', detail: table.problem));
      return RosterImport(
        config: config,
        year: year,
        month: month,
        daysInMonth: days,
        dayColumns: const [],
        rows: const [],
        coverDiffs: const [],
        headerLines: const [],
        legend: const {},
        codes: codes ?? CodeMap.empty(),
        problems: problems,
      );
    }

    // The day each column carries.
    final dayColumns = <MapEntry<int, int>>[];
    final header = table.weekdayRow;
    final explicitDates = header == null
        ? <int, DateTime>{}
        : {
            for (final col in table.dayCols)
              if (SheetGrid.dateHeader(grid.textAt(header, col))
                  case final date?)
                col: date,
          };
    if (explicitDates.isNotEmpty) {
      for (final col in table.dayCols) {
        final date = explicitDates[col];
        if (date == null || date.year != year || date.month != month) {
          problems.add(ImportProblem('dateOutsideImport',
              detail: grid.textAt(header!, col)));
        } else {
          dayColumns.add(MapEntry(col, date.day));
        }
      }
    } else if (table.dayNumberRow != null ||
        (header != null &&
            table.dayCols.every((col) =>
                int.tryParse(grid.textAt(header, col).trim()) != null))) {
      final numberRow = table.dayNumberRow ?? header!;
      for (final col in table.dayCols) {
        final n = int.tryParse(grid.textAt(numberRow, col).trim());
        if (n == null) continue;
        if (n < 1 || n > days) {
          warnings.add(ImportProblem('dayOutsideMonth',
              detail: '$n', row: table.dayNumberRow));
          continue;
        }
        dayColumns.add(MapEntry(col, n));
      }
    } else if (table.dayCols.length == days) {
      // No day numbers, but exactly one column per day of the month: the order
      // is the month's order, which is checkable rather than assumed.
      for (var i = 0; i < table.dayCols.length; i++) {
        dayColumns.add(MapEntry(table.dayCols[i], i + 1));
      }
    } else {
      problems.add(ImportProblem('noDayNumbers',
          detail: '${table.dayCols.length}/$days'));
    }

    final seenDays = <int>{};
    for (final e in dayColumns) {
      if (!seenDays.add(e.value)) {
        problems.add(ImportProblem('dayRepeated', detail: '${e.value}'));
      }
    }

    final codeMap =
        codes ?? CodeMapper.propose(grid: grid, table: table, config: config);

    // Names: suggested by exact spelling only, owned by nobody.
    final byName = <String, Doctor>{
      for (final d in config.doctors) _fold(d.name): d,
    };
    final rows = <ImportRow>[];
    for (var row = table.firstDoctorRow; row < table.endDoctorRow; row++) {
      final rawName = table.doctorName(grid, row);
      if (rawName.isEmpty) continue;
      final suggested = byName[_fold(rawName)];
      final shifts = <int, String>{};
      final leave = <int, String>{};
      final off = <int>[];
      final blankDays = <int>[];
      for (final entry in dayColumns) {
        var text = grid.textAt(row, entry.key).trim();
        if (text.isEmpty) {
          GridCell? merged;
          for (final earlier in dayColumns) {
            final anchor = grid.at(row, earlier.key);
            if (earlier.key < entry.key &&
                anchor != null &&
                anchor.col + anchor.mergedCols > entry.key) {
              merged = anchor;
              break;
            }
          }
          final kind =
              merged == null ? null : codeMap.kindOf(merged.text.trim());
          if (merged != null &&
              (kind == CodeKind.leave || kind == CodeKind.dayOff)) {
            text = merged.text.trim();
          } else {
            // A merged work/unknown cell is not proof of a shift each day.
            if (blanksAreOff && merged == null) {
              off.add(entry.value);
            } else {
              blankDays.add(entry.value);
            }
            continue;
          }
        }
        final decision = codeMap.decisionFor(text);
        if (decision == null || !decision.decided) continue;
        switch (decision.kind) {
          case CodeKind.shift:
            shifts[entry.value] = decision.code!;
          case CodeKind.leave:
            leave[entry.value] = decision.definition ?? text;
          case CodeKind.dayOff:
            off.add(entry.value);
          case CodeKind.ignore:
          case CodeKind.undecided:
            break;
        }
      }
      int? sheetNumber;
      if (table.totalCol != null) {
        sheetNumber = int.tryParse(grid.textAt(row, table.totalCol!).trim());
      }
      rows.add(ImportRow(
        row: row,
        rawName: rawName,
        suggestedDoctorId: suggested?.id,
        shiftsByDay: shifts,
        leaveByDay: leave,
        offDays: off,
        sheetNumber: sheetNumber,
      ));
    }
    if (seenDays.length != days && problems.isEmpty) {
      problems.add(ImportProblem('missingDays',
          detail: [
            for (var d = 1; d <= days; d++)
              if (!seenDays.contains(d)) d
          ].join(', ')));
    }
    if (rows.isEmpty) {
      problems.add(const ImportProblem('noRows'));
    }

    // The header block, and whether it names this department's hospital.
    final headerLines = table.headerLines;
    String? hospitalLine;
    final hospital = _fold(config.hospital);
    if (hospital.isNotEmpty) {
      for (final line in headerLines) {
        if (_fold(line).contains(hospital)) {
          hospitalLine = line;
          break;
        }
      }
      if (hospitalLine == null) {
        warnings.add(const ImportProblem('headerHospital'));
      }
    }
    for (final line in headerLines) {
      final found = RegExp(r'\b(19|20)\d{2}\b').firstMatch(line);
      if (found != null && found.group(0) != '$year') {
        warnings.add(ImportProblem('headerYear', detail: found.group(0)));
        break;
      }
    }

    // Cover per weekday, counted off the grid, against the rule.
    final found = <int, Map<String, int>>{};
    for (final r in rows) {
      for (final e in r.shiftsByDay.entries) {
        final date = DateTime(year, month, e.key);
        // A date with its own cover (rule 21) is compared against that cover by
        // the validator, per date; measured here against its weekday's default
        // it would read as a difference that is not one.
        if (config.hasDayCover(date)) continue;
        final weekday = date.weekday;
        final perCode = found.putIfAbsent(weekday, () => <String, int>{});
        perCode[e.value] = (perCode[e.value] ?? 0) + 1;
      }
    }
    final coverDiffs = <CoverDiff>[];
    for (var weekday = 1; weekday <= 7; weekday++) {
      final ruleCodes = config.weekdayCover(weekday);
      final rule = <String, int>{};
      for (final c in ruleCodes) {
        rule[c] = (rule[c] ?? 0) + 1;
      }
      final sheet = found[weekday] ?? const <String, int>{};
      final all = <String>{...rule.keys, ...sheet.keys};
      for (final code in all) {
        final want = rule[code] ?? 0;
        final have = sheet[code] ?? 0;
        if (want != have) {
          coverDiffs.add(
              CoverDiff(weekday: weekday, code: code, rule: want, sheet: have));
        }
      }
    }

    return RosterImport(
      config: config,
      year: year,
      month: month,
      daysInMonth: days,
      dayColumns: dayColumns,
      rows: rows,
      coverDiffs: coverDiffs,
      headerLines: headerLines,
      legend: CodeMapper.legendOf(grid, table),
      codes: codeMap,
      hospitalLine: hospitalLine,
      problems: problems,
      warnings: warnings,
    );
  }

  static String _fold(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'\s+'), ' ').trim();
}
