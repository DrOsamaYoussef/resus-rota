/// The hospital's own workbook, filled from a stored month.
///
/// The plan's approved feature 5 (master plan section 3, item 14): "export into
/// the hospital's own workbook template ... a template file per department with
/// named placeholders, stored with the department, not with the device", and
/// the evidence it asks for is "one department's workbook template filled from
/// a stored month, with every placeholder named in the file".
///
/// So the department keeps its own .xlsx - its letterhead, its fonts, its
/// borders, its merged cells, its own columns - and writes a placeholder in
/// each cell it wants filled. Nothing else in the file is touched: a fill
/// rewrites the cells that carry a placeholder and adds the cells a block
/// needs, and every other part of the workbook (styles, images, print setup,
/// column widths) is carried through byte for byte.
///
/// The rules document (v1.20) does not name a template, a placeholder or a
/// setting for one, so this file invents no rule: what it fills is the content
/// rule 50 already puts on the department's sheet - the hospital, the
/// department and the month across the top, the legend, each doctor's count,
/// the count of doctors on each day, the month's count of each code, the leave
/// list and the two signature lines. The grammar and the chooser are a product
/// decision that goes to the owner before this ships.
///
/// Like the engine, this file emits facts and never a sentence: a problem is a
/// [TemplateProblem] with a kind and the offending key, and the screen writes
/// it in the reader's language.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../import/xlsx_archive.dart';
import '../model/model.dart';
import 'exporter.dart';

/// What a placeholder may say, and whether it is one value or a block. The list
/// is closed on purpose: a key that is not here is refused rather than left in
/// a document that gets signed.
const Map<String, String> templateKeys = {
  'hospital': 'scalar',
  'department': 'scalar',
  'month': 'scalar',
  'year': 'scalar',
  'month_number': 'scalar',
  'days': 'scalar',
  'doctors': 'scalar',
  'paper': 'scalar',
  'grid': 'block',
  'cover': 'block',
  'legend': 'block',
  'leave': 'block',
  'totals': 'block',
  'signatures': 'block',
};

/// Why a template cannot be filled. The kind is the fact; the sentence belongs
/// to the screen.
enum TemplateProblemKind {
  /// The bytes are not a workbook this app can open.
  notAWorkbook,

  /// The workbook has no sheet this app can read.
  noSheet,

  /// The workbook carries no placeholder, so there is nothing to fill.
  noPlaceholders,

  /// A placeholder names something this app does not fill.
  unknownKey,

  /// Two cells claim the same value, so the app cannot tell which one is meant.
  duplicateKey,

  /// The month is not approved: rule 13, a draft does not print or export.
  notApproved,
}

class TemplateProblem {
  final TemplateProblemKind kind;

  /// The placeholder key, without its braces, when the problem names one.
  final String? key;

  /// The sheet and cell, when the problem names one.
  final String? cell;

  const TemplateProblem(this.kind, {this.key, this.cell});

  @override
  String toString() => 'TemplateProblem($kind, key: $key, cell: $cell)';
}

/// One cell of the workbook that carries a placeholder.
class TemplateCell {
  final String sheet;
  final String cell;
  final String key;
  const TemplateCell(this.sheet, this.cell, this.key);
}

/// Raised by [HospitalTemplate.fill] when the template cannot be filled.
class TemplateFillError implements Exception {
  final TemplateProblem problem;
  const TemplateFillError(this.problem);
  @override
  String toString() => 'TemplateFillError($problem)';
}

/// A department's own workbook, read once: what it carries, and how to fill it.
class HospitalTemplate {
  final String fileName;

  /// The workbook exactly as the department handed it over.
  final Uint8List bytes;

  /// Every placeholder found, in workbook order.
  final List<TemplateCell> placeholders;

  /// What is wrong with the file. Empty means it can be filled.
  final List<TemplateProblem> problems;

  const HospitalTemplate({
    required this.fileName,
    required this.bytes,
    required this.placeholders,
    required this.problems,
  });

  bool get canFill => problems.isEmpty && placeholders.isNotEmpty;

  /// The keys this file fills, in workbook order.
  List<String> get keys => [for (final p in placeholders) p.key];

