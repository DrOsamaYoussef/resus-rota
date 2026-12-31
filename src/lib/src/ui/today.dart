import 'dart:async';
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/l10n.dart';
import '../model/model.dart';
import '../model/review.dart' show RequestState, RosterRequest;
import '../store/store.dart';
import 'coverage.dart';
import 'month_table.dart' show codeColour;
import 'requests.dart';
import 'widgets.dart';

/// Today: what is happening now, and nothing that changes anything.
///
/// Today is a view, not a control. Nothing here changes the month, the roster or
/// the department: every action opens another screen or dials a phone. No
/// Generate, no Import, no department setting, no Approve.
///
/// One clock, injected. [now] exists so the halo can be tested at all, and so
/// every time on this screen - the day it is on, the current shift, the
/// remaining line, the "in 40 minutes" line and the now rule - comes from one
/// reading rather than four that disagree at midnight.
class TodayScreen extends StatefulWidget {
  /// The month bar, drawn by the shell. This screen never owns the month.
  final Widget header;

  final AppStore store;
  final DepartmentConfig? config;
  final MonthSchedule? schedule;

  /// The month the shell is showing. The month screen builds this one and no
  /// other.
  final DateTime? month;

  /// The clock. Defaults to the device's, and is the only clock on the screen.
  final DateTime Function()? now;

  final void Function(DateTime day)? onOpenDay;

  /// Opens the department's own room. The card carries a chevron in the design,
  /// and a chevron that opens nothing is a lie; the shell selects the Dept
  /// destination, the same page the bar's sixth tab mounts.
  final VoidCallback? onOpenDepartment;

  /// Opens the month screen. Today carries the door; building the month lives
  /// there. His decision, 24 December: the rebuild button leaves Today and the
  /// link takes its place, in the same raise.
  final VoidCallback? onOpenMonth;

  /// The month that exists but is not approved yet, or null. A screen that says
  /// "not built" over a month that was built ten minutes ago is telling the
  /// reader he did nothing. The two states are different facts and get different
  /// sentences; his rule, 24 December: a screen that says something is missing
  /// must first be sure it is missing, not merely unapproved.
  final MonthSchedule? draftMonth;

