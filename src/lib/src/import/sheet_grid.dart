/// One worksheet as a grid of cells, addressed by row and column.
///
/// This is deliberately dumb: it resolves what a cell says and what colour it is
/// painted, and it knows which cells were merged, because a merged date header
/// is how a fortnight-per-column sheet says "these two days are one column".
/// Finding the table inside the grid is a separate job (see grid_finder.dart),
/// so that the reading and the guessing stay apart.
library;

/// One cell.
class GridCell {
  /// 0-based row and column. Row 0 is the first row of the sheet.
  final int row;
  final int col;

  /// What the cell says, resolved: a shared string, an inline string, a number,
  /// or a date serial as its stored text. Never trimmed or interpreted.
  final String text;

  /// The fill behind it as `RRGGBB`, or null when it has none.
  final String? fill;

  /// How many columns this cell was merged across, 1 when it was not merged.
  final int mergedCols;

  /// How many rows it was merged down, 1 when it was not merged.
  final int mergedRows;

  const GridCell({
    required this.row,
    required this.col,
    required this.text,
    this.fill,
    this.mergedCols = 1,
    this.mergedRows = 1,
  });

  bool get isBlank => text.trim().isEmpty;
  bool get isMerged => mergedCols > 1 || mergedRows > 1;

  @override
  String toString() =>
      '[$row,$col] "$text"${fill == null ? '' : ' fill $fill'}';
}

/// A worksheet as cells, with the extent it actually uses.
class SheetGrid {
  final int rowCount;
  final int colCount;
  final Map<int, GridCell> _cells;

  SheetGrid._(this.rowCount, this.colCount, this._cells);

  /// A grid built from cells that are already resolved. The reader uses it to
  /// hand over what it parsed, and a test uses it to lay out a sheet without
  /// building a workbook first.
  factory SheetGrid.fromCells(Iterable<GridCell> cells) {
    final map = <int, GridCell>{};
    var maxRow = 0;
    var maxCol = 0;
    for (final c in cells) {
      map[_key(c.row, c.col)] = c;
      if (c.row > maxRow) maxRow = c.row;
      if (c.col > maxCol) maxCol = c.col;
    }
    return SheetGrid._(maxRow + 1, maxCol + 1, map);
  }

  static int _key(int row, int col) => row * 100000 + col;

  GridCell? at(int row, int col) => _cells[_key(row, col)];

  String textAt(int row, int col) => at(row, col)?.text ?? '';

  String? fillAt(int row, int col) => at(row, col)?.fill;

  /// Every cell that carries something, in reading order.
  List<GridCell> get filled {
    final out = _cells.values.where((c) => !c.isBlank).toList()
      ..sort((a, b) => a.row != b.row ? a.row - b.row : a.col - b.col);
    return out;
  }

  /// A column's letter for a 0-based index: 0 -> A, 25 -> Z, 26 -> AA.
  static String columnLetter(int col) {
    var n = col;
    final buf = StringBuffer();
    while (true) {
      buf.write(String.fromCharCode(65 + (n % 26)));
      n = n ~/ 26 - 1;
      if (n < 0) break;
    }
    return String.fromCharCodes(buf.toString().codeUnits.reversed);
  }

  /// A 0-based column index for a letter reference: A -> 0, AA -> 26.
  static int columnIndex(String letters) {
    var n = 0;
    for (final unit in letters.toUpperCase().codeUnits) {
      if (unit < 65 || unit > 90) continue;
      n = n * 26 + (unit - 64);
    }
    return n - 1;
  }

