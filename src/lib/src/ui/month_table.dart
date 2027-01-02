import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../model/model.dart';
import 'coverage.dart';
import 'widgets.dart';
import 'clock.dart';

/// The month's own table: doctors down the side, days across, the code each
/// doctor works in the cell, the totals column at the far side and the CORE row
/// as the last row of the table itself.
///
/// One widget draws it for Month, for Rota's Grid and for Rota's Week, so those
/// three cannot drift apart: the same row height, the same columns, the same
/// marks. Rota adds nothing to it and Month adds nothing to it.
/// The core codes a short day is missing, written so a reader can split them
/// back into codes. `missing.join()` with no separator ran `A`, `B` and `C`
/// together into `ABC`, which is one word and not three codes; the middle dot
/// keeps each code its own letter in a column nine pixels wide.
String _codesText(Iterable<String> codes) => codes.join('\u00B7');

class MonthTable extends StatefulWidget {
  final MonthSchedule schedule;
  final DepartmentConfig? config;
  final List<DateTime> dates;

  /// How tall the rows may grow before they scroll inside the table.
  ///
  /// v1.12: null means two thirds of the page (main, 22 Dec 21:38 - "the
  /// grid's 470 px cap becomes two thirds of the page rather than a
  /// constant"). A constant is a number that fits the phone it was measured
  /// on and nothing else; a share of the page fits every screen and keeps the
  /// grid in proportion to what the reader actually holds.
  final double? maxBodyHeight;

  /// The day the table opens on: a tap on the seven-day strip on Today lands
  /// on that column, not on the first of the month. Null means no day was
  /// asked for.
  final DateTime? focusDay;

  /// The clock, injected for the same reason TodayScreen takes one: "open on
  /// today" is a rule, and a rule that reads the machine clock cannot be tested
  /// on any day but this one.
  final DateTime? now;

  /// A tap on a cell that holds a shift, handing back the doctor and the day so
  /// the month can be changed by hand. His decision of 21 December 2026, on the
  /// record: «الرئيس يعدّل بإيده وياخذ تحذير». Null on a screen that only reads
  /// the month, and an empty cell is never a door: it holds no shift to change.
  final void Function(String doctorId, String dateKey)? onEditCell;

  /// A shift dragged from one cell onto another, handing back the two cells as
  /// `date#doctorId`. His order of 29 December 2026 00:47 - a shift moves by
  /// drag, not by week arrows. Null on a screen that only reads the month.
  final void Function(String from, String to)? onSwapCells;

  /// A tap on a doctor's name, opening this month's number for him: the days or
  /// shifts he carries here, which the build pro-rates against the month. Null
  /// on a screen that only reads the month.
  final void Function(String doctorId)? onEditNumber;

  const MonthTable({
    super.key,
    required this.schedule,
    this.config,
    required this.dates,
    this.maxBodyHeight,
    this.focusDay,
    this.now,
    this.onEditCell,
    this.onSwapCells,
    this.onEditNumber,
  });

  @override
  State<MonthTable> createState() => _MonthTableState();
}

class _MonthTableState extends State<MonthTable> {
  /// The day cell is a square and it comes in exactly two sizes. On a folded
  /// phone it is 27, because seven whole days have to fit beside the name and
  /// total columns; anywhere wider it is 34. It is never stretched to fill the
  /// width and never shrunk below 27 to avoid a sideways drag: the width
  /// decides HOW MANY days are shown, the cell decides how big a day is.
  ///
  /// His rule, 22 December 2026: "حجم الخلايا ثابت والمساحة لو زادة عدد
  /// الخلايا المعروضة يزيد" - the cell is fixed and more width means more
  /// columns. And "والجدول بيتحرك بالسحب" - the grid drags.
  static const double cellOpen = 34;
  static const double cellFolded = 27;
  static const double nameMax = 104;

  /// The name column when the table has room for it. At 673 the folded width
  /// wrapped "Dr Layla Haddad" onto two lines while 380 pixels sat empty beside
  /// it; the wide table gives the name the width the wide table has.
  static const double nameOpen = 208;
  static const double nameMin = 72;
  static const double totalOpen = 56;
  static const double totalFolded = 54;

  /// The three measurements this table draws with, decided once per layout by
  /// [_measure] from the width the table is actually given. They are fields
  /// rather than constants because the width decides them, and every place in
  /// this file that used to read the constants reads these instead.
  double cell = cellOpen;
  double nameWidth = nameMax;
  double totalWidth = totalOpen;
  double get _rowH => cell;
  double get _headH => cell;
  double get _coreH => cell;

  final ScrollController _body = ScrollController();
  final ScrollController _head = ScrollController();
  final ScrollController _core = ScrollController();

