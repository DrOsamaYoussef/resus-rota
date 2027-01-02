import '../model/model.dart';
// The covered row prints the screen's own count rather than a second one: one
// definition, so the paper and the screen cannot drift apart.
import '../ui/coverage.dart';

/// Every word that appears in an export file comes from here, so the file is
/// written in the language the app is in. The engine and the exporter hold no
/// user-facing sentence of their own.
class ExportLabels {
  final String date;
  final String day;
  final String post;
  final String doctor;
  final String shifts;
  final String number;
  final String difference;
  final String totals;
  final String open;
  final String page;
  final String of;
  final String rota;
  final String no;
  final String days;
  final String legend;
  final String contact;
  final String onLeave;
  final String from;
  final String to;
  final String type;
  final String chiefSign;
  final String directorSign;

  /// The row under the grid that carries how many doctors are on a shift each
  /// day. One label and a count per day, and nothing else: the sheet he signs
  /// carries no sentences.
  final String onDuty;

  /// The row under [onDuty] that carries the month's own core coverage: how
  /// many of the day's core posts hold a doctor, against how many the day asks
  /// for, and the same pair for the month. It prints the numbers the screen's
  /// CORE row prints, from the same count, so the paper and the screen cannot
  /// disagree. A bare number would not say whether a day is covered: 4/4 does,
  /// and 3/4 says the day is one short.
  final String covered;

  /// The one line under the sheet's title that carries the month's cover: how
  /// many posts a day the department asks for, and how many of the month's core
  /// shifts hold a doctor. It was a row in the grid until 2 January 2027; the
  /// grid's bottom row now counts doctors, the same as the screen, and the
  /// cover moved up here rather than leaving the paper without it.
  /// `{per}`, `{filled}` and `{needed}` are filled in.
  final String coverLine;

  /// A code that carries no hours prints this instead of a time window: a
  /// 00:00 to 00:00 range on the sheet reads as a shift that starts and ends
  /// at midnight, which is the opposite of what the code means.
  final String noHours;

  /// Rule 60: the name printed above each signature line, in the department's
  /// own words. An empty name prints nothing rather than an empty line.
  final String chiefSignName;
  final String directorSignName;

  /// The month names and the weekday short names, Monday first, because
  /// DateTime.weekday is. Lists and not a function so the label set stays const
  /// and so the caller can hand in the app's own language without the exporter
  /// importing the string table.
  final List<String> months;
  final List<String> weekdays;

  /// Whether the sheet reads right to left. It is the document's direction and
  /// not one block's: the day columns, the totals column and the two signature
  /// boxes all follow it.
  final bool rtl;

  const ExportLabels({
    this.date = 'Date',
    this.day = 'Day',
    this.post = 'Post',
    this.doctor = 'Doctor',
    this.shifts = 'Shifts',
    this.number = 'Number',
    this.difference = 'Difference',
    this.totals = 'Totals',
    this.open = 'open',
    this.page = 'page',
    this.of = 'of',
    this.rota = 'DUTY ROTA FOR',
    this.no = 'No.',
    this.days = 'Days',
    this.legend = 'LEGEND:',
    this.contact = 'Contact info',
    this.onLeave = 'Doctors on leave',
    this.from = 'From',
    this.to = 'To',
    this.type = 'Type',
    this.chiefSign = 'Chief, A & E Dept',
    this.onDuty = 'On duty',
    this.covered = 'Covered',
    this.coverLine =
        'cover {per} a day · {filled} of {needed} core shifts placed',
    this.noHours = 'no hours',
    this.directorSign = 'Director, Medical Administration',
    this.chiefSignName = '',
    this.directorSignName = '',
    this.months = _monthsEn,
    this.weekdays = _weekdaysEn,
    this.rtl = false,
  });
}

/// The words a sheet falls back to when the caller supplies none. They are the
/// English sheet, which is what every export printed before the language rule
/// of 23 December 2026; a caller that has the app's language passes its own.
const List<String> _monthsEn = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];
const List<String> _weekdaysEn = [
  'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'
];

/// One printed page: the doctors whose rows it carries.
class _SheetPage {
  final int first;
  final int count;
  const _SheetPage(this.first, this.count);
}