  /// Reads one worksheet part.
  static SheetGrid parse(
    String xml, {
    required List<String> sharedStrings,
    required List<String?> fillByStyle,
    Set<int> dateStyles = const {},
    bool date1904 = false,
  }) {
    final cells = <int, GridCell>{};
    var maxRow = 0;
    var maxCol = 0;

    for (final rowMatch
        in RegExp(r'<row\b[^>]*?(?<!/)>(.*?)</row>', dotAll: true)
            .allMatches(xml)) {
      for (final cellMatch
          in RegExp(r'<c\b([^>]*?)(?:/>|>(.*?)</c>)', dotAll: true)
              .allMatches(rowMatch.group(1)!)) {
        final attrs = cellMatch.group(1) ?? '';
        final body = cellMatch.group(2) ?? '';
        final ref = RegExp(r'r="([A-Z]+)(\d+)"').firstMatch(attrs);
        if (ref == null) continue;
        final col = columnIndex(ref.group(1)!);
        final row = int.parse(ref.group(2)!) - 1;
        final styleIndex = int.tryParse(
            RegExp(r's="(\d+)"').firstMatch(attrs)?.group(1) ?? '');
        final fill = styleIndex != null &&
                styleIndex >= 0 &&
                styleIndex < fillByStyle.length
            ? fillByStyle[styleIndex]
            : null;
        var text = _cellText(attrs, body, sharedStrings);
        if (dateStyles.contains(styleIndex)) {
          final serial = double.tryParse(text);
          if (serial != null &&
              serial.isFinite &&
              serial >= 0 &&
              serial < 3000000) {
            final epoch = date1904
                ? DateTime.utc(1904)
                : (serial < 60
                    ? DateTime.utc(1899, 12, 31)
                    : DateTime.utc(1899, 12, 30));
            if (date1904 || serial.floor() != 60) {
              text = epoch
                  .add(Duration(days: serial.floor()))
                  .toIso8601String()
                  .split('T')
                  .first;
            }
          }
        }
        if (text.isEmpty && fill == null) continue;
        cells[_key(row, col)] =
            GridCell(row: row, col: col, text: text, fill: fill);
        if (row > maxRow) maxRow = row;
        if (col > maxCol) maxCol = col;
      }
    }

    // Merged ranges: the anchor keeps its text and knows how far it spreads, so
    // a header merged across two days still says which days it covers.
    for (final m in RegExp(r'<mergeCell ref="([A-Z]+)(\d+):([A-Z]+)(\d+)"')
        .allMatches(xml)) {
      final c1 = columnIndex(m.group(1)!);
      final r1 = int.parse(m.group(2)!) - 1;
      final c2 = columnIndex(m.group(3)!);
      final r2 = int.parse(m.group(4)!) - 1;
      final anchor = cells[_key(r1, c1)];
      cells[_key(r1, c1)] = GridCell(
        row: r1,
        col: c1,
        text: anchor?.text ?? '',
        fill: anchor?.fill,
        mergedCols: (c2 - c1) + 1,
        mergedRows: (r2 - r1) + 1,
      );
      if (r2 > maxRow) maxRow = r2;
      if (c2 > maxCol) maxCol = c2;
    }

    return SheetGrid._(maxRow + 1, maxCol + 1, cells);
  }

  /// Only genuine ISO dates; DateTime.tryParse normalizes invalid days.
  static DateTime? dateHeader(String raw) {
    final m =
        RegExp(r'^(\d{4})-(\d{2})-(\d{2})(?:T.*)?$').firstMatch(raw.trim());
    if (m == null) return null;
    final values = [for (var i = 1; i <= 3; i++) int.parse(m.group(i)!)];
    final d = DateTime.utc(values[0], values[1], values[2]);
    return d.year == values[0] && d.month == values[1] && d.day == values[2]
        ? d
        : null;
  }

  static String _cellText(
      String attrs, String body, List<String> sharedStrings) {
    final type = RegExp(r't="([^"]*)"').firstMatch(attrs)?.group(1);
    switch (type) {
      case 's':
        final v = RegExp(r'<v>(\d+)</v>').firstMatch(body)?.group(1);
        final i = v == null ? null : int.tryParse(v);
        return i != null && i >= 0 && i < sharedStrings.length
            ? sharedStrings[i]
            : '';
      case 'inlineStr':
        final buf = StringBuffer();
        for (final m
            in RegExp(r'<t[^>]*>(.*?)</t>', dotAll: true).allMatches(body)) {
          buf.write(_unescape(m.group(1)!));
        }
        return buf.toString();
      case 'str':
        final v =
            RegExp(r'<v>(.*?)</v>', dotAll: true).firstMatch(body)?.group(1);
        return v == null ? '' : _unescape(v);
      default:
        final v =
            RegExp(r'<v>(.*?)</v>', dotAll: true).firstMatch(body)?.group(1);
        if (v == null) {
          final t = RegExp(r'<t[^>]*>(.*?)</t>', dotAll: true)
              .firstMatch(body)
              ?.group(1);
          return t == null ? '' : _unescape(t);
        }
        return _unescape(v);
    }
  }

  static String _unescape(String s) => s
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&');
}