  /// Reads a workbook and says what it found. It never throws: a file that
  /// cannot be filled comes back with the reason in [problems], so a screen can
  /// show what it refused instead of a dead button.
  static HospitalTemplate read(String fileName, Uint8List bytes) {
    final placeholders = <TemplateCell>[];
    final problems = <TemplateProblem>[];
    XlsxArchive archive;
    try {
      archive = XlsxArchive.open(bytes);
    } catch (_) {
      return HospitalTemplate(
        fileName: fileName,
        bytes: bytes,
        placeholders: const [],
        problems: const [TemplateProblem(TemplateProblemKind.notAWorkbook)],
      );
    }
    if (archive.sheets.isEmpty) {
      return HospitalTemplate(
        fileName: fileName,
        bytes: bytes,
        placeholders: const [],
        problems: const [TemplateProblem(TemplateProblemKind.noSheet)],
      );
    }
    final seenScalars = <String>{};
    for (final sheet in archive.sheets) {
      final xml = archive.parts[sheet.path];
      if (xml == null) continue;
      for (final cell in foundCells(xml, archive.sharedStrings)) {
        final key = keyIn(cell.text);
        if (key == null) continue;
        final kind = templateKeys[key];
        if (kind == null) {
          problems.add(TemplateProblem(TemplateProblemKind.unknownKey,
              key: key, cell: '${sheet.name}!${cell.ref}'));
          continue;
        }
        if (kind == 'scalar') {
          if (!seenScalars.add(key)) {
            problems.add(TemplateProblem(TemplateProblemKind.duplicateKey,
                key: key, cell: '${sheet.name}!${cell.ref}'));
            continue;
          }
        }
        placeholders.add(TemplateCell(sheet.name, cell.ref, key));
      }
    }
    if (placeholders.isEmpty && problems.isEmpty) {
      problems.add(const TemplateProblem(TemplateProblemKind.noPlaceholders));
    }
    return HospitalTemplate(
      fileName: fileName,
      bytes: bytes,
      placeholders: placeholders,
      problems: problems,
    );
  }

  /// The workbook with this month written into it.
  ///
  /// Rule 13 is checked here and not only on the button: a draft month does not
  /// export, whatever screen asked.
  Uint8List fill(DepartmentConfig config, MonthSchedule schedule,
      {ExportLabels labels = const ExportLabels()}) {
    if (!schedule.canExport) {
      throw const TemplateFillError(
          TemplateProblem(TemplateProblemKind.notApproved));
    }
    if (!canFill) {
      throw TemplateFillError(problems.isEmpty
          ? const TemplateProblem(TemplateProblemKind.noPlaceholders)
          : problems.first);
    }

    final archive = ZipDecoder().decodeBytes(bytes);
    final book = XlsxArchive.open(bytes);
    final edited = <String, Uint8List>{};

    for (final sheet in book.sheets) {
      final mine = placeholders.where((p) => p.sheet == sheet.name).toList();
      if (mine.isEmpty) continue;
      final xml = book.parts[sheet.path];
      if (xml == null) continue;
      final edit = _SheetEdit(xml);
      for (final placeholder in mine) {
        final value = valueFor(placeholder.key, config, schedule, labels);
        if (value != null) {
          edit.writeCell(placeholder.cell, value);
        } else {
          edit.writeBlock(
              placeholder.cell, blockFor(placeholder.key, config, schedule, labels));
        }
      }
      edited[sheet.path] = edit.bytes;
    }

    final out = Archive();
    for (final entry in archive.files) {
      if (!entry.isFile) continue;
      final replaced = edited[entry.name];
      final data = replaced ?? entry.readBytes()!;
      out.addFile(ArchiveFile(entry.name, data.length, data));
    }
    return Uint8List.fromList(ZipEncoder().encode(out));
  }

  /// The text a scalar placeholder takes, or null when the key is a block.
  String? valueFor(String key, DepartmentConfig config, MonthSchedule schedule,
      ExportLabels labels) {
    final dates = schedule.orderedDates;
    switch (key) {
      case 'hospital':
        return config.hospital;
      case 'department':
        return config.name;
      case 'month':
        return '${labels.months[schedule.month - 1]} ${schedule.year}';
      case 'year':
        return '${schedule.year}';
      case 'month_number':
        return '${schedule.month}';
      case 'days':
        return '${dates.length}';
      case 'doctors':
        return '${config.doctors.length}';
      case 'paper':
        return config.paperSize;
      default:
        return null;
    }
  }