/// Writes the month to a file a department can print or open in a spreadsheet.
///
/// The printed sheet follows the department's own sheet, measured from it: the
/// doctors are the rows and the days are the columns, one code per cell, with a
/// single shifts column at the right end of the grid, and the legend, the
/// doctors on leave, the contact block and the two signature lines below it.
class Exporter {
  static String csv(DepartmentConfig config, MonthSchedule schedule,
      {ExportLabels labels = const ExportLabels()}) {
    final codes = config.shiftCodes.map((s) => s.code).toList();
    final b = StringBuffer();
    b.writeln('${labels.date},${labels.day},'
        '${codes.map((c) => '${labels.post} $c').join(',')}');
    final dates = schedule.orderedDates;
    for (final key in dates) {
      final date = parseDateKey(key);
      final slots = schedule.days[key]!;
      final cells = <String>[];
      for (final code in codes) {
        final holders = slots
            .where((s) => s.code == code && s.doctorId != null)
            .map((s) => _doctorName(config, s.doctorId!))
            .toList();
        cells.add(_csvCell(holders.isEmpty ? '' : holders.join(' / ')));
      }
      b.writeln('$key,${date.weekday},${cells.join(',')}');
    }
    // One table, one shape. The per-doctor totals are their own file: two
    // tables with different column counts in one sheet open ragged in every
    // spreadsheet there is.
    return b.toString();
  }

  /// The doctors' own table, as its own file: name, what he worked, the number
  /// he was given and the difference. Four columns, every row, nothing else.
  static String csvSummary(DepartmentConfig config, MonthSchedule schedule,
      {ExportLabels labels = const ExportLabels()}) {
    final b = StringBuffer()
      ..writeln(
          '${labels.doctor},${labels.shifts},${labels.number},${labels.difference}');
    final counts = schedule.countByDoctor();
    for (final doctor in config.doctors) {
      final n = counts[doctor.id] ?? 0;
      // The month's own number, not the department's: a doctor whose contract
      // covers part of the month was built to the part, and a sheet that prints
      // the flat number beside his shifts says he is short when he is not.
      final number = schedule.terms.numberFor(doctor.id) ?? doctor.targetShifts;
      b.writeln('${_csvCell(doctor.name)},$n,$number,${n - number}');
    }
    return b.toString();
  }

  /// Rule 50: the paper size is the department's setting (S30), A4 by default.
  /// The page is laid out landscape because a month is wider than it is tall.
  static const List<String> paperSizes = ['A4', 'A3', 'Letter', 'Legal'];

  /// Doctor rows a page holds at each paper size, at the fixed type sizes the
  /// department's own sheet uses. Nothing here shrinks the type: when the rows
  /// run out of room the sheet goes on to another page that repeats the header
  /// block and the column headings.
  ///
  /// A4 landscape is the one size that has been measured, by rendering this
  /// page in a browser: with the blocks below the grid and the signatures on
  /// it, thirteen doctor rows fit and fourteen do not. The other sizes are
  /// scaled from that and have not been rendered, so they are estimates and
  /// say so here rather than passing for measurements.
  static int doctorsPerPage(String paperSize) {
    switch (paperSize) {
      case 'A3':
        return 32;
      case 'Letter':
        return 18;
      case 'Legal':
        return 23;
      default:
        // Measured at A4 landscape by rendering this page in a browser, not
        // assumed: with the two-column contact block and an atomic signature
        // block, thirteen doctors fit on one page and fourteen do not. The
        // number is deliberately conservative - a second page for a department
        // that would have fitted is an annoyance, an orphan page carrying a
        // bare signature is a defect. .github/workflows/print-fit.yml measures
        // it again on a real toolchain and the table it prints is what should
        // raise this number, not a guess.
        return 13;
    }
  }

  /// The type sizes of the sheet, in the department's own sheet's sizes. They
  /// are constants of the export, never a function of the doctor count.
  static const String codeSize = '10pt';
  static const String nameSize = '8pt';
  static const String weekdaySize = '9pt';
  static const String dateSize = '12pt';
  static const String titleSize = '12pt';
  static const String gridRowHeight = '6.7mm';
  static const String titleRowHeight = '5.6mm';

  /// Every type size the sheet uses, in one place, so a test can assert the set
  /// does not change between a small department and a large one.
  /// Distinct sizes only: the title shares the date size.
  static const List<String> typeSizes = [
    codeSize,
    nameSize,
    weekdaySize,
    dateSize,
  ];