  const TodayScreen({
    super.key,
    required this.header,
    required this.store,
    this.config,
    this.schedule,
    this.month,
    this.now,
    this.onOpenDay,
    this.onOpenDepartment,
    this.onOpenMonth,
    this.draftMonth,
  });

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen>
    with WidgetsBindingObserver {
  Timer? _ticker;
  late DateTime Function() _clock;

  @override
  void initState() {
    super.initState();
    _clock = widget.now ?? DateTime.now;
    // Two paths to the same clock, because there are two ways the hour moves
    // without this screen asking. The timer covers a screen left open; it
    // cannot cover a suspended app, because a sleeping phone runs no timers -
    // a phone asleep from 20:30 to 08:05 comes back showing 20:30's rows, with
    // the halo on a shift that ended. The observer covers that one, and it
    // re-reads the same `_clock`, so the two cannot disagree.
    WidgetsBinding.instance.addObserver(this);
    _ticker = Timer.periodic(const Duration(minutes: 1), (_) {
      if (!mounted) return;
      setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (!mounted) return;
    _clock = widget.now ?? DateTime.now;
    setState(() {});
  }

  @override
  void didUpdateWidget(TodayScreen old) {
    super.didUpdateWidget(old);
    _clock = widget.now ?? DateTime.now;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _ticker = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = _clock();
    final today = DateTime(now.year, now.month, now.day);
    final key = dateKey(today);

    final waiting = widget.store.requests
        .whereType<RosterRequest>()
        .where((r) => r.state == RequestState.awaitingHead)
        .length;

    final schedule = widget.schedule;

    return _Body(children: [
      widget.header,
      const SizedBox(height: 8),
      // The requests room, and its one door. The card is here every day, not
      // only on the mornings something is waiting: the room is where a doctor's
      // code is pasted, so a head who has just taken the department over has to
      // reach it before any request exists. At zero the card says the room's
      // name and nothing else - no number, so the line never becomes a zero he
      // learns to skip.
      _RequestsCard(
        count: waiting,
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const RequestsPage()),
        ),
      ),
      const SizedBox(height: 10),
      _OnDutyCard(
        config: widget.config,
        draftMonth: widget.draftMonth,
        schedule: schedule,
        now: now,
        todayKey: key,
      ),
      const SizedBox(height: 10),
      if (schedule != null) ...[
        _SevenDaysCard(
          config: widget.config,
          schedule: schedule,
          now: now,
          onOpenDay: widget.onOpenDay,
        ),
        const SizedBox(height: 10),
      ],
      // The department card names the department whose rota this is. It is not
      // a door: the department's room is reachable from its own destination, and
      // nothing on this screen is reachable two ways.
      _DepartmentLine(config: widget.config, onOpen: widget.onOpenDepartment),
      const SizedBox(height: 10),
      _MonthCard(
        schedule: schedule,
        month: widget.month,
        onOpenMonth: widget.onOpenMonth,
      ),
    ]);
  }
}

// ---------------------------------------------------------------- helpers

String? _doctorName(DepartmentConfig? config, String? id) {
  if (id == null) return null;
  // A row that draws nothing hides the one fact the card exists for: who is on
  // the post. Two ways a name came out empty - a doctor whose name is blank, and
  // a slot whose doctor is not in the active department's list - and both drew
  // an empty line (measured on the published build of 27 December: the On duty
  // rows showed the code and the clock and no one's name). The month holds the
  // id, so the id is what the row falls back to: it names a post's holder even
  // when the name is missing.
  if (config == null) return id;
  for (final d in config.doctors) {
    if (d.id != id) continue;
    return d.name.trim().isEmpty ? id : d.name;
  }
  return id;
}

Doctor? _doctor(DepartmentConfig? config, String? id) {
  if (config == null || id == null) return null;
  for (final d in config.doctors) {
    if (d.id == id) return d;
  }
  return null;
}

/// The colour a shift wears on Today: its own colour, except at night.
///
/// `codeColour` gives a night shift the primary navy, and that is what the
/// month table draws. The approved design of 21 December draws the night chip
/// in the violet it gives nights, and Today is the only screen that hands
/// `ShiftChip` a colour - so the violet lives here and no other screen moves.
Color _rowColour(
    BuildContext context, ShiftCode? shift, DepartmentConfig? config) {
  if (shift != null &&
      !shift.noHours &&
      (config?.isNightShift(shift.code) ?? false)) {
    return const Color(0xFF44509E);
  }
  return codeColour(context, shift, config);
}

String _hhmm(int minutes) {
  final h = (minutes ~/ 60) % 24;
  final m = minutes % 60;
  return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
}

int _minutesOfDay(DateTime t) => t.hour * 60 + t.minute;

/// Whether [minutes] falls inside a window that may run past midnight.
bool _inWindow(int minutes, int start, int end) {
  if (start == end) return false;
  if (end > start) return minutes >= start && minutes < end;
  return minutes >= start || minutes < end;
}

/// Whether the window has already finished by [minutes].
bool _hasEnded(int minutes, int start, int end) {
  if (start == end) return false;
  if (end > start) return minutes >= end;
  return minutes >= end && minutes < start;
}

// ---------------------------------------------------------------- cards

class _RequestsCard extends StatelessWidget {
  final int count;
  final VoidCallback onTap;
  const _RequestsCard({required this.count, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    return Card(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  count > 0
                      ? l.t('requestsNeedApproval')
                          .replaceAll('{n}', l.digits('$count'))
                      : l.t('requests'),
                  style: Theme.of(context).textTheme.bodyMedium,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Icon(opensChevron(context), color: p.muted),
            ],
          ),
        ),
      ),
    );
  }
}

class _OnDutyCard extends StatelessWidget {
  final DepartmentConfig? config;
  final MonthSchedule? schedule;
  final MonthSchedule? draftMonth;
  final DateTime now;
  final String todayKey;

  const _OnDutyCard({
    required this.config,
    required this.schedule,
    this.draftMonth,
    required this.now,
    required this.todayKey,
  });

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final slots = schedule?.days[todayKey] ?? const <Slot>[];
    // A local, so the draft month promotes to non-null where its name is read.
    final draft = draftMonth;