  /// The rows a block placeholder writes from its cell: one list per row, one
  /// value per column, the first value in the placeholder's own cell.
  List<List<String>> blockFor(String key, DepartmentConfig config,
      MonthSchedule schedule, ExportLabels labels) {
    final dates = schedule.orderedDates;
    switch (key) {
      case 'grid':
        final counts = schedule.countByDoctor();
        return [
          <String>[
            labels.doctor,
            for (final date in dates) '${int.parse(date.substring(8, 10))}',
            labels.shifts,
          ],
          for (final doctor in config.doctors)
            <String>[
              doctor.name,
              for (final date in dates) _codeOn(schedule, date, doctor.id),
              '${counts[doctor.id] ?? 0}',
            ],
        ];
      case 'cover':
        return [
          <String>[
            for (final date in dates) '${_onDutyCount(config, schedule, date)}',
          ],
        ];
      case 'legend':
        return [
          for (final shift in config.shiftCodes)
            <String>[
              shift.code,
              shift.noHours
                  ? labels.noHours
                  : '${_hhmm(shift.startMin)}-${_hhmm(shift.endMin)}',
            ],
        ];
      case 'leave':
        return [
          for (final row in _leaveRanges(config, schedule))
            <String>[row.$1, row.$2, row.$3, row.$4],
        ];
      case 'totals':
        final byCode = <String, int>{};
        for (final slots in schedule.days.values) {
          for (final slot in slots) {
            if (slot.doctorId == null) continue;
            byCode[slot.code] = (byCode[slot.code] ?? 0) + 1;
          }
        }
        return [
          for (final code in config.shiftCodes)
            <String>[code.code, '${byCode[code.code] ?? 0}'],
          <String>[
            labels.totals,
            '${byCode.values.fold<int>(0, (a, b) => a + b)}',
          ],
        ];
      case 'signatures':
        return [
          <String>[labels.chiefSign, labels.chiefSignName],
          <String>[labels.directorSign, labels.directorSignName],
        ];
      default:
        return const [];
    }
  }

  /// The single code a doctor holds on a date, or an empty cell, as the printed
  /// sheet reads it: one code per cell, and two shifts on one day shown so they
  /// cannot pass as one.
  static String _codeOn(MonthSchedule schedule, String date, String doctorId) {
    final mine = (schedule.days[date] ?? const <Slot>[])
        .where((s) => s.doctorId == doctorId)
        .map((s) => s.code)
        .toList();
    return mine.join(' ');
  }

  /// Rule 50 as the sheet reads it: a doctor holding a code with no hours is
  /// not on duty, so a day's count is doctors, not cells.
  static int _onDutyCount(
      DepartmentConfig config, MonthSchedule schedule, String date) {
    final ids = <String>{};
    for (final slot in schedule.days[date] ?? const <Slot>[]) {
      final id = slot.doctorId;
      if (id == null) continue;
      final shift = config.shiftByCode(slot.code);
      if (shift != null && shift.noHours) continue;
      ids.add(id);
    }
    return ids.length;
  }

  /// The leave the month carries: a stated range as it was stated, and a run of
  /// unavailable days as the days it covers.
  static List<(String, String, String, String)> _leaveRanges(
      DepartmentConfig config, MonthSchedule schedule) {
    final rows = <(String, String, String, String)>[];
    final dates = schedule.orderedDates;
    for (final doctor in config.doctors) {
      if (doctor.leave.isNotEmpty) {
        for (final range in doctor.leave) {
          if (range.dates.any(dates.contains)) {
            rows.add((doctor.name, range.from, range.to, range.type));
          }
        }
        continue;
      }
      final leave = doctor.unavailableDates.toSet();
      String? start;
      String? prev;
      for (final date in dates) {
        if (leave.contains(date)) {
          start ??= date;
          prev = date;
        } else if (start != null) {
          rows.add((doctor.name, start, prev!, ''));
          start = null;
          prev = null;
        }
      }
      if (start != null) rows.add((doctor.name, start, prev!, ''));
    }
    return rows;
  }

  static String _hhmm(int minutes) {
    final h = (minutes ~/ 60) % 24;
    final m = minutes % 60;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
  }

  static final RegExp _placeholder =
      RegExp(r'^\{\{\s*([A-Za-z_][A-Za-z0-9_]*)\s*\}\}$');

  /// The key a cell carries, without its braces, or null when the cell holds
  /// anything else.
  static String? keyIn(String text) =>
      _placeholder.firstMatch(text.trim())?.group(1);
}

// ---------------------------------------------------------------------------
// Reading and writing the sheet XML itself
// ---------------------------------------------------------------------------

/// One cell as the sheet holds it: its reference and the text a person reads.
class FoundCell {
  final String ref;
  final String text;
  const FoundCell(this.ref, this.text);
}