  static List<_SheetPage> paginate(
      DepartmentConfig config, MonthSchedule schedule, String paperSize) {
    final perPage = doctorsPerPage(paperSize);
    final pages = <_SheetPage>[];
    final total = config.doctors.length;
    if (total == 0) return const [_SheetPage(0, 0)];
    for (var i = 0; i < total; i += perPage) {
      final n = i + perPage < total ? perPage : total - i;
      pages.add(_SheetPage(i, n));
    }
    return pages;
  }

  /// How many pages this month prints on at the department's paper size. The
  /// app says this before anything is printed.
  static int pageCount(DepartmentConfig config, MonthSchedule schedule,
          {String paperSize = 'A4'}) =>
      paginate(config, schedule, paperSize).length;

  /// Whether the month's totals add up: the doctors' numbers against the posts
  /// the month actually has to fill. A sheet that prints a difference of -11
  /// next to every name is worse than no sheet, so the export refuses to print
  /// a month that does not reconcile and says which side is short.
  static List<String> reconcile(
      DepartmentConfig config, MonthSchedule schedule) {
    final problems = <String>[];
    // The same number the sheet prints and the month was built with, so the
    // reconciliation and the columns cannot disagree.
    final demand = config.doctors.fold<int>(
        0, (s, d) => s + (schedule.terms.numberFor(d.id) ?? d.targetShifts));
    final posts = schedule.days.values.fold<int>(0, (s, day) => s + day.length);
    if (config.doctors.isEmpty) {
      problems.add('no doctors');
    }
    if (posts == 0) {
      problems.add('no posts in the month');
    }
    if (demand != posts) {
      problems.add('numbers ${demand} against posts $posts');
    }
    final counts = schedule.countByDoctor();
    for (final doctor in config.doctors) {
      final n = counts[doctor.id] ?? 0;
      final number = schedule.terms.numberFor(doctor.id) ?? doctor.targetShifts;
      if (n > number) {
        problems.add('${doctor.name} over number $n/$number');
      }
    }
    return problems;
  }

  /// The five fills a department's codes print in, in code order. Chosen so the
  /// greys step by about 25 - no two codes land within 20 of each other, so a
  /// photocopy still tells them apart - and so black text stays legible on
  /// every one of them (contrast 6.4 or better against black).
  static const List<String> codeFills = [
    '#FFF2CC', // 242
    '#CDE8CF', // 221
    '#A9C9E8', // 195
    '#DE8FA3', // 169
    '#8E86C4', // 143
  ];

  /// Grey value of a fill, by the same weights a greyscale conversion uses.
  static int greyOf(String hex) {
    final v = int.parse(hex.substring(1), radix: 16);
    final r = (v >> 16) & 0xFF, g = (v >> 8) & 0xFF, b = v & 0xFF;
    return ((0.299 * r) + (0.587 * g) + (0.114 * b)).round();
  }

  /// Black or white text on a fill, decided by the fill's own luminance rather
  /// than by hand.
  static String inkOn(String hex) => greyOf(hex) >= 128 ? '#000000' : '#FFFFFF';

  /// The ink a code's letter prints in, in the same spirit as [codeFills]: the
  /// paper's own fixed colours, so a sheet prints the same whatever palette the
  /// app is wearing and a black-and-white copy still reads by the letter. The
  /// rule is the app's own codeColour, in the same order: no hours, then night,
  /// then a morning start.
  static const String inkMorning = '#B45309';
  static const String inkEvening = '#0E8A8A';
  static const String inkNight = '#123A5E';
  static const String inkNoHours = '#5A6774';

  static String codeInk(DepartmentConfig config, ShiftCode shift) {
    if (shift.noHours) return inkNoHours;
    if (config.isNightShift(shift.code)) return inkNight;
    if (shift.startMin < 12 * 60) return inkMorning;
    return inkEvening;
  }