    // The card opens the day: every shift, who holds it and the time it runs.
    // Before this it was a card with no door, and a head who wanted the rest of
    // the day had to go to the month and find the column (his decision, 27
    // December).
    return InkWell(
      key: const Key('on-duty-open'),
      borderRadius: BorderRadius.circular(12),
      onTap: () => _showDaySheet(context, l, config, schedule, now, todayKey),
      child: SectionCard(
      title: l.t('onDuty'),
      gap: 2,
      trailing: Text(
        // The design's date carries its weekday: "Mon 4 January", not "4 January".
        '${l.weekdayShort(now.weekday)} ${l.dayDate(now)}',
        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: p.muted),
      ),
      child: schedule == null
          ? Text(
              draft == null
                  ? l.t('todayNoMonth')
                  // The card speaks about today, so it names the month today
                  // falls in - not the month in the bar above, which is the one
                  // the reader is browsing.
                  : l
                      .t('todayDraftMonth')
                      .replaceAll('{month}', l.month(draft.month)),
              style: Theme.of(context).textTheme.bodyMedium)
          : slots.isEmpty
              ? Text(l.t('todayNoPosts'),
                  style: Theme.of(context).textTheme.bodyMedium)
              : _OnDutyRows(
                  config: config,
                  schedule: schedule,
                  slots: slots,
                  now: now,
                ),
      ),
    );
  }
}

/// The day, as a sheet: every post of today, who holds it, and the clock it
/// runs. Read from the same month the card reads, so the two cannot disagree.
void _showDaySheet(BuildContext context, L10n l, DepartmentConfig? config,
    MonthSchedule? schedule, DateTime now, String todayKey) {
  final p = paletteOf(context);
  final slots = schedule?.days[todayKey] ?? const <Slot>[];
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('${l.weekdayShort(now.weekday)} ${l.dayDate(now)}',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            if (schedule == null)
              Text(l.t('todayNoMonth'),
                  style: Theme.of(context).textTheme.bodyMedium)
            else if (slots.isEmpty)
              Text(l.t('todayNoPosts'),
                  style: Theme.of(context).textTheme.bodyMedium)
            else
              for (final slot in slots)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    key: ValueKey('day-sheet-${slot.code}-${slot.doctorId}'),
                    children: [
                      SizedBox(
                        width: 44,
                        child: Text(slot.code,
                            style: TextStyle(
                                fontWeight: FontWeight.w700, color: p.accent)),
                      ),
                      Expanded(
                        child: Text(_doctorName(config, slot.doctorId) ?? '',
                            style: Theme.of(context).textTheme.bodyMedium,
                            overflow: TextOverflow.ellipsis),
                      ),
                      Text(
                        config?.shiftByCode(slot.code) == null
                            ? ''
                            : '${_hhmm(config!.shiftByCode(slot.code)!.startMin)}'
                                '–${_hhmm(config.shiftByCode(slot.code)!.endMin)}',
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(color: p.muted),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ),
    ),
  );
}

class _OnDutyRows extends StatelessWidget {
  final DepartmentConfig? config;
  final MonthSchedule? schedule;
  final List<Slot> slots;
  final DateTime now;

  const _OnDutyRows({
    required this.config,
    required this.schedule,
    required this.slots,
    required this.now,
  });

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final minutes = _minutesOfDay(now);

    // The order is the day's own order, and a window that runs past midnight
    // began YESTERDAY. Sorting on the start clock alone put the running night
    // shift (23:00-07:00) last, under every shift that had not begun yet, and
    // the rule that marks "now" then had nowhere to go but the top of the list.
    // Measured on the build of 27 December at 06:44: the rule sat above the
    // first row instead of at the point where the day has got to.
    int dayOrder(Slot slot) {
      final shift = config?.shiftByCode(slot.code);
      final start = shift?.startMin ?? 0;
      final end = shift?.endMin ?? 0;
      if (start == end || end > start) return start;
      return start - 1440;
    }

    final ordered = [...slots]..sort((a, b) {
        return dayOrder(a).compareTo(dayOrder(b));
      });

