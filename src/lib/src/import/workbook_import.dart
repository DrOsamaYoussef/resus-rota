/// Sheet discovery and the import plan. Nothing in this file writes to storage.
library;

import '../model/model.dart';
import 'code_mapper.dart';
import 'grid_finder.dart';
import 'roster_import.dart';
import 'sheet_grid.dart';
import 'sheet_month.dart';
import 'xlsx_archive.dart';

class SheetPlan {
  final SheetPart part;
  final SheetGrid? grid;
  final FoundTable? table;
  final List<String> logos;
  DateTime? period;
  bool included;
  bool blanksAreOff = false;
  bool skipUnreadable = false;

  /// Only plainly labeled extra tabs get a quiet skip. An unrecognized or
  /// missing sheet is reported, even when another sheet in the file works.
  bool get isReferenceSheet =>
      grid != null &&
      table?.found != true &&
      RegExp(r'^(?:notes?|instructions?|summary|readme|ملاحظات|تعليمات|ملخص)$',
              caseSensitive: false)
          .hasMatch(part.name.trim());
  bool get unreadable => table?.found != true && !isReferenceSheet;
  final choices = <String, ImportCodeChoice>{};
  final owners = <int, String>{};

  SheetPlan(this.part, this.grid, this.table, this.logos, this.period)
      : included = table?.found ?? false;

  List<String> get headers => table?.headerLines ?? const [];
  Map<String, String> get legend => grid == null || table?.found != true
      ? const {}
      : CodeMapper.legendOf(grid!, table!);

  static List<SheetPlan> read(XlsxArchive book) {
    return [for (final part in book.sheets) _read(book, part)];
  }

  static SheetPlan _read(XlsxArchive book, SheetPart part) {
    final xml = book.sheetXml(part);
    if (xml == null) return SheetPlan(part, null, null, const [], null);
    final grid = SheetGrid.parse(xml,
        sharedStrings: book.sharedStrings,
        fillByStyle: book.fillByStyle,
        dateStyles: book.dateStyles,
        date1904: book.date1904);
    final table = GridFinder.find(grid);
    final dates = <DateTime>{
      if (table.weekdayRow case final row?)
        for (final c in table.dayCols)
          if (SheetGrid.dateHeader(grid.textAt(row, c)) case final d?)
            DateTime.utc(d.year, d.month),
    };
    final hints = {
      ...sheetPeriods(part.name),
      for (final line in table.headerLines) ...sheetPeriods(line)
    };
    final period =
        dates.length == 1 && hints.every((hint) => hint == dates.single)
            ? dates.single
            : dates.isEmpty && hints.length == 1
                ? hints.single
                : null;
    final cutoff = [
      table.firstDoctorRow,
      if (table.dayNumberRow != null) table.dayNumberRow!,
      if (table.weekdayRow != null) table.weekdayRow!
    ].reduce((a, b) => a < b ? a : b);
    return SheetPlan(
        part, grid, table, book.headerImages(part, cutoff), period);
  }

  RosterImport? preview(DepartmentConfig config) {
    final d = period;
    if (d == null || table?.found != true || grid == null) return null;
    final codeMap =
        CodeMapper.propose(grid: grid!, table: table!, config: config);
    for (final item in codeMap.decisions) {
      final choice = choices[item.text];
      if (choice != null) {
        codeMap.decide(item.text, choice.kind,
            code: choice.shift?.code ?? choice.existingCode);
      } else {
        final meaning = legend[item.text.toLowerCase()];
        if (meaning != null &&
            item.hours == null &&
            (item.suggested == CodeKind.leave ||
                item.suggested == CodeKind.dayOff)) {
          if (item.reasonKey == 'codeKnown') {
            codeMap.decide(item.text, CodeKind.undecided);
          } else {
            codeMap.decide(item.text, item.suggested!);
          }
        }
      }
    }
    final r = RosterReader.read(
        grid: grid!,
        config: config,
        year: d.year,
        month: d.month,
        codes: codeMap,
        blanksAreOff: blanksAreOff);
    final idsByName = <String, List<String>>{};
    for (final doctor in config.doctors) {
      idsByName.putIfAbsent(foldName(doctor.name), () => []).add(doctor.id);
    }
    final ownersByRow = <int, String>{};
    for (final row in r.rows) {
      final matches = idsByName[foldName(row.rawName)] ?? const [];
      final id =
          owners[row.row] ?? (matches.length == 1 ? matches.single : null);
      if (id != null) ownersByRow[row.row] = id;
    }
    final repeated = ownersByRow.values.toSet().length != ownersByRow.length;
    return RosterImport(
        config: config,
        year: r.year,
        month: r.month,
        daysInMonth: r.daysInMonth,
        dayColumns: r.dayColumns,
        rows: [for (final row in r.rows) row.withDoctor(ownersByRow[row.row])],
        coverDiffs: r.coverDiffs,
        headerLines: r.headerLines,
        legend: r.legend,
        codes: r.codes,
        hospitalLine: r.hospitalLine,
        warnings: r.warnings,
        problems: [
          ...r.problems,
          if (repeated) const ImportProblem('duplicateDoctor')
        ]);
  }
}

class ImportCodeChoice {
  final CodeKind kind;
  final ShiftCode? shift;
  final String? existingCode;
  const ImportCodeChoice(this.kind, {this.shift, this.existingCode});
}

String foldName(String value) =>
    value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

String? sheetIdentity(Iterable<SheetPlan> sheets, RegExp label) {
  final values = <String, String>{};
  for (final line in sheets.expand((sheet) => sheet.headers)) {
    final low = line.toLowerCase().trim();
    final match = label.firstMatch(low);
    if (match == null) continue;
    final value = line.trim().substring(match.end).trim();
    if (value.isNotEmpty) values[foldName(value)] = value;
  }
  return values.length == 1 ? values.values.single : null;
}

/// First-run data is proposed from cells the workbook actually contains.
/// A historical duty grid cannot tell us a department's rules or minimum cover.
DepartmentConfig firstDepartment(
    {required List<SheetPlan> sheets,
    required String id,
    required String name,
    required String hospital,
    String? logo}) {
  final shifts = <String, ShiftCode>{};
  final doctors = <String, Doctor>{};
  for (final sheet in sheets.where((s) => s.included)) {
    final grid = sheet.grid;
    final table = sheet.table;
    if (grid == null || table == null || !table.found) continue;
    for (var row = table.firstDoctorRow; row < table.endDoctorRow; row++) {
      final text = table.doctorName(grid, row);
      doctors.putIfAbsent(
          foldName(text),
          () => Doctor(
              id: 'doctor-${doctors.length + 1}', name: text, targetShifts: 0));
    }
    for (final token in table.bodyTextCounts.keys) {
      final key = token.toLowerCase();
      final choice = sheet.choices[token];
      if (choice?.shift case final shift?) {
        shifts.putIfAbsent(key, () => shift);
        continue;
      }
      if (choice != null) continue;
      final definition = sheet.legend[key];
      final hours = definition == null ? null : CodeMapper.timesOf(definition);
      if (hours != null && definition != null) {
        shifts.putIfAbsent(
            key,
            () => ShiftCode(
                code: token,
                label: definition,
                startMin: hours.startMin,
                endMin: hours.endMin));
      }
    }
  }
  return DepartmentConfig(
      id: id,
      name: name,
      hospital: hospital,
      coverage: const {},
      shiftCodes: shifts.values.toList(),
      doctors: doctors.values.toList(),
      logoDataUri: logo,
      chiefSignature: '',
      directorSignature: '');
}