  static String html(DepartmentConfig config, MonthSchedule schedule,
      {String title = 'Resus-Rota',
      String paperSize = 'A4',
      String? summaryLine,
      ExportLabels labels = const ExportLabels()}) {
    final dates = schedule.orderedDates;
    final pages = paginate(config, schedule, paperSize);
    final counts = schedule.countByDoctor();
    final b = StringBuffer();
    // The direction is the document's, set once here: an Arabic sheet lays its
    // day columns out from the right and the two signatures swap sides with it.
    b.writeln('<!doctype html><html dir="${labels.rtl ? 'rtl' : 'ltr'}" '
        'lang="${labels.rtl ? 'ar' : 'en'}"><head><meta charset="utf-8">');
    b.writeln('<title>$title - ${_esc(config.name)}</title>');
    b.writeln('<style>');
    b.writeln('@page { size: $paperSize landscape; margin: 5mm; }');
    b.writeln('body { font-family: "Times New Roman", Times, serif; '
        'color: #000; margin: 0; }');
    b.writeln('.page { page-break-after: always; }');
    b.writeln('.page:last-child { page-break-after: auto; }');
    b.writeln('.head { text-align: center; }');
    b.writeln('.logo { height: 14mm; }');
    b.writeln('.logo img { height: 14mm; }');
    b.writeln('.logo-left { text-align: start; }');
    b.writeln('.logo-center { text-align: center; }');
    b.writeln('.logo-right { text-align: end; }');
    b.writeln('.head div { height: $titleRowHeight; font-size: $titleSize; '
        'line-height: $titleRowHeight; }');
    b.writeln('.head .l2, .head .l3 { font-weight: 700; }');
    // The cover line under the title: one line, quieter than the title, so the
    // sheet still reads as a rota and not as a report about one.
    b.writeln('.head .l4 { font-size: 9pt; color: #444; }');
    b.writeln('table { border-collapse: collapse; width: 100%; }');
    b.writeln('.grid th, .grid td { border: 1px solid #000; text-align: center; '
        'height: $gridRowHeight; padding: 0 1mm; }');
    b.writeln('.grid th.wd { font-size: $weekdaySize; font-weight: 400; }');
    b.writeln('.grid th.dt { font-size: $dateSize; font-weight: 400; }');
    b.writeln('.grid td.code { font-size: $codeSize; font-weight: 700; }');
    // A leave range prints as one merged cell and stays white even where a
    // weekend column runs under it.
    b.writeln('.grid td.lv { background: #fff; }');
    // The on-duty row closes each page's grid with the same heavy rule the
    // table uses between its own blocks.
    b.writeln('.grid tr.od td { font-size: $codeSize; font-weight: 700; '
        'border-top: 2px solid #000; }');
    b.writeln('.grid tr.od td.lbl { font-size: $weekdaySize; '
        'font-weight: 700; text-align: center; }');
    // The legend's code letter carries the code's own colour.
    b.writeln('.blocks .ink { font-weight: 700; font-size: $codeSize; }');
    b.writeln('.grid td.no { font-size: $codeSize; }');
    b.writeln('.grid td.name { font-size: $nameSize; font-weight: 700; '
        'text-align: start; white-space: nowrap; }');
    b.writeln('.grid th.no, .grid th.days { font-size: $weekdaySize; }');
    // The weekend tint is part of the measured sheet, so it has to reach the
    // paper: browsers drop background colours from a print job unless the sheet
    // asks for them by name.
    b.writeln('html, body { -webkit-print-color-adjust: exact; '
        'print-color-adjust: exact; }');
    b.writeln('.grid .wk { background: #EDEDED; }');
    // A printer that drops the tint anyway, or a photocopy, still has to show
    // where the weekend starts: a heavier top rule on the weekend's own header
    // cells, which survives greyscale because it is a line, not a colour.
    b.writeln('.grid th.wk { border-top: 2px solid #000; }');
    b.writeln('.grid th.tot, .grid td.tot { font-size: $codeSize; '
        'font-weight: 700; border-left: 2px solid #000; }');
    b.writeln('tr { page-break-inside: avoid; }');
    b.writeln('.blocks { margin-top: 3mm; font-size: $titleSize; '
        'display: flex; gap: 6mm; align-items: flex-start; }');
    b.writeln('.blocks h3 { font-size: $titleSize; margin: 0 0 1mm; '
        'font-weight: 400; }');
    b.writeln('.blocks table { width: auto; }');
    b.writeln('.blocks td, .blocks th { border: 1px solid #000; '
        'font-size: $weekdaySize; padding: 0 2mm; height: $titleRowHeight; '
        'text-align: start; }');
    b.writeln('.contact-cols { display: flex; gap: 4mm; align-items: '
        'flex-start; }');
    // The contact block takes the room between the legend and the leave table,
    // so the leave table prints at the far end of the sheet.
    b.writeln('.blocks .contact-block { flex: 1; }');
    // A signature block that splits across a fold prints a name on one page and
    // its title on the next, which is worse than a second page.
    b.writeln('.sign { margin-top: 6mm; display: flex; justify-content: '
        'space-between; font-size: $titleSize; page-break-inside: avoid; '
        'break-inside: avoid; }');
    b.writeln('.sign .sig { width: 45%; text-align: center; }');
    b.writeln('.sign .line { border-top: 1px solid #000; margin-bottom: 1mm; '
        'height: 6mm; }');
    b.writeln('.sign .sig-name { font-weight: 700; }');
    b.writeln('.foot { font-size: 8pt; color: #444; text-align: end; '
        'margin-top: 2mm; }');
    b.writeln('</style></head><body>');

    final core = CoreCoverage.of(config, schedule);
    for (var p = 0; p < pages.length; p++) {
      final page = pages[p];
      b.writeln('<div class="page">');
      // The header block travels with every page.
      b.writeln('<div class="head">');
      final logo = config.logoDataUri;
      if (logo != null && logo.isNotEmpty) {
        b.writeln('<div class="logo logo-${config.logoPosition}">'
            '<img class="logo" src="$logo" alt=""></div>');
      }
      b.writeln('<div class="l1">${_esc(config.hospital)}</div>');
      b.writeln('<div class="l2">${_esc(config.name)}</div>');
      b.writeln('<div class="l3">${labels.rota} '
          '${labels.months[schedule.month - 1].toUpperCase()} '
          '${schedule.year}</div>');
      // The cover, in one line under the title: the paper keeps it, and it is
      // no longer a row that competes with the doctors on duty.
      b.writeln('<div class="l4">${_esc(_coverLine(labels, core))}</div>');
      b.writeln('</div>');
      b.writeln('<table class="grid"><thead>');
      // The second column carries doctor names. It was headed with the days
      // label, so the sheet said "Days" over a column of names; the doctor
      // label is the one that says what the column holds, in either language.
      b.writeln('<tr><th class="no" rowspan="2">${labels.no}</th>'
          '<th class="days" rowspan="2">${labels.doctor}</th>');
      for (final key in dates) {
        final date = parseDateKey(key);
        final wk = config.weekendDays.contains(date.weekday) ? ' wk' : '';
        b.write('<th class="wd$wk">${labels.weekdays[date.weekday - 1]}</th>');
      }
      b.writeln('<th class="tot" rowspan="2">${labels.shifts}</th>');
      b.writeln('</tr><tr>');
      for (final key in dates) {
        final date = parseDateKey(key);
        final wk = config.weekendDays.contains(date.weekday) ? ' wk' : '';
        b.write('<th class="dt$wk">${date.day}</th>');
      }
      b.writeln('</tr></thead><tbody>');
      for (var i = page.first; i < page.first + page.count; i++) {
        final doctor = config.doctors[i];
        b.write('<tr><td class="no">${i + 1}</td>'
            '<td class="name">${_esc(doctor.name)}</td>');
        // A leave range prints as one merged cell over the days it covers, so
        // the row reads as a block instead of a run of empty cells. A weekend
        // day inside the range is part of the block and keeps no tint.
        var d = 0;
        while (d < dates.length) {
          final key = dates[d];
          if (_onLeave(doctor, key)) {
            var span = 1;
            while (d + span < dates.length &&
                _onLeave(doctor, dates[d + span])) {
              span++;
            }
            b.write('<td class="code lv" colspan="$span"></td>');
            d += span;
            continue;
          }
          final date = parseDateKey(key);
          final wk = config.weekendDays.contains(date.weekday) ? ' wk' : '';
          final code = _codeOn(schedule, key, doctor.id);
          // The letter carries the shift's colour and the cell stays white, so
          // the sheet prints on a plain printer and photocopies without losing
          // the code. The weekend tint is the only fill left on the grid.
          final ink = _inkFor(config, code);
          final style = ink == null ? '' : ' style="color:$ink"';
          b.write('<td class="code$wk"$style>${_esc(code)}</td>');
          d++;
        }
        b.write('<td class="tot">${counts[doctor.id] ?? 0}</td></tr>');
        b.writeln();
      }
      // The on-duty row closes every page's grid: how many doctors are on a
      // shift each day, every code together. It is written after the last
      // doctor of the page, so a month that runs to a second page carries the
      // count of that page's own days and not the whole month's.
      b.write('<tr class="od"><td class="lbl" colspan="2">'
          '${_esc(labels.onDuty)}</td>');
      for (final key in dates) {
        final date = parseDateKey(key);
        final cls =
            config.weekendDays.contains(date.weekday) ? ' class="wk"' : '';
        b.write('<td$cls>${_onDutyCount(config, schedule, key)}</td>');
      }
      // The last cell of the row is the shifts placed on this page, which is
      // what the screen's own bottom row puts there.
      b.writeln('<td class="tot">${_shiftsOn(schedule, dates)}</td></tr>');
      // Rule 50, at his restatement of 2 January 2027: the cover is the one
      // line in the header now. The grid's rows are the doctors and the doctors
      // on duty, and no row of the sheet counts posts.
      b.writeln('</tbody>');
      b.writeln('</table>');

      // The blocks below the grid are part of the official document, so they
      // close the sheet on its last page.
      if (p == pages.length - 1) {
        // The sheet's blocks, in the order he set: the legend first, then the
        // contact numbers, then the doctors on leave at the far end.
        b.writeln('<div class="blocks">');
        b.writeln('<div><h3>${labels.legend}</h3>');
        for (final shift in config.shiftCodes) {
          // The code's own letter carries its colour on the same white ground
          // as the grid, so the legend maps a code to a colour without a swatch.
          // The window prints as the clock reads it, and a code that carries no
          // hours says so instead of printing 00:00 to 00:00.
          final window = shift.noHours ? labels.noHours : shift.timeRange;
          b.writeln('<div><span class="ink" style="color:'
              '${codeInk(config, shift)}">${_esc(shift.code)}</span> '
              '${_esc(window)}'
              '${shift.label.isEmpty ? '' : ' ${_esc(shift.label)}'}</div>');
        }
        b.writeln('</div>');
        final contacts = [
          for (final doctor in config.doctors)
            if (doctor.phone.isNotEmpty) doctor,
        ];
        if (contacts.isNotEmpty) {
          // Rule 50's one page: the contact block is the tallest thing under the
          // grid, and a department's own sheet lays it out in two columns rather
          // than one - ten doctors as five and five. Halving its height is what
          // keeps a department of a dozen on one page.
          final half = (contacts.length + 1) ~/ 2;
          final columns = [
            contacts.take(half).toList(),
            contacts.skip(half).toList(),
          ];
          // One heading over both columns: the block is one block, and a
          // heading repeated over each column reads as two.
          b.writeln('<div class="contact-block"><h3>${labels.contact}</h3>');
          b.writeln('<div class="contact-cols">');
          for (final column in columns) {
            if (column.isEmpty) continue;
            b.writeln('<table>');
            for (final doctor in column) {
              b.writeln('<tr><td>${_esc(doctor.name)}</td>'
                  '<td>${_esc(doctor.phone)}</td></tr>');
            }
            b.writeln('</table>');
          }
          b.writeln('</div></div>');
        }
        // A block with nothing in it is left off the sheet entirely: a sheet
        // the chief signs must not carry a heading over an empty table.
        final leave = _leaveRanges(config, schedule);
        if (leave.isNotEmpty) {
          // His order for the columns: the name, the type, then the range.
          b.writeln('<div><h3>${labels.onLeave}</h3>');
          b.writeln('<table><tr><th>${labels.doctor}</th>'
              '<th>${labels.type}</th><th>${labels.from}</th>'
              '<th>${labels.to}</th></tr>');
          for (final row in leave) {
            b.writeln('<tr><td>${_esc(row.$1)}</td><td>${_esc(row.$4)}</td>'
                '<td>${row.$2}</td><td>${row.$3}</td></tr>');
          }
          b.writeln('</table></div>');
        }
        b.writeln('</div>');
        // Each signature is the department's own: a rule, then the name, then
        // the title, as his own sheet prints them. A name the department has
        // not filled prints nothing rather than an empty line.
        final chiefName = labels.chiefSignName.trim();
        final directorName = labels.directorSignName.trim();
        final chiefNameHtml =
            chiefName.isEmpty ? '' : '<div class="sig-name">${_esc(chiefName)}</div>';
        final directorNameHtml = directorName.isEmpty
            ? ''
            : '<div class="sig-name">${_esc(directorName)}</div>';
        b.writeln('<div class="sign">');
        b.writeln('<div class="sig"><div class="line"></div>$chiefNameHtml'
            '<div>${_esc(labels.chiefSign)}</div></div>');
        b.writeln('<div class="sig"><div class="line"></div>$directorNameHtml'
            '<div>${_esc(labels.directorSign)}</div></div>');
        b.writeln('</div>');
      }
      // His own sheet carries no page number, and a one-page month does not
      // need one: printing "page 1 of 1" on a sheet that ran to two is a wrong
      // number on a document. The counter appears only when the app itself has
      // more than one page.
      if (pages.length > 1) {
        b.writeln('<div class="foot">${labels.page} ${p + 1} ${labels.of} '
            '${pages.length}</div>');
      }
      b.writeln('</div>');
    }
    b.writeln('</body></html>');
    return b.toString();
  }