  /// Seven whole days are the floor. When 34-pixel cells cannot fit seven
  /// beside the name and total columns the cell drops to 27 and the name column
  /// gives up what it must, down to [nameMin]; below that the seven days drag
  /// sideways at 27 rather than shrink into unreadable cells.
  void _measure(double available) {
    if (!available.isFinite) {
      cell = cellOpen;
      nameWidth = nameOpen;
      totalWidth = totalOpen;
      return;
    }
    if (available >= 7 * cellOpen + nameOpen + totalOpen) {
      cell = cellOpen;
      nameWidth = nameOpen;
      totalWidth = totalOpen;
      return;
    }
    cell = cellFolded;
    totalWidth = totalFolded;
    final room = available - 7 * cellFolded - totalFolded;
    nameWidth = room < nameMin ? nameMin : (room > nameMax ? nameMax : room);
  }

  bool _snapping = false;

  /// A drag ends on a whole day column, never halfway through one. The offset
  /// is taken to the nearest multiple of the cell, and the end of the month is
  /// left flush: the last resting place puts the final day against the total
  /// column instead of a half column past it.
  /// Brings the day the reader asked for into view: the column's own offset,
  /// clamped to what the table can scroll.
  /// Returns true once the day asked for is where the table can put it: the
  /// column is inside the visible window, or the table has no more room to
  /// give. False means the table was laid out with less room than it will
  /// have, and the reveal has to run again on the next frame - which is what
  /// happened at 390 inside the Month page's list: the first frame knew a
  /// viewport of a few pixels, so the clamp put the table at the start of the
  /// month and the reader saw 4 December after pressing 28.
  bool _revealFocusDay() {
    // No day asked for is the normal path now: Today's month card is a link,
    // and the link carries no day. Opening on the first of the month while the
    // reader is standing in the middle of it is a month that has to be scrolled
    // before it can be read. Nothing is marked in this case - the mark is for a
    // day that was asked for.
    final day = widget.focusDay ?? _todayInShownMonth();
    if (day == null || !_body.hasClients) return true;
    final index = widget.dates.indexWhere((d) =>
        d.year == day.year && d.month == day.month && d.day == day.day);
    if (index < 0) return true;
    final position = _body.position;
    final max = position.maxScrollExtent;
    var target = index * cell;
    if (target > max) target = max;
    if (target < position.minScrollExtent) target = position.minScrollExtent;
    if ((target - position.pixels).abs() >= 0.5) _body.jumpTo(target);
    // The column starts at index * cell in the content; it is visible when
    // that left edge is inside [offset, offset + viewport]. While the table
    // still has less room than it is about to have, the edge is not yet in
    // view and the reveal runs again.
    final left = index * cell;
    return left >= position.pixels - 0.5 &&
        left <= position.pixels + position.viewportDimension;
  }

  /// Reveals the day asked for as soon as the body can be scrolled, and gives
  /// up trying only once it has been revealed.
  bool _revealDone = false;

  int _revealTries = 0;