    final rows = <Widget>[];
    var ruleDrawn = false;
    // The row key is the post's code, as the design addresses it. A day can
    // carry two posts of the same code - rule 33's surplus is exactly that - and
    // a key of the code alone made two identical keys, which throws in the
    // Column before anything is drawn. The first of a code keeps the plain key
    // and a repeat takes the ordinal, so nothing that looks a row up by its
    // code is affected.
    final seenCodes = <String, int>{};
    for (final slot in ordered) {
      final ordinal = seenCodes[slot.code] = (seenCodes[slot.code] ?? 0) + 1;
      final rowKey = ValueKey(ordinal == 1
          ? 'on-duty-row-${slot.code}'
          : 'on-duty-row-${slot.code}-$ordinal');
      final shift = config?.shiftByCode(slot.code);
      final start = shift?.startMin ?? 0;
      final end = shift?.endMin ?? 0;
      final current = _inWindow(minutes, start, end);
      final ended = _hasEnded(minutes, start, end);
      final startsIn = _minutesUntilStart(now, start);
      final isNext = !current && startsIn != null && startsIn <= 60;
      final endsIn = _minutesUntilEnd(now, end);

      // The rule goes between the last row that has ended and the first row
      // that has not - the running row included, as the approved design draws
      // it. A separator, not a heading: no word, only the time.
      if (!ruleDrawn && !ended) {
        rows.add(_NowRule(now: now));
        ruleDrawn = true;
      }

      final window = shift == null ? null : '${_hhmm(start)}–${_hhmm(end)}';
      final doctor = _doctorName(config, slot.doctorId);
      final onCall = _callHandler(config, slot.doctorId);

      rows.add(KeyedSubtree(
        key: rowKey,
        child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: current
            ? NowShiftRow(
                key: const Key('on-duty-now'),
                code: slot.code,
                doctor: doctor,
                window: window,
                remaining: endsIn,
                colour: _rowColour(context, shift, config),
                frameColour: paletteOf(context).accent,
                onCall: onCall,
              )
            : _ShiftRow(
                key: isNext ? const Key('on-duty-next') : null,
                code: slot.code,
                doctor: doctor,
                window: window,
                startsIn: isNext ? startsIn : null,
                tint: isNext,
                dim: ended,
                colour: _rowColour(context, shift, config),
                onCall: onCall,
              ),
      )));
    }
    if (!ruleDrawn) rows.add(_NowRule(now: now));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...rows,
        _LeaveLine(config: config, now: now),
      ],
    );
  }

  int? _minutesUntilStart(DateTime now, int start) {
    final at = DateTime(now.year, now.month, now.day, start ~/ 60, start % 60);
    final delta = at.difference(now).inMinutes;
    return delta < 0 ? null : delta;
  }

  int _minutesUntilEnd(DateTime now, int end) {
    var at = DateTime(now.year, now.month, now.day, end ~/ 60, end % 60);
    if (at.isBefore(now)) at = at.add(const Duration(days: 1));
    return at.difference(now).inMinutes;
  }

  VoidCallback? _callHandler(DepartmentConfig? config, String? doctorId) {
    final doctor = _doctor(config, doctorId);
    final phone = (doctor?.phone ?? '').trim();
    if (phone.isEmpty) return null;
    return () => launchUrl(Uri(scheme: 'tel', path: phone));
  }
}

/// The row of the running shift, and the only row on the screen that breathes.
///
/// A halo in the shift's own colour, as he asked: alpha moves between 0.10 and
/// 0.22 over two seconds, and the border sits at 0.35. Nothing scales, nothing
/// blinks, nothing moves sideways.
class NowShiftRow extends StatefulWidget {
  final String code;
  final String? doctor;
  final String? window;
  final int remaining;
  final Color colour;

  /// The colour of the frame and of the note under the name. The chip keeps
  /// [colour], the code's own colour: the approved design of 21 December draws
  /// the running row in the palette's teal whatever code it carries, and draws
  /// the code chip in that code's colour inside it.
  final Color? frameColour;
  final VoidCallback? onCall;

  const NowShiftRow({
    super.key,
    required this.code,
    required this.colour,
    this.frameColour,
    this.doctor,
    this.window,
    this.remaining = 0,
    this.onCall,
  });

  @override
  State<NowShiftRow> createState() => _NowShiftRowState();
}

class _NowShiftRowState extends State<NowShiftRow>
    with SingleTickerProviderStateMixin {
  /// The halo he asked for: a shadow in the shift's own colour that breathes
  /// between alpha 0.10 and 0.22 over two seconds. It stays on top of the
  /// design's frame - a still PNG cannot show motion, so a design that draws
  /// no glow is not evidence that the glow was withdrawn.
  late final AnimationController _halo = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _halo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    // 21 Dec design, measured: the running row is framed in the palette's teal
    // (#0E8A8A) on a fill of the same teal at 8% over white, which reads
    // (236,246,246) - the design's own fill. The chip inside keeps the code's
    // colour, so a night shift still carries its violet chip.
    final frame = widget.frameColour ?? widget.colour;
    return AnimatedBuilder(
      animation: _halo,
      builder: (context, _) => Container(
      key: ValueKey('shift-row-${widget.code}'),
      // 52.0, the design's framed row, measured from the approved 21 December
      // PNG (2x, 390 wide) as the amber box top to bottom. A fixed height, not
      // padding: the design draws every row at the same height whether or not
      // it carries a note, and content-sized rows came out 60.0 with a note and
      // 39.0 without, which is what moved the card around.
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: frame.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: frame.withValues(alpha: 0.55), width: 1),
        boxShadow: [
          BoxShadow(
            color: frame.withValues(alpha: 0.10 + 0.12 * _halo.value),
            blurRadius: 14,
            spreadRadius: 1,
          ),
        ],
      ),
      child: Center(
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ShiftRowBody(
            code: widget.code,
            doctor: widget.doctor,
            window: widget.window,
            colour: widget.colour,
            onCall: widget.onCall,
            note: widget.remaining > 0
                ? _remainingText(l, widget.remaining)
                : null,
            noteColour: frame,
          ),
        ],
        ),
      ),
      ),
    );
  }
}