  /// The single code a doctor holds on a date, or an empty cell. One code per
  /// cell is the department's sheet; a second shift on the same day is marked so
  /// it cannot pass as a single one.
  static String _codeOn(MonthSchedule schedule, String key, String doctorId) {
    final mine = schedule.days[key]!
        .where((s) => s.doctorId == doctorId)
        .map((s) => s.code)
        .toList();
    if (mine.isEmpty) return '';
    if (mine.length == 1) return mine.first;
    return mine.join(' ');
  }

  /// The colour a printed cell's code is drawn in, or null for an empty cell.
  static String? _inkFor(DepartmentConfig config, String code) {
    if (code.isEmpty) return null;
    final shift = config.shiftByCode(code.split(' ').first);
    return shift == null ? null : codeInk(config, shift);
  }

  /// Whether the doctor is on a stated leave range on this date.
  static bool _onLeave(Doctor doctor, String key) =>
      doctor.leave.any((range) => range.dates.contains(key));

  /// How many doctors are on a shift on this date, every code together. A code
  /// that carries no hours is not a shift, so a doctor holding it is not on
  /// duty: the count is the doctors, not the cells.
  /// The month's cover as one line: how many posts a day the department asks
  /// for, and how many of the month's core shifts hold a doctor.
  static String _coverLine(ExportLabels labels, CoreCoverage core) {
    var low = 0;
    var high = 0;
    for (final day in core.days) {
      if (day.needed < low || low == 0) low = day.needed;
      if (day.needed > high) high = day.needed;
    }
    final per = low == high ? '$low' : '$low-$high';
    return labels.coverLine
        .replaceAll('{per}', per)
        .replaceAll('{filled}', '${core.filled}')
        .replaceAll('{needed}', '${core.needed}');
  }