  void _scheduleReveal() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _revealDone) return;
      if (_body.hasClients && _body.position.hasContentDimensions) {
        // Sixty frames is a second of layout: far more than a list needs to
        // give its child a viewport, and few enough that a table which can
        // never fit the column stops asking.
        if (_revealFocusDay() || _revealTries++ > 60) {
          _revealDone = true;
          return;
        }
      }
      _scheduleReveal();
    });
  }

  @override
  void didUpdateWidget(covariant MonthTable old) {
    super.didUpdateWidget(old);
    // A new day asked for, or a different month under the same table, is a new
    // reveal: the column that was in view says nothing about the one wanted.
    final dayChanged = old.focusDay != widget.focusDay;
    final monthChanged = old.dates.length != widget.dates.length ||
        (old.dates.isNotEmpty &&
            widget.dates.isNotEmpty &&
            old.dates.first != widget.dates.first);
    if (dayChanged || monthChanged) {
      _revealDone = false;
      _scheduleReveal();
    }
  }

  /// Today, when today is one of the columns this table draws; otherwise null,
  /// and the table stays where it opened.
  DateTime? _todayInShownMonth() {
    final now = widget.now ?? appNow();
    final shown = widget.dates.any((d) =>
        d.year == now.year && d.month == now.month && d.day == now.day);
    return shown ? DateTime(now.year, now.month, now.day) : null;
  }

  void _snapToDay() {
    if (!_body.hasClients || _snapping) return;
    final position = _body.position;
    final max = position.maxScrollExtent;
    var target = (_body.offset / cell).roundToDouble() * cell;
    if (target > max) target = max;
    if (target < position.minScrollExtent) target = position.minScrollExtent;
    if ((target - _body.offset).abs() < 0.5) return;
    _snapping = true;
    _body
        .animateTo(target,
            duration: const Duration(milliseconds: 160), curve: Curves.easeOut)
        .whenComplete(() => _snapping = false);
  }

  @override
  void initState() {
    super.initState();
    _body.addListener(_follow);
    // The day the reader asked for is revealed once the table has a size to
    // scroll in. One frame is not always enough: on a phone the first frame
    // can run before the body has clients, and the reveal then returned
    // without scrolling - which is how 28 December opened a December that
    // started at the 4th. The attempt is repeated until the body can be
    // scrolled, then it stops.
    _scheduleReveal();
  }

  @override
  void dispose() {
    _body.removeListener(_follow);
    _body.dispose();
    _head.dispose();
    _core.dispose();
    super.dispose();
  }

  /// The header and the CORE row are the same columns as the body: they follow
  /// it rather than scrolling on their own, so a day column never sits under
  /// the wrong header.
  void _follow() {
    final offset = _body.offset;
    for (final c in [_head, _core]) {
      if (!c.hasClients) continue;
      if ((c.offset - offset).abs() < 0.5) continue;
      final max = c.position.maxScrollExtent;
      c.jumpTo(offset > max ? max : offset);
    }
  }

  List<Doctor> _doctors() {
    final config = widget.config;
    final out = <Doctor>[];
    if (config != null) {
      for (final d in config.doctors) {
        out.add(d);
      }
    }
    // A doctor the month still holds who has left the department: an approved
    // month is a record, so his row is drawn and named rather than counted
    // away.
    for (final entry in widget.schedule.departedNames.entries) {
      if (out.any((d) => d.id == entry.key)) continue;
      out.add(Doctor(id: entry.key, name: entry.value, targetShifts: 0));
    }
    if (out.isEmpty) {
      final seen = <String>{};
      for (final slots in widget.schedule.days.values) {
        for (final s in slots) {
          final id = s.doctorId;
          if (id == null || !seen.add(id)) continue;
          out.add(Doctor(id: id, name: id, targetShifts: 0));
        }
      }
    }
    return out;
  }

  String? _codeFor(Doctor doctor, DateTime date) {
    final slots = widget.schedule.days[dateKey(date)] ?? const <Slot>[];
    final codes = <String>[
      for (final s in slots)
        if (s.doctorId == doctor.id) s.code
    ];
    if (codes.isEmpty) return null;
    return codes.join(' ');
  }

  int _numberFor(Doctor doctor) =>
      widget.schedule.terms.numberFor(doctor.id) ?? doctor.targetShifts;

  bool _weekend(DateTime date) =>
      widget.config?.weekendDays.contains(date.weekday) ?? false;

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final doctors = _doctors();
    final core = CoreCoverage.of(widget.config, widget.schedule);
    final worked = widget.schedule.countByDoctor();

    final cap = widget.maxBodyHeight ?? MediaQuery.sizeOf(context).height * 2 / 3;

    // The width the table is given decides the cell size and, through it, how
    // many day columns a screen holds. Measured here rather than read from
    // MediaQuery: the table is one card on a page, not the whole screen, and
    // the fold changes the width without changing the device.
    return LayoutBuilder(builder: (context, constraints) {
      // The fixed TOTAL column sits at the right edge of the table and, at 390,
      // its figures ran into the last pixel of the screen. The padding is taken
      // out of the width the cells are measured against, so the column keeps
      // its room and nothing overflows.
      const endPad = 12.0;
      _measure(constraints.maxWidth - endPad);
      final bodyHeight = (doctors.length * _rowH).clamp(_rowH, cap);
      return Padding(
      padding: const EdgeInsetsDirectional.only(end: endPad),
      child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: _headH,
          child: Row(
            children: [
              Container(
                width: nameWidth,
                alignment: AlignmentDirectional.centerStart,
                padding: const EdgeInsetsDirectional.only(start: 6),
                decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: p.border))),
                child: Text(l.t('rotaDoctorHeader').toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: 10,
                        letterSpacing: 0.6,
                        fontWeight: FontWeight.w700,
                        color: p.muted)),
              ),
              Expanded(
                child: SingleChildScrollView(
                  controller: _head,
                  scrollDirection: Axis.horizontal,
                  physics: const NeverScrollableScrollPhysics(),
                  child: Row(children: [
                    for (final date in widget.dates)
                      _dayHeader(context, date, core.forDate(date)),
                  ]),
                ),
              ),
              Container(
                width: totalWidth,
                height: _headH,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    border: BorderDirectional(
                        bottom: BorderSide(color: p.border),
                        start: BorderSide(color: p.border))),
                child: Text(l.t('rotaTotal'),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: 10,
                        letterSpacing: 0.6,
                        fontWeight: FontWeight.w700,
                        color: p.muted)),
              ),
            ],
          ),
        ),
        SizedBox(
          height: bodyHeight,
          child: SingleChildScrollView(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  children: [
                    for (final doctor in doctors) _nameCell(context, doctor),
                  ],
                ),
                Expanded(
                  child: NotificationListener<ScrollEndNotification>(
                    onNotification: (_) {
                      _snapToDay();
                      return false;
                    },
                    child: SingleChildScrollView(
                    // Named so a check can say which of the three sideways
                    // scroll views it means: the header and the CORE row
                    // follow this one and carry their own controllers.
                    key: const ValueKey('month-body'),
                    controller: _body,
                    scrollDirection: Axis.horizontal,
                    child: Column(
                      children: [
                        for (final doctor in doctors)
                          Row(
                            children: [
                              for (final date in widget.dates)
                                _codeCell(context, doctor, date),
                            ],
                          ),
                      ],
                    ),
                  ),
                  ),
                ),
                Column(
                  children: [
                    for (final doctor in doctors) _totalCell(context, doctor, worked),
                  ],
                ),
              ],
            ),
          ),
        ),
        SizedBox(
          height: _coreH,
          child: Row(
            children: [
              Container(
                width: nameWidth,
                alignment: AlignmentDirectional.centerStart,
                padding: const EdgeInsetsDirectional.only(start: 6),
                decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: p.border))),
                child: Text(l.t('onDuty'),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: 11,
                        letterSpacing: 0.8,
                        fontWeight: FontWeight.w700,
                        color: p.muted)),
              ),
              Expanded(
                child: SingleChildScrollView(
                  controller: _core,
                  scrollDirection: Axis.horizontal,
                  physics: const NeverScrollableScrollPhysics(),
                  child: Row(children: [
                    for (final date in widget.dates)
                      _coreCell(context, date, core.forDate(date)),
                  ]),
                ),
              ),
              Container(
                width: totalWidth,
                height: _coreH,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    border: BorderDirectional(
                        top: BorderSide(color: p.border),
                        start: BorderSide(color: p.border))),
                child: Text(l.digits('$_shiftsPlaced'),
                    key: const Key('bottom-total'),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: core.daysShort > 0 ? p.warning : p.muted)),
              ),
            ],
          ),
        ),
      ],
      ),
      );
    });
  }

  Widget _dayHeader(
      BuildContext context, DateTime date, DayCoreCoverage? day) {
    final p = paletteOf(context);
    final l = L10n.of(context);
    final weekend = _weekend(date);
    // v1.12 (main, 22 Dec 21:38): the day a core code is missing says so in the
    // HEADER, not only in the CORE row under the grid and in the card below it.
    // A reader scanning the calendar reads the header row; a short day that only
    // marks itself two rows down is a day that looks covered from the top.
    final short = day?.isShort ?? false;
    final mark = short ? _codesText(day!.missing) : null;
    // The day the reader came for, marked in the head: the strip on Today
    // names a day, and the month must say which column that is.
    final focused = widget.focusDay != null &&
        widget.focusDay!.year == date.year &&
        widget.focusDay!.month == date.month &&
        widget.focusDay!.day == date.day;
    return Container(
      // The day the reader asked for is marked, and the mark is a thing a test
      // can look for by name. Counting colours proves a mark is there; only a
      // key proves one is not.
      key: focused ? const ValueKey('focused-day-head') : null,
      width: cell,
      height: _headH,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: focused
            ? p.primary.withValues(alpha: 0.14)
            : (weekend ? p.surfaceAlt : null),
        border: BorderDirectional(
            bottom: BorderSide(color: p.border),
            start: BorderSide(color: p.border)),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // The cell is as tall as the column is wide (_headH => cell), so the
          // two lines must fit a fixed box. A wider font used to spill 4px out
          // of the bottom; Positioned.fill gives the box tight constraints and
          // the pair scales into it instead. Measured by the tests that now
          // fail on any overflow instead of swallowing it.
          Positioned.fill(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(l.digits('${date.day}'),
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: focused ? p.primary : (short ? p.warning : null))),
          Text(l.weekdayShort(date.weekday).toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.clip,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(fontSize: 9, color: p.muted)),
        ],
      ),
            ),
          ),
          if (short)
            PositionedDirectional(
              top: 2,
              end: 2,
              child: Tooltip(
                message: mark ?? '',
                child: Container(
                  width: 5,
                  height: 5,
                  decoration:
                      BoxDecoration(color: p.warning, shape: BoxShape.circle),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// "Dr Layla Haddad" -> "Layla Haddad". The title is dropped only where the
  /// column is too narrow to carry it beside a whole name.
  static String _withoutTitle(String name) {
    const titles = ['Dr.', 'Dr', 'Prof.', 'Prof', 'د.', 'د'];
    for (final t in titles) {
      if (name.toLowerCase().startsWith(t.toLowerCase())) {
        final rest = name.substring(t.length).trim();
        if (rest.isNotEmpty) return rest;
      }
    }
    return name;
  }

  Widget _nameCell(BuildContext context, Doctor doctor) {
    final p = paletteOf(context);
    final l = L10n.of(context);
    // Rule 72: a doctor whose contract ended says so, in words, beside his
    // name. Without it the row reads as a doctor with nothing on those days,
    // which is the failure the rule exists to prevent - a month that looks
    // like it lost cover rather than like a doctor left.
    final left = doctor.leftDate;
    // This month's own number, when the head set one: a part-time contract is
    // the days he works here, not a full month's quota - his rule, and the build
    // pro-rates by it. An empty field is no number, and the row is as it was.
    final monthNumber = widget.schedule.terms.numberFor(doctor.id);
    final box = Container(
      width: nameWidth,
      height: _rowH,
      alignment: AlignmentDirectional.centerStart,
      padding: const EdgeInsetsDirectional.only(start: 6),
      decoration: BoxDecoration(
          border: Border(
              bottom: BorderSide(color: p.border.withValues(alpha: 0.6)))),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // A name that runs out of room wraps to a second line instead of
          // being cut: two doctors whose names start alike were one row apart
          // and the row showed "Dr Layla Haddad..." and "Dr Layla Haddou...",
          // which is a name nobody can tell from another. The row is as tall as
          // a day cell, and two short lines fit inside it.
          Text(
              () {
                // At the folded width the name column is 104 and a cell is 27:
                // two lines do not fit, and letting some rows wrap and others
                // not left the table with tall and short rows alternating, so
                // the eye could not follow a line across. One line for every
                // row, and the title goes at this width to buy the characters
                // that keep the name itself whole.
                final full = displayName(doctor.name);
                final shown = nameWidth <= nameMax ? _withoutTitle(full) : full;
                return monthNumber == null
                    ? shown
                    : '$shown \u00b7 ${l.digits('$monthNumber')}';
              }(),
              maxLines: (left == null || left.isEmpty) && nameWidth > nameMax ? 2 : 1,
              softWrap: true,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(fontSize: 11.5, height: 1.12)),
          if (left != null && left.isNotEmpty)
            Text(l.t('leftOn').replaceAll('{date}', l.dateKeyLabel(left)),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(fontSize: 9, color: p.muted)),
        ],
      ),
    );
    final edit = widget.onEditNumber;
    if (edit == null) return box;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => edit(doctor.id),
      child: box,
    );
  }

  // The day a contract ended is read through the app's one rule for digits and
  // dates (item 50). It used to be its own formatter with English month
  // abbreviations, so an Arabic row said "left 5 Jan" while the rest of the
  // screen was in Arabic.

  Widget _codeCell(BuildContext context, Doctor doctor, DateTime date) {
    final p = paletteOf(context);
    final weekend = _weekend(date);
    final code = _codeFor(doctor, date);
    final shift = code == null ? null : widget.config?.shiftByCode(code);
    // Rule 72: after his last day the row is one band, not a series of empty
    // cells. Filled and unbroken, the eye reads a single event - he left -
    // where nineteen hairline boxes read as nineteen missing shifts.
    final left = doctor.leftDate;
    if (left != null &&
        left.isNotEmpty &&
        widget.schedule.orderedDates.contains(left) &&
        date.isAfter(DateTime.parse(left))) {
      return Container(
        width: cell,
        height: _rowH,
        decoration: BoxDecoration(
          color: p.surfaceAlt,
          border: Border(
              bottom: BorderSide(color: p.border.withValues(alpha: 0.6))),
        ),
      );
    }
    // A leave day is drawn where the doctor's row meets the day, so it reads
    // without a legend. It is a quiet tint of the ink with one small mark in the
    // cell, never the warning colour: a leave is a fact, not a fault. The mark
    // is there because shading alone fails on a phone in daylight. A day that
    // carries both a leave and a code keeps the code on top of the tint, so the
    // assignment is not hidden - rule 25 names it on the check.
    final onLeave = doctor.unavailableDates.contains(dateKey(date));
    final box = Container(
      width: cell,
      height: _rowH,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: onLeave
            ? p.muted.withValues(alpha: 0.12)
            : (weekend ? p.surfaceAlt : null),
        border: BorderDirectional(
            bottom: BorderSide(color: p.border.withValues(alpha: 0.6)),
            start: BorderSide(color: p.border.withValues(alpha: 0.6))),
      ),
      child: code != null
          ? Text(code,
              maxLines: 1,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: codeColour(context, shift, widget.config)))
          : onLeave
              ? Icon(Icons.beach_access, size: 12, color: p.muted)
              : const SizedBox.shrink(),
    );
    // Every cell is the door to the app's own editor, the empty one too. The
    // empty cell used to stay inert on the reading that "adding one is another
    // operation" - but there was no other operation, so a day the generator
    // left empty could only be filled by importing a sheet. Measured on the
    // published build of 28 December 2026 (`498f385`) at 17:09: a tap on an
    // empty cell opened nothing, a tap on a filled one opened the editor.
    final edit = widget.onEditCell;
    final swap = widget.onSwapCells;
    final key = dateKey(date);

    // Rule 4 of his decision of 29 December 2026: an approved month's grid
    // learns that a cell was changed by hand. The audit trail the store already
    // keeps for every manual edit is the record - nothing new is stored, and the
    // mark survives a reload because the trail does.
    final edited = widget.schedule.state == MonthState.approved &&
        widget.schedule.audit
            .any((e) => e.date == key && e.toDoctorId == doctor.id);
    Widget cellBox = box;
    if (edited) {
      cellBox = Stack(
        children: [
          box,
          PositionedDirectional(
            top: 0,
            end: 0,
            child: SizedBox(
              width: 8,
              height: 8,
              child: CustomPaint(painter: _EditedMark(p.warning)),
            ),
          ),
        ],
      );
      // A node of its own, with the cell's own words folded into the label: a
      // plain Semantics around a Text merges with the Text's own label, so the
      // reader heard two fragments and a finder looking for the sentence found
      // nothing. Measured on the build lane's run of 29 December 2026: the two
      // mark tests found 0 nodes labelled "B, edited" / "C, edited".
      cellBox = Semantics(
        container: true,
        excludeSemantics: true,
        label: '${code ?? ''}, ${L10n.of(context).t('edited')}',
        child: cellBox,
      );
    }

    if (swap != null && code != null) {
      final mine = '$key#${doctor.id}';
      // The cell as it is drawn, held in its own name: the DragTarget's builder
      // runs after cellBox has been reassigned, so a closure that read cellBox
      // would build the DragTarget inside itself and never reach the bottom of
      // the tree. Measured on the build of 29 December 2026: six tests fell with
      // a stack overflow building DragTarget at this line.
      final cellAsDrawn = cellBox;
      cellBox = DragTarget<String>(
        onWillAcceptWithDetails: (details) => details.data != mine,
        onAcceptWithDetails: (details) => swap(details.data, mine),
        builder: (context, candidate, rejected) => DecoratedBox(
          decoration: BoxDecoration(
            border: candidate.isEmpty
                ? null
                : Border.all(color: p.accent, width: 1.5),
          ),
          child: LongPressDraggable<String>(
            data: mine,
            feedback: Material(
              color: Colors.transparent,
              child: Container(
                width: 44,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: p.surface,
                  border: Border.all(color: p.accent),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(code!,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: p.text)),
              ),
            ),
            childWhenDragging: Opacity(opacity: 0.35, child: cellAsDrawn),
            child: cellAsDrawn,
          ),
        ),
      );
    }

    if (edit == null) return cellBox;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => edit(doctor.id, key),
      child: cellBox,
    );
  }

  Widget _totalCell(
      BuildContext context, Doctor doctor, Map<String, int> counts) {
    final p = paletteOf(context);
    final l = L10n.of(context);
    final worked = counts[doctor.id] ?? 0;
    final number = _numberFor(doctor);
    final off = number > 0 && worked != number;
    return Container(
      width: totalWidth,
      height: _rowH,
      alignment: Alignment.center,
      decoration: BoxDecoration(
          border: BorderDirectional(
              bottom: BorderSide(color: p.border.withValues(alpha: 0.6)),
              start: BorderSide(color: p.border))),
      // The design draws one thing in this cell: the doctor's count against his
      // number, and red only when he is off it. The signed difference went out -
      // "0 / 28 -28" is three numbers with no word saying what they mean, and the
      // screen is not a place for a reader to decode arithmetic.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(l.digits('$worked/$number'),
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: off ? p.warning : p.text)),
      ),
    );
  }

  /// The doctors standing on one day, once each. A doctor who holds two slots
  /// on the same day is still one doctor on duty.
  int _doctorsOn(String key) {
    final ids = <String>{};
    for (final slot in widget.schedule.days[key] ?? const <Slot>[]) {
      final id = slot.doctorId;
      if (id == null) continue;
      // A code that carries no hours is not a shift a doctor stands: the same
      // rule the printed sheet counts by, so the screen and the paper agree.
      final shift = widget.config?.shiftByCode(slot.code);
      if (shift != null && shift.noHours) continue;
      ids.add(id);
    }
    return ids.length;
  }

  /// Every shift in the month that has a doctor in it.
  int get _shiftsPlaced {
    var n = 0;
    for (final slots in widget.schedule.days.values) {
      for (final slot in slots) {
        if (slot.doctorId != null) n++;
      }
    }
    return n;
  }

  /// v1.13 (main, 2 Jan): the bottom row is about people, not posts. It counts
  /// the doctors standing on the day, once each; the last cell counts every
  /// shift in the month. The cover's own 3/3 moved to the "This month" panel,
  /// and a day short of a core code still says so in its HEADER.
  Widget _coreCell(
      BuildContext context, DateTime date, DayCoreCoverage? day) {
    final p = paletteOf(context);
    final l = L10n.of(context);
    if (day == null) {
      return Container(
        width: cell,
        height: _coreH,
        decoration: BoxDecoration(
            border: BorderDirectional(
                top: BorderSide(color: p.border),
                start: BorderSide(color: p.border.withValues(alpha: 0.6)))),
      );
    }
    final on = _doctorsOn(day.key);
    final colour = day.isShort ? p.warning : p.text;
    return Container(
      width: cell,
      height: _coreH,
      decoration: BoxDecoration(
          border: BorderDirectional(
              top: BorderSide(color: p.border),
              start: BorderSide(color: p.border.withValues(alpha: 0.6)))),
      child: Center(
        child: Text(l.digits('$on'),
            key: Key('bottom-day-${day.key}'),
            style: TextStyle(
                fontFamily: 'Tajawal',
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: colour)),
      ),
    );
  }
}