String _remainingText(L10n l, int minutes) {
  if (minutes < 60) {
    return l.t('leftMinutes').replaceAll('{m}', l.digits('$minutes'));
  }
  final h = minutes ~/ 60;
  final m = (minutes % 60).toString().padLeft(2, '0');
  return l
      .t('leftHoursMinutes')
      .replaceAll('{h}', l.digits('$h'))
      .replaceAll('{m}', l.digits(m));
}

class _ShiftRow extends StatelessWidget {
  final String code;
  final String? doctor;
  final String? window;
  final int? startsIn;
  final Color colour;
  final VoidCallback? onCall;

  /// The row after the running one is tinted in its own colour, as the design
  /// draws it: no border, no halo, just the shift's colour behind the row.
  final bool tint;

  /// A shift that has finished today. The design fades the whole row out
  /// rather than dressing it: at 17:51 on its 21 December screen the finished
  /// 07:00-15:00 row is light grey, with no chip frame and no note.
  final bool dim;

  const _ShiftRow({
    super.key,
    required this.code,
    required this.colour,
    this.doctor,
    this.window,
    this.startsIn,
    this.onCall,
    this.tint = false,
    this.dim = false,
  });

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final body = _ShiftRowBody(
      code: code,
      doctor: doctor,
      window: window,
      colour: colour,
      onCall: onCall,
      note: startsIn == null
          ? null
          : l.t('inMinutes').replaceAll('{m}', l.digits('$startsIn')),
      noteColour: colour,
    );
    // 50.0, the design's plain row: the framed row is 52.0 and its 1px border
    // top and bottom account for the 2.0. Fixed, so the row that has no note
    // is the same height as the one that has - the design draws row C, with no
    // note, at 50.5 and row B, with a note, at 50.0.
    // The design's fade, measured off its finished row: the ink drops to the
    // palette's muted grey and the chip keeps its shape at reduced strength.
    const dimmed = 0.45;
    final Widget row = !tint
        ? SizedBox(
            height: 50,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Center(child: body),
            ),
          )
        : Container(
            height: 50,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: colour.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Center(child: body),
          );
    if (!dim) return row;
    // His specification of 21 December: a finished row is faded, with no word
    // and no note. A reader who cannot see the fade gets the state in words
    // instead - the row announces itself as ended and the screen stays exactly
    // as designed: same opacity, no chip frame, no note, no strikethrough.
    final said = [
      code,
      if (window != null && window!.isNotEmpty) window!,
      if (doctor != null && doctor!.isNotEmpty) doctor!,
    ].join(' ');
    // The fade keeps the key the design's tests address it by; the label rides
    // inside it, so the row announces itself to a screen reader and looks
    // exactly as drawn.
    return Opacity(
      key: const Key('on-duty-ended'),
      opacity: dimmed,
      child: Semantics(
        container: true,
        excludeSemantics: true,
        label: '$said, ${l.t('ended')}',
        child: row,
      ),
    );
  }
}

/// One row: the code chip, the doctor's name with a call glyph, and the shift's
/// window on the trailing edge. At 344 the name takes what is left and
/// truncates; the window never does.
class _ShiftRowBody extends StatelessWidget {
  final String code;
  final String? doctor;
  final String? window;
  final Color colour;
  final VoidCallback? onCall;

  /// "40m left" on the running row, "in 40 min" on the next one. Under the
  /// name, on the leading edge, in the shift's own colour.
  final String? note;
  final Color? noteColour;

  const _ShiftRowBody({
    required this.code,
    required this.colour,
    this.doctor,
    this.window,
    this.onCall,
    this.note,
    this.noteColour,
  });

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final name = doctor == null ? null : displayName(doctor!);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        ShiftChip(code: code, base: colour),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                onTap: onCall,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        name ?? '',
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
                    if (onCall != null) ...[
                      const SizedBox(width: 6),
                      Icon(Icons.call_outlined, size: 16, color: p.accent),
                    ],
                  ],
                ),
              ),
              if (note != null) ...[
                const SizedBox(height: 2),
                Text(
                  note!,
                  // One line, always. The row is a fixed 52.0/50.0 - the
                  // design's height - so a note that wrapped to two lines
                  // overflowed the row by 20.0. The design never wraps it.
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: noteColour ?? p.muted),
                ),
              ],
            ],
          ),
        ),
        if (window != null) ...[
          const SizedBox(width: 10),
          Text(
            window!,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: p.muted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
          ),
        ],
      ],
    );
  }
}

