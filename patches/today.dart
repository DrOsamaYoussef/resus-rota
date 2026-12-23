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

  /// The clock. Defaults to the device's, and is the only clock on the screen.
  final DateTime Function()? now;

  final VoidCallback? onOpenMonth;
  final void Function(DateTime day)? onOpenDay;

  const TodayScreen({
    super.key,
    required this.header,
    required this.store,
    this.config,
    this.schedule,
    this.now,
    this.onOpenMonth,
    this.onOpenDay,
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
      // A request is the only thing on this screen waiting for him, so the card
      // is at the top - and absent at zero. A screen that says "0 requests"
      // every morning teaches the head to stop reading that line.
      if (waiting > 0) ...[
        _RequestsCard(
          count: waiting,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const RequestsPage()),
          ),
        ),
        const SizedBox(height: 12),
      ],
      _OnDutyCard(
        config: widget.config,
        schedule: schedule,
        now: now,
        todayKey: key,
      ),
      const SizedBox(height: 12),
      if (schedule != null) ...[
        _SevenDaysCard(
          config: widget.config,
          schedule: schedule,
          now: now,
          onOpenDay: widget.onOpenDay,
        ),
        const SizedBox(height: 12),
      ],
      // The department card names the department whose rota this is. It is not
      // a door: the department's room is reachable from its own destination, and
      // nothing on this screen is reachable two ways.
      _DepartmentLine(config: widget.config),
      const SizedBox(height: 12),
      _MonthLine(schedule: schedule, onTap: widget.onOpenMonth),
    ]);
  }
}

// ---------------------------------------------------------------- helpers

String? _doctorName(DepartmentConfig? config, String? id) {
  if (config == null || id == null) return null;
  for (final d in config.doctors) {
    if (d.id == id) return d.name;
  }
  return null;
}

