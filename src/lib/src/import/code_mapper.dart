/// Deciding what the cells of an imported sheet mean.
///
/// A sheet carries codes the department's own list may not hold: `S`, `*`, a
/// dash, a word in Arabic. Nothing here matches a code by resemblance. A cell
/// text is either one of the department's own codes, or the sheet's legend
/// defines it and a person confirms it, or it is refused with the reason and
/// the count, and the import does not go on until every one of them is decided.
library;

import '../model/model.dart';
import 'grid_finder.dart';
import 'sheet_grid.dart';

/// What a cell text means once a person has said so.
enum CodeKind {
  /// Nobody has said yet: the import waits.
  undecided,

  /// A shift code of the department.
  shift,

  /// Leave: the doctor was away. A leave day is never a worked day.
  leave,

  /// A day off, which is not leave and carries no number.
  dayOff,

  /// Not part of the roster: a note, a dash, a marker.
  ignore,
}

/// One distinct text found in the table body, with what the sheet says about it
/// and what a person has decided.
class CodeDecision {
  /// The cell text exactly as the sheet wrote it.
  final String text;

  /// How many cells carry it.
  final int cells;

  /// A few dates it appears on, for the person deciding: "1, 4, 7".
  final List<String> sampleDates;

  /// The department code this text is, when it is a shift.
  String? code;

  CodeKind kind;

  /// What the sheet itself says the text means, when it has a legend.
  final String? definition;

  /// Why the text still needs a person, or that it does not.
  /// `codeKnown` - it is one of the department's codes.
  /// `codeFromLegend` - the sheet's legend defines it; confirm what it is.
  /// `codeUnknown` - nothing defines it.
  final String reasonKey;

  /// What the person may pick, when the sheet points at one answer.
  final CodeKind? suggested;

  CodeDecision({
    required this.text,
    required this.cells,
    this.sampleDates = const [],
    this.kind = CodeKind.undecided,
    this.code,
    this.definition,
    required this.reasonKey,
    this.suggested,
  });

  bool get decided => kind != CodeKind.undecided;
}

/// Every text the sheet used, with a decision for each. Nothing is written from
/// a sheet until [complete] is true.
class CodeMap {
  final List<CodeDecision> decisions;

  CodeMap(this.decisions);

  CodeMap.empty() : decisions = const [];

  Iterable<CodeDecision> get pending => decisions.where((d) => !d.decided);

  bool get complete => pending.isEmpty;

  CodeDecision? decisionFor(String text) {
    for (final d in decisions) {
      if (d.text == text) return d;
    }
    return null;
  }

  /// The kind this text was decided as, or [CodeKind.undecided] when it was not
  /// in the sheet at all.
  CodeKind kindOf(String text) => decisionFor(text)?.kind ?? CodeKind.undecided;

  /// The department code this text stands for, when it is a shift.
  String? codeOf(String text) {
    final d = decisionFor(text);
    if (d == null || d.kind != CodeKind.shift) return null;
    return d.code;
  }

  /// Decides one text. A shift must name a code; anything else clears the code,
  /// so a leave day cannot keep a shift code by accident.
  void decide(String text, CodeKind kind, {String? code}) {
    final d = decisionFor(text);
    if (d == null) return;
    d.kind = kind;
    d.code = kind == CodeKind.shift ? code : null;
  }

  /// Every text still waiting, in the order the sheet first used them.
  List<String> get pendingTexts => [for (final d in pending) d.text];
}

/// Builds the decisions a sheet needs.
class CodeMapper {
  /// Words a legend uses to mean the doctor was away.
  static const _leaveWords = {
    'leave', 'sick', 'vacation', 'annual', 'holiday', 'absence', 'absent',
    'off', 'unpaid', 'maternity', 'paternity', 'study',
    'إجازة', 'اجازة', 'مرضي', 'مرضية', 'غياب', 'مغادرة', 'راحة',
  };

  /// Words a legend uses to mean a day off rather than leave.
  static const _offWords = {'off', 'day off', 'rest', 'weekend', 'راحة', 'أوف'};