  /// Every shift on this page that has a doctor in it.
  static int _shiftsOn(MonthSchedule schedule, List<String> dates) {
    var n = 0;
    for (final key in dates) {
      for (final slot in schedule.days[key] ?? const <Slot>[]) {
        if (slot.doctorId != null) n++;
      }
    }
    return n;
  }

  static int _onDutyCount(
      DepartmentConfig config, MonthSchedule schedule, String key) {
    final ids = <String>{};
    for (final slot in schedule.days[key]!) {
      final id = slot.doctorId;
      if (id == null) continue;
      final shift = config.shiftByCode(slot.code);
      if (shift != null && shift.noHours) continue;
      ids.add(id);
    }
    return ids.length;
  }

  /// Consecutive unavailable days for a doctor, as from/to ranges inside the
  /// month, for the doctors-on-leave block.
  static List<(String, String, String, String)> _leaveRanges(
      DepartmentConfig config, MonthSchedule schedule) {
    final rows = <(String, String, String, String)>[];
    final dates = schedule.orderedDates;
    for (final doctor in config.doctors) {
      // A stated leave range prints as it was stated, with its type.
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
      for (final key in dates) {
        if (leave.contains(key)) {
          start ??= key;
          prev = key;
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

  static String fileStem(DepartmentConfig config, MonthSchedule schedule) {
    final dept = config.name.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-');
    return 'resus-rota-${dept.toLowerCase()}-${schedule.year}-'
        '${schedule.month.toString().padLeft(2, '0')}';
  }

  static String _csvCell(String v) =>
      v.contains(',') || v.contains('"') ? '"${v.replaceAll('"', '""')}"' : v;

  static String _doctorName(DepartmentConfig c, String id) =>
      c.doctorById(id)?.name ?? id;

  static String _esc(String v) =>
      v.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

}