class _NowRule extends StatelessWidget {
  final DateTime now;
  const _NowRule({required this.now});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final label = l.digits('${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(child: Container(height: 1, color: p.border)),
          const SizedBox(width: 8),
          Text(label,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: p.muted, fontSize: 11)),
          const SizedBox(width: 8),
          Expanded(child: Container(height: 1, color: p.border)),
        ],
      ),
    );
  }
}

/// Fatigue: the consecutive-days limit and the consecutive-nights limit, both
/// read from the department's own settings.
///
/// Not drawn on Today while it matches the approved design of 21 December. It
/// stays here because it comes back: the day he asks for those two lines again,
/// the call is one line in [_OnDutyRows], not a rewrite.
// ignore: unused_element
class _FatigueLine extends StatelessWidget {
  final DepartmentConfig? config;
  final MonthSchedule? schedule;
  final DateTime now;

  const _FatigueLine({
    required this.config,
    required this.schedule,
    required this.now,
  });

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final cfg = config;
    final sched = schedule;
    if (cfg == null || sched == null) return const SizedBox.shrink();

    final today = DateTime(now.year, now.month, now.day);
    final inARow = <String>[];
    final nights = <String>[];

    for (final d in cfg.doctors) {
      // Consecutive days worked, ending today. The walk stops at the first day
      // he did not work, which is what "in a row" means.
      var days = 0;
      var nightRun = 0;
      var stillNights = true;
      for (var back = 0; back < 21; back++) {
        final day = today.subtract(Duration(days: back));
        final codes = (sched.days[dateKey(day)] ?? const <Slot>[])
            .where((s) => s.doctorId == d.id)
            .map((s) => s.code)
            .toList();
        if (codes.isEmpty) break;
        days++;
        if (stillNights && cfg.isNightShift(codes.first)) {
          nightRun++;
        } else {
          stillNights = false;
        }
      }
      if (days > 0 && days >= cfg.rules.maxConsecutiveShifts) {
        inARow.add(displayName(d.name));
      }
      if (nightRun > 0 && nightRun >= cfg.rules.maxConsecutiveNights) {
        nights.add(displayName(d.name));
      }
    }

    if (inARow.isEmpty && nights.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final name in inARow)
            _IconLine(
              icon: Icons.flag_outlined,
              colour: p.warning,
              text: l
                  .t('workedDaysInRow')
                  .replaceAll('{name}', name)
                  .replaceAll('{n}', l.digits('${cfg.rules.maxConsecutiveShifts}')),
            ),
          for (final name in nights)
            _IconLine(
              icon: Icons.flag_outlined,
              colour: p.warning,
              text: l.t('fourthNight').replaceAll('{name}', name),
            ),
        ],
      ),
    );
  }
}

/// Leave: who is away today, and who comes back tomorrow. Each half is dropped
/// when it is empty, and the line is dropped when both are.
class _LeaveLine extends StatelessWidget {
  final DepartmentConfig? config;
  final DateTime now;

  const _LeaveLine({required this.config, required this.now});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final cfg = config;
    if (cfg == null) return const SizedBox.shrink();

    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    final todayKey = dateKey(today);
    final tomorrowKey = dateKey(tomorrow);

    final away = <String>[];
    final back = <String>[];
    for (final d in cfg.doctors) {
      final outToday = d.unavailableDates.contains(todayKey);
      final outTomorrow = d.unavailableDates.contains(tomorrowKey);
      if (outToday) away.add(displayName(d.name));
      if (outTomorrow && !outToday) back.add(displayName(d.name));
    }
    if (away.isEmpty && back.isEmpty) return const SizedBox.shrink();

    // One line, both halves on it, and the names in the sentence's own bold -
    // the design draws it as one sentence with a rule above it, not two lines
    // with two calendar glyphs.
    final sep = l.locale.languageCode == 'ar' ? '، ' : ', ';
    final spans = <InlineSpan>[];
    void sentence(String key, List<String> names) {
      if (names.isEmpty) return;
      final raw = l.t(key);
      final at = raw.indexOf('{names}');
      if (at < 0) {
        spans.add(TextSpan(text: raw));
        return;
      }
      spans
        ..add(TextSpan(text: raw.substring(0, at)))
        ..add(TextSpan(
          text: names.join(sep),
          style: const TextStyle(fontWeight: FontWeight.w600),
        ))
        ..add(TextSpan(text: raw.substring(at + '{names}'.length)));
    }