final RegExp _rowPattern = RegExp(r'<row\b([^>]*?)(/>|>(.*?)</row>)',
    dotAll: true, caseSensitive: false);
final RegExp _cellPattern = RegExp(r'<c\b([^>]*?)(/>|>(.*?)</c>)',
    dotAll: true, caseSensitive: false);
final RegExp _refPattern = RegExp(r'\br="([A-Za-z]+)(\d+)"');
final RegExp _stylePattern = RegExp(r'\bs="(\d+)"');
final RegExp _valuePattern = RegExp(r'<v[^>]*>(.*?)</v>', dotAll: true);
final RegExp _inlineTextPattern = RegExp(r'<t[^>]*>(.*?)</t>', dotAll: true);

/// Every cell of a sheet that carries text, with the text resolved through the
/// shared string table. Cells with no text are left out: a placeholder is text.
List<FoundCell> foundCells(String sheetXml, List<String> sharedStrings) {
  final out = <FoundCell>[];
  for (final row in _rowPattern.allMatches(sheetXml)) {
    final inner = row.group(3);
    if (inner == null) continue;
    for (final cell in _cellPattern.allMatches(inner)) {
      final attrs = cell.group(1) ?? '';
      final ref = _refPattern.firstMatch(attrs);
      if (ref == null) continue;
      final text = _cellText(attrs, cell.group(3) ?? '', sharedStrings);
      if (text.trim().isEmpty) continue;
      out.add(FoundCell('${ref.group(1)!.toUpperCase()}${ref.group(2)}', text));
    }
  }
  return out;
}

String _cellText(String attrs, String inner, List<String> sharedStrings) {
  final type = RegExp(r'\bt="([^"]+)"').firstMatch(attrs)?.group(1);
  if (type == 'inlineStr') {
    final buffer = StringBuffer();
    for (final t in _inlineTextPattern.allMatches(inner)) {
      buffer.write(_unescape(t.group(1) ?? ''));
    }
    return buffer.toString();
  }
  final value = _valuePattern.firstMatch(inner)?.group(1);
  if (value == null) return '';
  if (type == 's') {
    final index = int.tryParse(value.trim());
    if (index == null || index < 0 || index >= sharedStrings.length) return '';
    return sharedStrings[index];
  }
  return _unescape(value);
}