/// The colour a code is drawn in, everywhere: the same mark in the table, the
/// day list and the code view. It follows the shift the department described -
/// its clock times and whether it carries hours - never a code's letter.
Color codeColour(
    BuildContext context, ShiftCode? code, DepartmentConfig? config) {
  final p = paletteOf(context);
  if (code == null) return p.text;
  if (code.noHours) return p.muted;
  if (config?.isNightShift(code.code) ?? false) return p.primary;
  if (code.startMin < 12 * 60) return const Color(0xFFB45309);
  return p.accent;
}

/// The card under the month's table: the month's own numbers, counted per code
/// exactly as the table's CORE row counts them, and naming the rule it counts
/// against.
class MonthSummaryCard extends StatefulWidget {
  final MonthSchedule schedule;
  final DepartmentConfig? config;
  const MonthSummaryCard({super.key, required this.schedule, this.config});

  @override
  State<MonthSummaryCard> createState() => _MonthSummaryCardState();
}

class _MonthSummaryCardState extends State<MonthSummaryCard> {
  /// The card is three blocks deep and sits under the grid, so a head reading
  /// the month scrolls past it every time. It opens closed-open by itself: it
  /// starts open, and the chevron folds it to the one line that says how short
  /// the month is. A chevron that does nothing is the fault he named on 27
  /// December; the card had none at all, so the toggle is new, not repaired.
  bool _expanded = true;