    sentence('onLeaveToday', away);
    if (away.isNotEmpty && back.isNotEmpty) spans.add(const TextSpan(text: ' '));
    sentence('backTomorrow', back);

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: p.border)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.calendar_today_outlined, size: 14, color: p.muted),
          const SizedBox(width: 6),
          Expanded(
            child: Text.rich(
              TextSpan(children: spans),
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: p.muted),
            ),
          ),
        ],
      ),
    );
  }
}

class _IconLine extends StatelessWidget {
  final IconData icon;
  final Color colour;
  final String text;
  const _IconLine({
    required this.icon,
    required this.colour,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 14, color: colour),
          const SizedBox(width: 6),
          Expanded(
            child: Text(text,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: colour)),
          ),
        ],
      ),
    );
  }
}

/// The next seven days: the weekday letter, the day number, the cover and a bar
/// whose length is that ratio. The whole card is absent when there is no month.
///
/// A day the approved rota does not reach prints a dash, not `0/0`. Zero is a
/// fact about a day that asks for nothing; a day outside the approved month is
/// not a fact at all, and `0/0` would tell the reader the day is empty. His
/// word, 26 December 2026: a day with no rota is unknown, not short - and
/// unknown wears the quiet ink, never the amber that means short.
class _SevenDaysCard extends StatelessWidget {
  final DepartmentConfig? config;
  final MonthSchedule schedule;
  final DateTime now;
  final void Function(DateTime day)? onOpenDay;

  const _SevenDaysCard({
    required this.config,
    required this.schedule,
    required this.now,
    this.onOpenDay,
  });

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final core = CoreCoverage.of(config, schedule);
    final today = DateTime(now.year, now.month, now.day);
    final cells = <Widget>[];
    for (var i = 0; i < 7; i++) {
      final day = today.add(Duration(days: i));
      final cov = core.forDate(day);
      // A day the approved month does not cover has nothing to count, and says
      // so instead of counting nothing.
      final known = cov != null;
      final covered = cov?.filled ?? 0;
      final needed = cov?.required.length ?? 0;
      // His decision of 28 December 2026: «المهم يدل علي عدد الاطباء مش
      // البوستات». The strip showed the cover ratio - filled cover posts over
      // required ones - so a day with five doctors working read "4/4" and the
      // head counted five. The number is the doctors with a shift on that day,
      // cover and surplus alike, and it is the same list the day sheet shows.
      final onDuty = (schedule?.days[dateKey(day)] ?? const <Slot>[])
          .where((slot) => slot.doctorId != null)
          .length;
      final short = needed > 0 && covered < needed;
      // The day's number is navy on today, amber on a short day, ink on the
      // rest; the ratio under it is quiet unless the day is short.
      final numberColour = i == 0
          ? p.primary
          : (short ? p.warning : p.text);
      final ratioColour = short ? p.warning : p.muted;
      final ratio = needed == 0 ? 0.0 : (covered / needed).clamp(0.0, 1.0);
      cells.add(Expanded(
        child: InkWell(
          onTap: onOpenDay == null ? null : () => onOpenDay!(day),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
            decoration: BoxDecoration(
              // A short day carries the same cream ground and amber edge the
              // month screen gives it; today keeps the navy frame.
              color: short ? p.warning.withValues(alpha: 0.08) : null,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: i == 0
                    ? p.primary
                    : (short ? p.warning : p.border),
                width: i == 0 ? 1.5 : 1,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l.weekdayLetter(day.weekday),
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: p.muted, fontSize: 10),
                ),
                Text(
                  l.digits('${day.day}'),
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(
                          color: numberColour,
                          fontWeight: FontWeight.w600,
                          fontSize: 15),
                ),
                // The month, on the days that are not this month's. On 31
                // December the strip runs 31, 1, 2, 3 - and a reader pressing
                // the 1 read it as a December day and got January, which is the
                // right month for the day he pressed and the wrong month for
                // what he thought he pressed. The cell says which month it is in.
                if (day.month != today.month)
                  Text(
                    l.month(day.month),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: p.muted, fontSize: 9),
                  ),
                Text(
                  // No rota, no ratio: one dash in the quiet ink, so the strip
                  // never reads an unknown day as an empty one.
                  known ? l.digits('$onDuty') : '\u2014',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: ratioColour, fontSize: 10),
                ),
                const SizedBox(height: 4),
                // The bar is the ratio: a track the width of the cell, and the
                // covered part of it filled. A bar that only changes colour
                // cannot be read at a glance from across a desk.
                // The track shows at both ends whatever the ratio, 5/5
                // included: the grey margin is what makes the fill read as a
                // proportion rather than as a rule.
                Container(
                  height: 4,
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  decoration: BoxDecoration(
                    color: short
                        ? p.warning.withValues(alpha: 0.35)
                        : p.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                  child: FractionallySizedBox(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: ratio,
                    heightFactor: 1,
                    child: Container(
                      decoration: BoxDecoration(
                        color: p.accent,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ));
    }

    return SectionCard(
      title: l.t('nextSevenDays'),
      gap: 9,
      trailing: Text(
        l.t('coveredNeeded'),
        style: Theme.of(context)
            .textTheme
            .bodySmall
            ?.copyWith(color: p.muted),
      ),
      child: Row(children: cells),
    );
  }
}

class _DepartmentLine extends StatelessWidget {
  final DepartmentConfig? config;
  final VoidCallback? onOpen;

  const _DepartmentLine({required this.config, this.onOpen});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final cfg = config;
    final card = SectionCard(
      title: l.t('department'),
      // The design puts a chevron on this card: it opens the department's room.
      trailing: onOpen == null ? null : Icon(opensChevron(context), color: p.muted),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            cfg == null || cfg.name.trim().isEmpty ? l.t('startSetup') : cfg.name,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          if (cfg != null && cfg.hospital.isNotEmpty)
            Text(cfg.hospital,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: p.muted)),
        ],
      ),
    );
    if (onOpen == null) return card;
    return InkWell(
      onTap: onOpen,
      borderRadius: BorderRadius.circular(16),
      child: card,
    );
  }
}