String _unescape(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

String _escape(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');

/// Column letters to a zero-based index, and back.
int columnOf(String letters) {
  var n = 0;
  for (final unit in letters.toUpperCase().codeUnits) {
    n = n * 26 + (unit - 64);
  }
  return n - 1;
}

String lettersOf(int column) {
  var n = column + 1;
  final buffer = StringBuffer();
  while (n > 0) {
    final rem = (n - 1) % 26;
    buffer.write(String.fromCharCode(65 + rem));
    n = (n - 1) ~/ 26;
  }
  return String.fromCharCodes(buffer.toString().codeUnits.reversed);
}

/// One worksheet's XML, with the cells a fill touches rewritten in place.
///
/// Only `<sheetData>` is rebuilt. Everything around it - the sheet's views, its
/// print setup, its column widths - is carried through as it was, and so is
/// every cell the fill does not write.
class _SheetEdit {
  final String _before;
  final String _after;
  final List<_Row> _rows;

  _SheetEdit._(this._before, this._rows, this._after);

  factory _SheetEdit(String xml) {
    final open = RegExp(r'<sheetData\b[^>]*?(/?)>', caseSensitive: false)
        .firstMatch(xml);
    if (open == null) {
      // No sheetData: a sheet with nothing in it. Nothing can be filled there.
      return _SheetEdit._(xml, <_Row>[], '');
    }
    if (open.group(1) == '/') {
      final head = xml.substring(0, open.start);
      final tail = xml.substring(open.end);
      return _SheetEdit._('$head<sheetData>', <_Row>[], '</sheetData>$tail');
    }
    final close = xml.toLowerCase().indexOf('</sheetdata>', open.end);
    final inner = close < 0
        ? xml.substring(open.end)
        : xml.substring(open.end, close);
    final before = xml.substring(0, open.end);
    final after = close < 0 ? '' : xml.substring(close);
    return _SheetEdit._(before, _parseRows(inner), after);
  }

  static List<_Row> _parseRows(String inner) {
    final rows = <_Row>[];
    for (final match in _rowPattern.allMatches(inner)) {
      final attrs = match.group(1) ?? '';
      final number = RegExp(r'\br="(\d+)"').firstMatch(attrs)?.group(1);
      if (number == null) continue;
      final cells = <_Cell>[];
      final body = match.group(3);
      if (body != null) {
        for (final cell in _cellPattern.allMatches(body)) {
          final cellAttrs = cell.group(1) ?? '';
          final ref = _refPattern.firstMatch(cellAttrs);
          if (ref == null) continue;
          cells.add(_Cell(
            columnOf(ref.group(1)!),
            '${ref.group(1)!.toUpperCase()}${ref.group(2)}',
            _styleOf(cellAttrs),
            cell.group(0)!,
          ));
        }
      }
      rows.add(_Row(int.parse(number), attrs, cells));
    }
    rows.sort((a, b) => a.number.compareTo(b.number));
    return rows;
  }

  static String? _styleOf(String attrs) => _stylePattern.firstMatch(attrs)?.group(1);

  Uint8List get bytes =>
      Uint8List.fromList(utf8.encode('$_before${_body()}$_after'));

  String _body() {
    final buffer = StringBuffer();
    for (final row in _rows) {
      buffer.write(row.xml());
    }
    return buffer.toString();
  }

  void writeCell(String ref, String value) {
    final parsed = _refPattern.firstMatch('r="$ref"');
    if (parsed == null) return;
    final column = columnOf(parsed.group(1)!);
    final number = int.parse(parsed.group(2)!);
    final row = _rowFor(number);
    final style = row.cellAt(column)?.style;
    row.set(_Cell.build(column, ref.toUpperCase(), style, value));
  }

  void writeBlock(String ref, List<List<String>> block) {
    if (block.isEmpty) return;
    final parsed = _refPattern.firstMatch('r="$ref"');
    if (parsed == null) return;
    final startColumn = columnOf(parsed.group(1)!);
    final startRow = int.parse(parsed.group(2)!);
    final anchor = _rowFor(startRow).cellAt(startColumn);
    final style = anchor?.style;
    for (var r = 0; r < block.length; r++) {
      final row = _rowFor(startRow + r);
      for (var c = 0; c < block[r].length; c++) {
        final column = startColumn + c;
        final cellRef = '${lettersOf(column)}${startRow + r}';
        final existing = row.cellAt(column);
        row.set(_Cell.build(column, cellRef, existing?.style ?? style,
            block[r][c]));
      }
    }
  }

  _Row _rowFor(int number) {
    for (final row in _rows) {
      if (row.number == number) return row;
    }
    final created = _Row(number, 'r="$number"', <_Cell>[]);
    _rows.add(created);
    _rows.sort((a, b) => a.number.compareTo(b.number));
    return created;
  }
}

class _Row {
  final int number;
  final String attrs;
  final List<_Cell> cells;
  _Row(this.number, this.attrs, this.cells);

  _Cell? cellAt(int column) {
    for (final cell in cells) {
      if (cell.column == column) return cell;
    }
    return null;
  }

  void set(_Cell cell) {
    final index = cells.indexWhere((c) => c.column == cell.column);
    if (index >= 0) {
      cells[index] = cell;
    } else {
      cells.add(cell);
      cells.sort((a, b) => a.column.compareTo(b.column));
    }
  }

  /// The row as it was, with the cells in column order. The row's own
  /// attributes are kept, so a height or a custom format survives the fill.
  String xml() {
    if (cells.isEmpty) return '<row $attrs/>';
    final buffer = StringBuffer('<row $attrs>');
    for (final cell in cells) {
      buffer.write(cell.xml);
    }
    buffer.write('</row>');
    return buffer.toString();
  }
}

class _Cell {
  final int column;
  final String ref;
  final String? style;
  final String xml;

  const _Cell(this.column, this.ref, this.style, this.xml);

  /// A cell carrying [value]: a number stays a number so a workbook's own
  /// formulas still add it up, and anything else is written as text.
  factory _Cell.build(int column, String ref, String? style, String value) {
    final s = style == null ? '' : ' s="$style"';
    final number = RegExp(r'^-?\d+$').hasMatch(value);
    if (value.isEmpty) return _Cell(column, ref, style, '<c r="$ref"$s/>');
    if (number) {
      return _Cell(column, ref, style, '<c r="$ref"$s><v>$value</v></c>');
    }
    return _Cell(
      column,
      ref,
      style,
      '<c r="$ref"$s t="inlineStr"><is>'
      '<t xml:space="preserve">${_escape(value)}</t></is></c>',
    );
  }
}