  /// Proposes a decision for every text the table body uses.
  ///
  /// The department's own codes decide themselves: the sheet and the department
  /// wrote the same token, which is agreement, not a guess. Everything else
  /// waits for a person, and says why.
  static CodeMap propose({
    required SheetGrid grid,
    required FoundTable table,
    required DepartmentConfig config,
  }) {
    final legend = legendOf(grid, table);
    final byCode = <String, ShiftCode>{
      for (final s in config.shiftCodes) s.code.trim().toLowerCase(): s,
    };
    final out = <CodeDecision>[];
    for (final entry in table.bodyTextCounts.entries) {
      final text = entry.key;
      final key = text.trim().toLowerCase();
      final known = byCode[key];
      if (known != null) {
        out.add(CodeDecision(
          text: text,
          cells: entry.value,
          kind: CodeKind.shift,
          code: known.code,
          reasonKey: 'codeKnown',
        ));
        continue;
      }
      final definition = legend[key];
      if (definition != null) {
        final suggested = _suggestFrom(definition);
        out.add(CodeDecision(
          text: text,
          cells: entry.value,
          definition: definition,
          reasonKey: 'codeFromLegend',
          suggested: suggested,
        ));
        continue;
      }
      out.add(CodeDecision(
        text: text,
        cells: entry.value,
        reasonKey: 'codeUnknown',
      ));
    }
    return CodeMap(out);
  }

  /// The sheet's own legend: the tokens it defines, and what it says each one
  /// means. Read from outside the table body only, so a code in a cell is never
  /// mistaken for a definition.
  static Map<String, String> legendOf(SheetGrid grid, FoundTable table) {
    final out = <String, String>{};
    // Below the table only. The rows above it are the title block and the day
    // headers, and reading those as definitions invents a meaning for a code
    // out of a weekday name - which is the guess this refuses to make.
    for (var row = table.endDoctorRow; row < grid.rowCount; row++) {
      for (var col = 0; col < grid.colCount; col++) {
        final text = grid.textAt(row, col).trim();
        if (text.isEmpty) continue;
        // "S = Sick leave", "S: sick leave", "S - sick leave".
        final split = RegExp(r'^(.{1,20}?)\s*(?:=|:|\u2013|\u2014|-(?!\d))\s*(.+)$')
            .firstMatch(text);
        if (split != null) {
          final token = split.group(1)!.trim();
          final meaning = split.group(2)!.trim();
          if (_isLegendToken(token) && meaning.length > 1) {
            out[token.toLowerCase()] = meaning;
            continue;
          }
        }
        // A token in one cell and its meaning in the next: "S" | "Sick leave".
        if (!_isToken(text)) continue;
        final next = grid.textAt(row, col + 1).trim();
        if (next.isEmpty || next.length < 3) continue;
        if (!_hasWord(next)) continue;
        if (int.tryParse(next) != null) continue;
        out.putIfAbsent(text.toLowerCase(), () => next);
      }
    }
    return out;
  }

  /// A legend entry written with a separator names its token on the left, and
  /// the token may be a phrase: "ANNUAL LEAVE: annual leave". A phrase of three
  /// words is still a token; a sentence is not.
  static bool _isLegendToken(String token) {
    final t = token.trim();
    if (t.isEmpty || t.length > 20) return false;
    if (t.split(RegExp(r'\s+')).length > 3) return false;
    if (int.tryParse(t) != null) return false;
    return _hasWord(t);
  }

  /// A legend token is short and carries no sentence: "S", "N*", "D1".
  static bool _isToken(String text) {
    final t = text.trim();
    if (t.isEmpty || t.length > 4) return false;
    if (t.split(RegExp(r'\s+')).length > 1) return false;
    if (int.tryParse(t) != null) return false;
    return true;
  }

  static bool _hasWord(String text) =>
      text.runes.any((r) =>
          (r >= 65 && r <= 90) ||
          (r >= 97 && r <= 122) ||
          (r >= 0x0600 && r <= 0x06FF));

  static CodeKind? _suggestFrom(String definition) {
    final d = definition.toLowerCase();
    final words = d.split(RegExp(r'[^a-z\u0600-\u06FF]+'));
    if (words.any(_offWords.contains)) return CodeKind.dayOff;
    if (words.any(_leaveWords.contains)) return CodeKind.leave;
    return null;
  }
}