/// The Today screen's month caption, read from the record and nothing else.
///
/// Three states, three sentences: no month yet, a month this device built with
/// the fallback, and a month the server built. The middle one says offline
/// because it is; the last one names the engine the record names, so a month the
/// server built can never be captioned "offline" - the defect this function
/// exists to close.
///
/// The no-month sentence is a state, not an instruction: "This month has not
/// been built yet." The instruction about the department setup belongs beside
/// the button that builds one, where it already is.
///
/// It is a function and not three lines inside a build method because
/// test/today_caption_test.dart holds the three states apart, and a caption that
/// exists only inside a widget cannot be read by a test.
String buildCaption(L10n l, MonthSchedule? s) {
  if (s == null) return l.t('todayNoMonth');
  if (s.provisional) return l.t('builtOffline');
  return l.t('builtOnServer').replaceAll('{engine}', s.solverVersion);
}

/// The month's card: the sentence, the provisional line when the month is one,
/// and the button that builds the month again.
///
/// The button is live in every state. The store answers with a key - blocked,
/// or failed - and the card says which; a button that greys itself out cannot
/// tell him why it will not run.
///
/// The provisional line is not decoration: Today is the screen he opens first,
/// and a month built offline that looks final on it is a doctor planning on a
/// table that is still moving. One line, quiet, under the sentence.
class _MonthCard extends StatelessWidget {
  final MonthSchedule? schedule;
  final DateTime? month;

  /// The door to the month. Building happens there, where the reader can see
  /// what a rebuild would touch; this card only says where the month lives.
  final VoidCallback? onOpenMonth;

  const _MonthCard({this.schedule, this.month, this.onOpenMonth});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    // One line, and it is a door. The card used to hold a sentence about how a
    // month is built and a button that said it again; Today is opened twenty
    // times a day for a glance, so it says where the month is and gets out of
    // the way (his decision, 25 December: the month lives in one place).
    return Card(
      child: InkWell(
        key: const Key('open-month'),
        borderRadius: BorderRadius.circular(12),
        onTap: onOpenMonth,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            Icon(Icons.calendar_month_outlined, size: 20, color: p.muted),
            const SizedBox(width: 10),
            Expanded(
              child: Text(l.t('openMonth'),
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600)),
            ),
            Icon(opensChevron(context), size: 20, color: p.muted),
          ]),
        ),
      ),
    );
  }
}

/// One scroll view, one padding - the same frame the shell's tabs use.
class _Body extends StatelessWidget {
  final List<Widget> children;
  const _Body({required this.children});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(15, 14, 15, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}