  @override
  Widget build(BuildContext context) {
    final schedule = widget.schedule;
    final config = widget.config;
    final l = L10n.of(context);
    final p = paletteOf(context);
    final core = CoreCoverage.of(config, schedule);
    final doctors = config?.doctors ?? const <Doctor>[];
    final worked = schedule.countByDoctor();
    final under = <String>[];
    final over = <String>[];
    final exact = <String>[];
    for (final d in doctors) {
      final number = schedule.terms.numberFor(d.id) ?? d.targetShifts;
      final mine = worked[d.id] ?? 0;
      if (number <= 0) continue;
      if (mine < number) {
        under.add('${displayName(d.name)} $mine/$number');
      } else if (mine > number) {
        over.add('${displayName(d.name)} $mine/$number');
      } else {
        exact.add(displayName(d.name));
      }
    }
    final shortByCode = [
      for (final code in core.codes)
        if (core.daysShortOf(code) > 0) '$code ${core.daysShortOf(code)}'
    ].join(', ');
    // The card speaks the head's language: the cover he set, per day - not the
    // code list the engine counted against.
    final coverPerDay = (core.needed / (schedule.orderedDates.isEmpty ? 1 : schedule.orderedDates.length)).round();
    final rule = l.t('rotaCoreRule').replaceAll('{n}', l.digits('$coverPerDay'));
    final filledLine = l
        .t('rotaCoreFilledLine')
        .replaceAll('{filled}', l.digits('${core.filled}'))
        .replaceAll('{needed}', l.digits('${core.needed}'));

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(l.t('rotaThisMonth'),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontSize: 11,
                          letterSpacing: 1,
                          fontWeight: FontWeight.w700,
                          color: p.muted)),
                ),
                Flexible(
                  child: Text(rule,
                      textAlign: TextAlign.end,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: p.muted)),
                ),
                IconButton(
                  key: const Key('month-card-toggle'),
                  tooltip: _expanded
                      ? l.t('monthCardCollapse')
                      : l.t('monthCardExpand'),
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                      _expanded ? Icons.expand_less : Icons.expand_more,
                      size: 20,
                      color: p.muted),
                  onPressed: () => setState(() => _expanded = !_expanded),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _big(context, l.digits('${core.daysShort}'),
                core.daysShort == 1 ? l.t('rotaDayShortOne') : l.t('rotaDaysShort'),
                core.daysShort > 0 ? p.warning : p.text),
            const SizedBox(height: 4),
            Text(
                shortByCode.isEmpty
                    ? filledLine
                    : '$filledLine · ${l.t('rotaShortOn').replaceAll('{detail}', shortByCode)}',
                style:
                    Theme.of(context).textTheme.bodySmall?.copyWith(color: p.muted)),
            if (_expanded) ...[
            Divider(height: 24, color: p.border),
            _big(context, l.digits('${under.length}'),
                under.length == 1 ? l.t('rotaDoctorUnderOne') : l.t('rotaDoctorsUnder'),
                under.isEmpty ? p.text : p.warning),
            const SizedBox(height: 4),
            Text(
                [
                  if (under.isNotEmpty) under.join(' · '),
                  if (over.isEmpty)
                    l.t('rotaNoneOver')
                  else
                    over.join(' · '),
                ].join(' · '),
                style:
                    Theme.of(context).textTheme.bodySmall?.copyWith(color: p.muted)),
            Divider(height: 24, color: p.border),
            _big(context, l.digits('${exact.length}'),
                exact.length == 1 ? l.t('rotaDoctorAtOne') : l.t('rotaDoctorsAt'),
                p.text),
            const SizedBox(height: 4),
            Text(l.t('rotaEachAt'),
                style:
                    Theme.of(context).textTheme.bodySmall?.copyWith(color: p.muted)),
            ],
            // v1.12 (main, 22 Dec 21:41): THE PULL-UP SENTENCE IS OUT until there
            // is a capacity sheet behind it. It told the head to pull up a thing
            // that has no screen, and a gesture opening nothing would be the same
            // fault with a handler. The sheet is a new surface - a plan item, not
            // a defect - and the sentence returns with it.
          ],
        ),
      ),
    );
  }

  Widget _big(BuildContext context, String number, String label, Color colour) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(number,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontSize: 40, fontWeight: FontWeight.w700, color: colour)),
        const SizedBox(width: 10),
        Expanded(
          child: Text(label,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w700)),
        ),
      ],
    );
  }
}

