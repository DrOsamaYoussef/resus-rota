/// Finds the roster table inside a worksheet.
///
/// Departments lay their sheets out differently: a title block above the grid,
/// a legend below it, day columns as dates or as weekday letters or as numbers
/// 1 to 31, doctor names in one column or split into name and title, a totals
/// column at the end or a totals row at the bottom, and sometimes two tables on
/// one sheet. So nothing here assumes a position. It looks for the shape a
/// roster has and reports what it found, including what it could not find, so
/// the screen can ask instead of guess.
library;

import 'sheet_grid.dart';

/// What the finder is sure of, and what it is not.
class FoundTable {
  /// The first row of the table body (a doctor's row).
  final int firstDoctorRow;

  /// One past the last row of the table body.
  final int endDoctorRow;

  /// The column that holds the doctor's name.
  final int nameCol;
  final List<int> nameParts;

  String doctorName(SheetGrid grid, int row) =>
      (nameParts.isEmpty ? [nameCol] : nameParts)
          .map((col) => grid.textAt(row, col).trim())
          .where((part) => part.isNotEmpty)
          .join(' ');

  /// The columns that hold the days, in sheet order.
  final List<int> dayCols;

  /// The row that carries the day numbers, or null when the sheet does not say.
  final int? dayNumberRow;

  /// The row that carries the weekday letters, or null.
  final int? weekdayRow;

  /// The column that carries a per-doctor total, or null.
  final int? totalCol;

  /// Every distinct cell text inside the body, with how often it appears. The
  /// codes are decided from this, never from a list the app already knows.
  final Map<String, int> bodyTextCounts;

  /// The rows above the body that hold the header block (hospital, department,
  /// month), as their own text, in sheet order.
  final List<String> headerLines;

  /// Why a table was not found, when one was not.
  final String? problem;

  const FoundTable({
    required this.firstDoctorRow,
    required this.endDoctorRow,
    required this.nameCol,
    this.nameParts = const [],
    required this.dayCols,
    required this.bodyTextCounts,
    this.dayNumberRow,
    this.weekdayRow,
    this.totalCol,
    this.headerLines = const [],
    this.problem,
  });

  bool get found => problem == null && dayCols.isNotEmpty;

  /// How many doctor rows the table holds.
  int get doctorRows => endDoctorRow - firstDoctorRow;
}

/// Looks for the roster table in [grid].
class GridFinder {
  /// A day column header may be a weekday name, a month-day number, or a date.
  static const _weekdays = {
    'mon',
    'monday',
    'tue',
    'tues',
    'tuesday',
    'wed',
    'weds',
    'wednesday',
    'thu',
    'thur',
    'thurs',
    'thursday',
    'fri',
    'friday',
    'sat',
    'saturday',
    'sun',
    'sunday',
  };

