/// Which tabs of a workbook describe the month being imported.
///
/// The tab is chosen by name, and a file can carry two tabs that both claim
/// January - `JANUARY` and `JANURARY`, which is one letter apart and reads as
/// the same month to anyone glancing at it. Picking the first was silent: the
/// import read the wrong sheet and built a month from it. This decides how many
/// tabs match, so the screen can stop and ask instead of choosing.
library;

/// The month's name in both of the app's languages, and the short form a tab
/// often carries.
const Map<int, List<String>> _monthNames = {
  1: ['january', 'jan', 'يناير', 'كانون الثاني'],
  2: ['february', 'feb', 'فبراير', 'شباط'],
  3: ['march', 'mar', 'مارس', 'آذار'],
  4: ['april', 'apr', 'أبريل', 'ابريل', 'نيسان'],
  5: ['may', 'مايو', 'أيار'],
  6: ['june', 'jun', 'يونيو', 'حزيران'],
  7: ['july', 'jul', 'يوليو', 'تموز'],
  8: ['august', 'aug', 'أغسطس', 'اغسطس', 'آب'],
  9: ['september', 'sep', 'sept', 'سبتمبر', 'أيلول'],
  10: ['october', 'oct', 'أكتوبر', 'تشرين الأول'],
  11: ['november', 'nov', 'نوفمبر', 'تشرين الثاني'],
  12: ['december', 'dec', 'ديسمبر', 'كانون الأول'],
};

/// The tabs whose name is this month, allowing for one wrong letter.
///
/// A tab that merely contains the month elsewhere is not a match on its own:
/// "ROTA JANUARY 2027" matches because a word of it is the month, and
/// "JANURARY 2027" matches because it is one letter from it. Two tabs that both
/// match are the case this exists for.
List<int> sheetsMatchingMonth(List<String> names, int month) {
  final wanted = _monthNames[month] ?? const <String>[];
  final out = <int>[];
  for (var i = 0; i < names.length; i++) {
    for (final word in _words(names[i])) {
      if (_isMonth(word, wanted)) {
        out.add(i);
        break;
      }
    }
  }
  return out;
}

/// The words of a tab name, folded: "JANURARY 2027 (draft)" -> janurary, 2027,
/// draft. A year or a bracket is not the month.
Iterable<String> _words(String name) => name
    .toLowerCase()
    .split(RegExp(r'[^a-z\u0600-\u06FF0-9]+'))
    .where((word) => word.isNotEmpty)
    .where((word) => int.tryParse(word) == null);

bool _isMonth(String word, List<String> wanted) {
  for (final name in wanted) {
    if (word == name) return true;
    // A short form written into a longer word: "JAN26".
    if (name.length >= 3 && word.startsWith(name)) return true;
    if (name.length >= 3 && word.length >= 3 && _distance(word, name) <= 1) {
      return true;
    }
  }
  return false;
}

/// Levenshtein distance, one edit apart is a misspelling of the same month.
int _distance(String a, String b) {
  if ((a.length - b.length).abs() > 1) return 2;
  var previous = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final current = <int>[i];
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      final deletion = previous[j] + 1;
      final insertion = current[j - 1] + 1;
      final change = previous[j - 1] + cost;
      var best = deletion < insertion ? deletion : insertion;
      if (change < best) best = change;
      current.add(best);
    }
    previous = current;
  }
  return previous[b.length];
}

/// Full calendar period from a tab or header. A bare month or year is not
/// enough: the same file can contain January from several different years.
Set<DateTime> sheetPeriods(String text) {
  final result = <DateTime>{};
  final normalized = String.fromCharCodes(
      text.runes.map((c) => c >= 0x660 && c <= 0x669 ? c - 0x660 + 48 : c));
  final years = RegExp(r'\b(?:19|20)\d{2}\b')
      .allMatches(normalized)
      .map((m) => int.parse(m.group(0)!))
      .toSet();
  if (years.length == 1) {
    for (final entry in _monthNames.entries) {
      if (_words(normalized).any((word) => entry.value.contains(word))) {
        result.add(DateTime.utc(years.single, entry.key));
      }
    }
  }
  for (final m in RegExp(r'\b((?:19|20)\d{2})[-_/](0?[1-9]|1[0-2])\b')
      .allMatches(normalized)) {
    result.add(DateTime.utc(int.parse(m.group(1)!), int.parse(m.group(2)!)));
  }
  return result;
}