/// The week's card: the same count as the month's, over the seven days in hand.
class WeekSummaryCard extends StatelessWidget {
  final CoreCoverage core;
  const WeekSummaryCard({super.key, required this.core});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.digits('${core.filled}'),
                        style: Theme.of(context)
                            .textTheme
                            .headlineSmall
                            ?.copyWith(fontSize: 28, fontWeight: FontWeight.w700)),
                    Text(l.t('rotaWeekFilled'),
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(fontWeight: FontWeight.w700)),
                    Text(
                        l
                            .t('rotaWeekFilledOf')
                            .replaceAll('{needed}', l.digits('${core.needed}')),
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: p.muted)),
                  ],
                ),
              ),
              Container(width: 1, color: p.border, margin: const EdgeInsets.symmetric(horizontal: 14)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l.digits('${core.daysShort}'),
                        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                            color: core.daysShort > 0 ? p.warning : p.text)),
                    Text(l.t('rotaWeekShort'),
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(fontWeight: FontWeight.w700)),
                    Text(
                        l
                            .t('rotaWeekShortOf')
                            .replaceAll('{days}', l.digits('${core.days.length}')),
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: p.muted)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The corner mark on a cell an approved month took a hand edit to: a triangle
/// in the palette's warning colour, drawn in the cell's own corner so the code
/// keeps the middle.
class _EditedMark extends CustomPainter {
  final Color colour;
  const _EditedMark(this.colour);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = colour;
    final path = Path()
      ..moveTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..lineTo(0, 0)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_EditedMark oldDelegate) => oldDelegate.colour != colour;
}