  static FoundTable find(SheetGrid grid) {
    // 1. The widest run of day-like headers in the sheet is the day header row.
    var bestRow = -1;
    var bestCols = <int>[];
    for (var row = 0; row < grid.rowCount; row++) {
      final cols = <int>[];
      for (var col = 0; col < grid.colCount; col++) {
        if (_isDayHeader(grid.textAt(row, col))) cols.add(col);
      }
      // A run must be contiguous-ish: a roster's days are side by side.
      final run = _longestRun(cols);
      if (run.length > bestCols.length) {
        bestCols = run;
        bestRow = row;
      }
    }
    if (bestCols.length < 5) {
      return const FoundTable(
        firstDoctorRow: 0,
        endDoctorRow: 0,
        nameCol: 0,
        dayCols: [],
        bodyTextCounts: {},
        problem: 'no row of day headers was found: the sheet does not look '
            'like a roster grid',
      );
    }

    // 2. The row below the headers may be a second header row (the day numbers
    //    under the weekday letters, or the other way round).
    int? weekdayRow;
    int? dayNumberRow;
    final below = bestRow + 1;
    var bodyStart = bestRow + 1;
    final hasNumbers = _looksLikeDayNumbers(grid, bestRow, bestCols);
    final hasDates = bestCols
        .any((col) => SheetGrid.dateHeader(grid.textAt(bestRow, col)) != null);
    if (!hasNumbers &&
        !hasDates &&
        below < grid.rowCount &&
        _looksLikeDayNumbers(grid, below, bestCols)) {
      dayNumberRow = below;
      weekdayRow = bestRow;
      bodyStart = below + 1;
    } else {
      weekdayRow = bestRow;
    }

    // 3. The name column is the one to the left of the day columns that carries
    //    the most text in the body.
    final firstDayCol = bestCols.first;
    var nameCol = -1;
    var bestNames = 0;
    var bestNamedHeader = false;
    final firstNames = <int>[];
    final lastNames = <int>[];
    for (var col = 0; col < firstDayCol; col++) {
      var n = 0;
      for (var row = bodyStart; row < grid.rowCount; row++) {
        if (_looksLikeName(grid.textAt(row, col))) n++;
      }
      final heading = grid.textAt(bestRow, col).trim().toLowerCase();
      if (RegExp(r'^(?:first|given|forename)(?: name)?$').hasMatch(heading))
        firstNames.add(col);
      if (RegExp(r'^(?:last|family)(?: name)?$|^surname$').hasMatch(heading))
        lastNames.add(col);
      final namedHeader = RegExp(
              r'^(?:full name|staff name|staff member|names?|doctors?|physicians?|personnel|clinicians?|الموظف|الطبيب|الاسم)$')
          .hasMatch(heading);
      if (n > 0 &&
          ((!bestNamedHeader && namedHeader) ||
              (bestNamedHeader == namedHeader && n > bestNames))) {
        bestNamedHeader = namedHeader;
        bestNames = n;
        nameCol = col;
      }
    }
    final nameParts =
        !bestNamedHeader && firstNames.length == 1 && lastNames.length == 1
            ? [firstNames.single, lastNames.single]
            : const <int>[];
    if (nameParts.isNotEmpty) nameCol = nameParts.first;
    if (nameCol < 0) {
      return FoundTable(
        firstDoctorRow: bodyStart,
        endDoctorRow: bodyStart,
        nameCol: 0,
        dayCols: bestCols,
        weekdayRow: weekdayRow,
        dayNumberRow: dayNumberRow,
        bodyTextCounts: const {},
        problem: 'the day columns were found but no column of names beside '
            'them, so there is nothing to read the roster for',
      );
    }

    // 4. The body runs while the name column keeps naming doctors. A totals row
    //    ends it, because its name cell says something like "on duty".
    var end = bodyStart;
    for (var row = bodyStart; row < grid.rowCount; row++) {
      final name = nameParts.isEmpty
          ? grid.textAt(row, nameCol)
          : nameParts
              .map((col) => grid.textAt(row, col).trim())
              .where((part) => part.isNotEmpty)
              .join(' ');
      if (!_looksLikeName(name)) break;
      end = row + 1;
    }
    if (end == bodyStart) {
      return FoundTable(
        firstDoctorRow: bodyStart,
        endDoctorRow: bodyStart,
        nameCol: nameCol,
        nameParts: nameParts,
        dayCols: bestCols,
        weekdayRow: weekdayRow,
        dayNumberRow: dayNumberRow,
        bodyTextCounts: const {},
        problem: 'the table has headers but no doctor rows under them',
      );
    }

    // 5. A total column: a column past the last day column that holds numbers on
    //    the doctor rows.
    int? totalCol;
    for (var col = bestCols.last + 1; col < grid.colCount; col++) {
      var numeric = 0;
      for (var row = bodyStart; row < end; row++) {
        final t = grid.textAt(row, col).trim();
        if (t.isNotEmpty && int.tryParse(t) != null) numeric++;
      }
      if (numeric >= (end - bodyStart) * 0.8) {
        totalCol = col;
        break;
      }
    }

    // 6. Everything the body holds, counted: this is what the mapping is built
    //    from, so an unknown code is visible rather than dropped.
    final counts = <String, int>{};
    for (var row = bodyStart; row < end; row++) {
      for (final col in bestCols) {
        final t = grid.textAt(row, col).trim();
        if (t.isEmpty) continue;
        counts[t] = (counts[t] ?? 0) + 1;
      }
    }

    // 7. The header block: the text above the day header row, in order.
    final headerLines = <String>[];
    for (var row = 0; row < bestRow; row++) {
      for (var col = 0; col < grid.colCount; col++) {
        final t = grid.textAt(row, col).trim();
        if (t.isNotEmpty) headerLines.add(t);
      }
    }

    return FoundTable(
      firstDoctorRow: bodyStart,
      endDoctorRow: end,
      nameCol: nameCol,
      nameParts: nameParts,
      dayCols: bestCols,
      weekdayRow: weekdayRow,
      dayNumberRow: dayNumberRow,
      totalCol: totalCol,
      bodyTextCounts: counts,
      headerLines: headerLines,
    );
  }