Doctor? _doctor(DepartmentConfig? config, String? id) {
  if (config == null || id == null) return null;
  for (final d in config.doctors) {
    if (d.id == id) return d;
  }
  return null;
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
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          child: Row(
            children: [
              Icon(Icons.mark_email_unread_outlined, color: p.accent),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  l.t('requestsNeedApproval').replaceAll('{n}', l.digits('$count')),
                  style: Theme.of(context).textTheme.bodyMedium,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Icon(Icons.chevron_right, color: p.muted),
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
  final DateTime now;
  final String todayKey;

  const _OnDutyCard({
    required this.config,
    required this.schedule,
    required this.now,
    required this.todayKey,
  });

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final slots = schedule?.days[todayKey] ?? const <Slot>[];

    return SectionCard(
      title: l.t('onDuty'),
      trailing: Text(
        l.dayDate(now),
        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: p.muted),
      ),
      child: schedule == null
          ? Text(l.t('todayNoMonth'),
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
    );
  }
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

    final ordered = [...slots]..sort((a, b) {
        final sa = config?.shiftByCode(a.code)?.startMin ?? 0;
        final sb = config?.shiftByCode(b.code)?.startMin ?? 0;
        return sa.compareTo(sb);
      });

    final rows = <Widget>[];
    var ruleDrawn = false;
    for (final slot in ordered) {
      final shift = config?.shiftByCode(slot.code);
      final start = shift?.startMin ?? 0;
      final end = shift?.endMin ?? 0;
      final current = _inWindow(minutes, start, end);
      final ended = _hasEnded(minutes, start, end);
      final startsIn = _minutesUntilStart(now, start);
      final isNext = !current && startsIn != null && startsIn <= 60;
      final endsIn = _minutesUntilEnd(now, end);

      // The rule goes between the last row that has ended and the first row
      // that has not. A separator, not a heading: no word, only the time.
      if (!ruleDrawn && !current && !ended) {
        rows.add(_NowRule(now: now));
        ruleDrawn = true;
      }

      final window = shift == null ? null : '${_hhmm(start)}–${_hhmm(end)}';
      final doctor = _doctorName(config, slot.doctorId);
      final onCall = _callHandler(config, slot.doctorId);

      rows.add(Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: current
            ? NowShiftRow(
                key: const Key('on-duty-now'),
                code: slot.code,
                doctor: doctor,
                window: window,
                remaining: endsIn,
                colour: codeColour(context, shift, config),
                onCall: onCall,
              )
            : _ShiftRow(
                key: isNext ? const Key('on-duty-next') : null,
                code: slot.code,
                doctor: doctor,
                window: window,
                startsIn: isNext ? startsIn : null,
                colour: codeColour(context, shift, config),
                onCall: onCall,
              ),
      ));
    }
    if (!ruleDrawn) rows.add(_NowRule(now: now));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...rows,
        _FatigueLine(config: config, schedule: schedule, now: now),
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
  final VoidCallback? onCall;

  const NowShiftRow({
    super.key,
    required this.code,
    required this.colour,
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
  late final AnimationController _halo;

  @override
  void initState() {
    super.initState();
    _halo = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _halo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    return AnimatedBuilder(
      animation: _halo,
      builder: (context, _) {
        final alpha = 0.10 + (_halo.value * 0.12);
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: widget.colour.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
                color: widget.colour.withValues(alpha: 0.35), width: 1),
            boxShadow: [
              BoxShadow(
                color: widget.colour.withValues(alpha: alpha),
                blurRadius: 12,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ShiftRowBody(
                code: widget.code,
                doctor: widget.doctor,
                window: widget.window,
                colour: widget.colour,
                onCall: widget.onCall,
              ),
              if (widget.remaining > 0) ...[
                const SizedBox(height: 4),
                Text(
                  _remainingText(l, widget.remaining),
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: widget.colour),
                ),
              ],
            ],
          ),
        );
      },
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

  const _ShiftRow({
    super.key,
    required this.code,
    required this.colour,
    this.doctor,
    this.window,
    this.startsIn,
    this.onCall,
  });

  @override
  Widget build(BuildContext context) {
    return _ShiftRowBody(
      code: code,
      doctor: doctor,
      window: window,
      colour: colour,
      onCall: onCall,
      startsIn: startsIn,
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
  final int? startsIn;

  const _ShiftRowBody({
    required this.code,
    required this.colour,
    this.doctor,
    this.window,
    this.onCall,
    this.startsIn,
  });

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final name = doctor == null ? null : displayName(doctor!);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        ShiftChip(code: code),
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
              if (startsIn != null) ...[
                const SizedBox(height: 2),
                Text(
                  l.t('inMinutes').replaceAll('{m}', l.digits('$startsIn')),
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: p.muted),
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

    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (away.isNotEmpty)
            _IconLine(
              icon: Icons.calendar_today_outlined,
              colour: p.muted,
              text: l.t('onLeaveToday').replaceAll('{names}', away.join('، ')),
            ),
          if (back.isNotEmpty)
            _IconLine(
              icon: Icons.calendar_today_outlined,
              colour: p.muted,
              text: l.t('backTomorrow').replaceAll('{names}', back.join('، ')),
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
      final covered = cov?.filled ?? 0;
      final needed = cov?.required.length ?? 0;
      final short = needed > 0 && covered < needed;
      final colour = needed == 0 ? p.muted : (short ? p.warning : p.accent);
      cells.add(Expanded(
        child: InkWell(
          onTap: onOpenDay == null ? null : () => onOpenDay!(day),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: i == 0 ? p.primary : Colors.transparent,
                width: 1.5,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  l.weekdayShort(day.weekday),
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
                      ?.copyWith(color: colour, fontWeight: FontWeight.w600),
                ),
                Text(
                  '${l.digits('$covered')}/${l.digits('$needed')}',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: colour, fontSize: 10),
                ),
                const SizedBox(height: 4),
                Container(
                  height: 3,
                  decoration: BoxDecoration(
                    color: colour.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(2),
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
      child: Row(children: cells),
    );
  }
}

class _DepartmentLine extends StatelessWidget {
  final DepartmentConfig? config;

  const _DepartmentLine({required this.config});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final cfg = config;
    return SectionCard(
      title: l.t('department'),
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

/// The month's own line, and nothing that changes it.
class _MonthLine extends StatelessWidget {
  final MonthSchedule? schedule;
  final VoidCallback? onTap;

  const _MonthLine({required this.schedule, this.onTap});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final caption = buildCaption(l, schedule);
    return SectionCard(
      title: l.t('month'),
      child: InkWell(
        onTap: onTap,
        child: Row(
          children: [
            Expanded(
              child: Text(caption,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: p.muted)),
            ),
            if (onTap != null) Icon(Icons.chevron_right, color: p.muted),
          ],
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
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}