  static List<int> _longestRun(List<int> cols) {
    if (cols.isEmpty) return const [];
    var best = <int>[];
    var current = <int>[cols.first];
    for (var i = 1; i < cols.length; i++) {
      if (cols[i] == cols[i - 1] + 1) {
        current.add(cols[i]);
      } else {
        if (current.length > best.length) best = List<int>.from(current);
        current = <int>[cols[i]];
      }
    }
    if (current.length > best.length) best = current;
    return best;
  }

  static bool _isDayHeader(String text) {
    final t = text.trim().toLowerCase();
    if (t.isEmpty) return false;
    if (SheetGrid.dateHeader(t) != null) return true;
    if (_weekdays.contains(t)) return true;
    if (_weekdays.contains(t.replaceAll('.', ''))) return true;
    final n = int.tryParse(t);
    if (n != null && n >= 1 && n <= 31) return true;
    // A date written out: 1/1, 2027-01-01, 01-Jan.
    if (RegExp(r'^\d{1,2}[/-]\d{1,2}([/-]\d{2,4})?$').hasMatch(t)) return true;
    if (RegExp(r'^\d{1,2}[- ][a-z]{3,9}$').hasMatch(t)) return true;
    return false;
  }

  static bool _looksLikeDayNumbers(SheetGrid grid, int row, List<int> cols) {
    var n = 0;
    for (final col in cols) {
      final t = grid.textAt(row, col).trim();
      final v = int.tryParse(t);
      if (v != null && v >= 1 && v <= 31) n++;
    }
    return n >= cols.length * 0.8;
  }

  /// Header words that sit where a name would, and legend entries that carry a
  /// definition. Neither is a doctor, and treating one as a doctor is how a
  /// legend becomes a row of the roster.
  static const _notNames = {
    'date',
    'days',
    'day',
    'no.',
    'no',
    'name',
    'legend'
  };

  static bool _looksLikeName(String text) {
    final t = text.trim();
    if (t.isEmpty) return false;
    if (t.length < 3) return false;
    if (int.tryParse(t) != null) return false;
    // A legend entry, a time range, or a header word.
    if (t.contains(':') || t.contains('=')) return false;
    if (RegExp(r'\d{1,2}:\d{2}').hasMatch(t)) return false;
    if (_notNames.contains(t.toLowerCase())) return false;
    // A letter, so "Dr.Wael", "Wael", "د. وائل" all count; a code like "A" or
    // "B*" does not.
    return t.runes.any((r) =>
        (r >= 65 && r <= 90) ||
        (r >= 97 && r <= 122) ||
        (r >= 0x0600 && r <= 0x06FF));
  }
}
