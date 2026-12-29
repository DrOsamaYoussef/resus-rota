import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../model/model.dart';
import '../store/store.dart';
import '../theme/theme.dart';
import 'coverage.dart';
import 'month_table.dart';
import 'slot_edit.dart';
import 'widgets.dart';

/// The five views Rota shows an approved month in, in the order the head set:
/// Grid, Week, Day, Doctor, Code.
enum RotaView { grid, week, day, doctor, code }

/// Rota: a reading surface. It carries no Approve, no state label and no menu,
/// because a month is approved before it reaches here; Month keeps those. A
/// month that has not been approved has nothing to show, and the screen says so
/// in one sentence while the title and its chevrons stay live.
class RotaTab extends StatefulWidget {
  final DepartmentConfig? config;

  /// The approved month, or null when the month in hand is not approved.
  final MonthSchedule? approved;
  final String label;
  final void Function(int) onShiftMonth;

  const RotaTab({
    super.key,
    required this.config,
    required this.approved,
    required this.label,
    required this.onShiftMonth,
  });

  @override
  State<RotaTab> createState() => _RotaTabState();
}

class _RotaTabState extends State<RotaTab> {
  RotaView _view = RotaView.grid;
  DateTime _day = DateTime.now();
  DateTime _week = DateTime.now();
  int _doctor = 0;

  MonthSchedule get _schedule => widget.approved!;

  /// The doctors this approved month holds: the department's own order first,
  /// then the ones who have left it. An approved month is a signed record and
  /// keeps a departed doctor's shifts (MonthSchedule.departedNames says why),
  /// so the Doctor view has to be able to open him - otherwise one of the five
  /// views cannot show part of the grid the other four show.
  List<Doctor> get _doctors {
    final doctors = widget.config?.doctors ?? const <Doctor>[];
    final out = <Doctor>[...doctors];
    final known = {for (final d in doctors) d.id};
    final departed = widget.approved?.departedNames ?? const <String, String>{};
    for (final entry in departed.entries) {
      if (known.contains(entry.key)) continue;
      out.add(Doctor(
          id: entry.key, name: entry.value, targetShifts: 0, leftDate: ''));
    }
    return out;
  }

  List<DateTime> get _monthDates {
    final s = _schedule;
    final last = DateTime(s.year, s.month + 1, 0).day;
    return [for (var d = 1; d <= last; d++) DateTime(s.year, s.month, d)];
  }

  @override
  void initState() {
    super.initState();
    _reset();
  }

  @override
  void didUpdateWidget(covariant RotaTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.approved?.year != widget.approved?.year ||
        oldWidget.approved?.month != widget.approved?.month) {
      _reset();
    }
  }

  /// The day and the week open on the month in hand, not on a date from the
  /// month before it.
  void _reset() {
    final s = widget.approved;
    final now = DateTime.now();
    if (s == null) return;
    final inside = now.year == s.year && now.month == s.month;
    _day = inside ? DateTime(now.year, now.month, now.day) : DateTime(s.year, s.month, 1);
    _week = _day;
    _doctor = 0;
  }

  DateTime get _monthStart => DateTime(_schedule.year, _schedule.month, 1);
  DateTime get _monthEnd => DateTime(_schedule.year, _schedule.month + 1, 0);

  void _moveDay(int delta) {
    final next = _day.add(Duration(days: delta));
    if (next.isBefore(_monthStart) || next.isAfter(_monthEnd)) return;
    setState(() => _day = next);
  }

  DateTime get _weekStart {
    final monday = _week.subtract(Duration(days: _week.weekday - 1));
    return DateTime(monday.year, monday.month, monday.day);
  }

  void _moveWeek(int delta) {
    final next = _weekStart.add(Duration(days: delta * 7));
    final end = next.add(const Duration(days: 6));
    if (end.isBefore(_monthStart) || next.isAfter(_monthEnd)) return;
    setState(() => _week = next);
  }

  void _moveDoctor(int delta) {
    final doctors = _doctors;
    if (doctors.isEmpty) return;
    final next = _doctor + delta;
    if (next < 0 || next >= doctors.length) return;
    setState(() => _doctor = next);
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final schedule = widget.approved;
    if (schedule == null) {
      return Column(
        children: [
          _MonthBar(label: widget.label, onShiftMonth: widget.onShiftMonth),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 34),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                      l
                          .t('rotaNotApproved')
                          .replaceAll('{month}', widget.label),
                      textAlign: TextAlign.center,
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontSize: 20)),
                  const SizedBox(height: 12),
                  Text(l.t('rotaNotApprovedBody'),
                      textAlign: TextAlign.center,
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(color: p.muted, height: 1.5)),
                ],
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _MonthBar(label: widget.label, onShiftMonth: widget.onShiftMonth),
        _Switcher(
          view: _view,
          onChanged: (v) => setState(() {
            _view = v;
            if (v == RotaView.day) _day = _day.isBefore(_monthStart) ? _monthStart : _day;
          }),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragEnd: (details) {
              final v = details.primaryVelocity ?? 0;
              if (v.abs() < 120) return;
              // A swipe to the left moves forward, a swipe to the right moves
              // back: the same gesture in Day, Week and Doctor.
              final step = v < 0 ? 1 : -1;
              switch (_view) {
                case RotaView.day:
                  _moveDay(step);
                case RotaView.week:
                  _moveWeek(step);
                case RotaView.doctor:
                  _moveDoctor(step);
                case RotaView.grid:
                case RotaView.code:
                  break;
              }
            },
            child: _body(context),
          ),
        ),
      ],
    );
  }

  /// Rule 75, asked exactly as the Month tab asks it. Rota draws the approved
  /// month only, so this hook is the approved case: the department's own account
  /// edits, and a department no account owns stays editable with the notice the
  /// month screen prints.
  void Function(String doctorId, String key)? _editHook(BuildContext context) {
    final config = widget.config;
    final store = AppScope.maybeOf(context);
    // No store above this build means no department account to ask rule 75
    // of, so the grid draws read-only. The month screen is always inside the
    // app; this widget is the one a harness can mount bare.
    if (store == null) return null;
    final month = store.monthFor(_schedule.year, _schedule.month) ?? _schedule;
    if (config == null || !canEditMonth(store, month)) return null;
    return (doctorId, key) => editCellOn(context,
        schedule: month, config: config, key: key, doctorId: doctorId);
  }

  /// A shift dragged onto another cell: rule 3's swap, started from the grid.
  /// Same guard as the tap - a store, a config, and the month this screen is
  /// showing - so a read-only grid does not accept a drag either.
  void Function(String from, String to)? _swapHook(BuildContext context) {
    final config = widget.config;
    final store = AppScope.maybeOf(context);
    if (store == null || config == null) return null;
    final month = store.monthFor(_schedule.year, _schedule.month) ?? _schedule;
    if (!canEditMonth(store, month)) return null;
    return (from, to) => swapCellsOn(context,
        store: store, schedule: month, config: config, from: from, to: to);
  }

  Widget _body(BuildContext context) {
    switch (_view) {
      case RotaView.grid:
        return ListView(
          padding: const EdgeInsets.fromLTRB(0, 0, 0, 24),
          children: [
            MonthTable(
              schedule: _schedule,
              config: widget.config,
              dates: _monthDates,
              // The Rota grid is the Month tab's own table, so a cell that holds
              // a shift opens the same editor - and rule 75 is asked the same
              // way, because Rota only ever shows an approved month.
              onEditCell: _editHook(context),
              onSwapCells: _swapHook(context),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: MonthSummaryCard(
                  schedule: _schedule, config: widget.config),
            ),
          ],
        );
      case RotaView.week:
        final start = _weekStart;
        final days = [
          for (var i = 0; i < 7; i++) start.add(Duration(days: i))
        ];
        final core = CoreCoverage.of(widget.config, _schedule);
        return ListView(
          padding: const EdgeInsets.fromLTRB(0, 0, 0, 24),
          children: [
            _RangeBar(
              label: _weekLabel(context, days),
              onBack: () => _moveWeek(-1),
              onForward: () => _moveWeek(1),
            ),
            MonthTable(
              schedule: _schedule,
              config: widget.config,
              dates: days,
              maxBodyHeight: 470,
              onEditCell: _editHook(context),
              onSwapCells: _swapHook(context),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: WeekSummaryCard(
                  core: core.window(days.first, days.last)),
            ),
          ],
        );
      case RotaView.day:
        return _DayView(
          schedule: _schedule,
          config: widget.config,
          date: _day,
          onBack: () => _moveDay(-1),
          onForward: () => _moveDay(1),
        );
      case RotaView.doctor:
        final doctors = _doctors;
        if (doctors.isEmpty) {
          return Center(child: Text(L10n.of(context).t('rotaNobody')));
        }
        final index =
            _doctor < 0 ? 0 : (_doctor >= doctors.length ? doctors.length - 1 : _doctor);
        return _DoctorView(
          schedule: _schedule,
          config: widget.config,
          doctor: doctors[index],
        );
      case RotaView.code:
        return _CodeView(schedule: _schedule, config: widget.config);
    }
  }

  String _weekLabel(BuildContext context, List<DateTime> days) {
    final l = L10n.of(context);
    final first = days.first;
    final last = days.last;
    if (first.month == last.month) {
      return '${l.digits('${first.day}')}–${l.digits('${last.day}')} '
          '${l.month(last.month)}';
    }
    return '${l.digits('${first.day}')} ${l.month(first.month)} – '
        '${l.digits('${last.day}')} ${l.month(last.month)}';
  }
}

/// The month's title with its two chevrons: the way out to another approved
/// month, and the only control the not-approved state keeps.
class _MonthBar extends StatelessWidget {
  final String label;
  final void Function(int) onShiftMonth;
  const _MonthBar({required this.label, required this.onShiftMonth});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 4),
      child: Row(
        children: [
          IconButton(
            onPressed: () => onShiftMonth(-1),
            icon: Icon(backChevron(context)),
          ),
          Expanded(
            child: Text(label,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium),
          ),
          IconButton(
            onPressed: () => onShiftMonth(1),
            icon: Icon(forwardChevron(context)),
          ),
        ],
      ),
    );
  }
}

/// Grid, Week, Day, Doctor, Code: one switcher, Rota already selected in the
/// bar below it.
class _Switcher extends StatelessWidget {
  final RotaView view;
  final void Function(RotaView) onChanged;
  const _Switcher({required this.view, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    const labels = {
      RotaView.grid: 'rotaGrid',
      RotaView.week: 'rotaWeek',
      RotaView.day: 'rotaDay',
      RotaView.doctor: 'rotaDoctor',
      RotaView.code: 'rotaCode',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: p.surfaceAlt,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            for (final v in RotaView.values)
              Expanded(
                child: GestureDetector(
                  onTap: () => onChanged(v),
                  behavior: HitTestBehavior.opaque,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    curve: Curves.easeOut,
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    decoration: BoxDecoration(
                      color: v == view ? p.surface : Colors.transparent,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                          color: v == view ? p.border : Colors.transparent),
                    ),
                    child: Text(l.t(labels[v]!),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            fontSize: 12.5,
                            fontWeight: v == view
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: v == view ? p.text : p.muted)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A range's own bar, drawn like the month's: one pair of chevrons beside the
/// range it moves.
class _RangeBar extends StatelessWidget {
  final String label;
  final VoidCallback onBack;
  final VoidCallback onForward;
  const _RangeBar(
      {required this.label, required this.onBack, required this.onForward});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const SizedBox(width: 4),
        IconButton(
            onPressed: onBack, icon: Icon(backChevron(context), size: 22)),
        Expanded(
          child: Text(label,
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontSize: 17)),
        ),
        IconButton(
            onPressed: onForward,
            icon: Icon(forwardChevron(context), size: 22)),
        const SizedBox(width: 4),
      ],
    );
  }
}

/// Day: one day as a list of its shifts, each with its hours and the doctors on
/// it. An empty shift says so in words, and the line above counts the core
/// codes by name.
class _DayView extends StatelessWidget {
  final MonthSchedule schedule;
  final DepartmentConfig? config;
  final DateTime date;
  final VoidCallback onBack;
  final VoidCallback onForward;
  const _DayView({
    required this.schedule,
    required this.config,
    required this.date,
    required this.onBack,
    required this.onForward,
  });

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final core = CoreCoverage.of(config, schedule).forDate(date);
    final slots = schedule.days[dateKey(date)] ?? const <Slot>[];
    final codes = <ShiftCode>[
      ...?config?.shiftCodes,
      // A code the month carries that the panel no longer lists is still a
      // shift somebody worked: it is shown, not hidden.
      for (final s in slots)
        if (config?.shiftByCode(s.code) == null)
          ShiftCode(code: s.code, startMin: 0, endMin: 0)
    ];
    final title = '${l.weekdayShort(date.weekday)} '
        '${l.digits('${date.day}')} ${l.month(date.month)}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
                onPressed: onBack,
                icon: Icon(backChevron(context), size: 22)),
            Expanded(
              child: Text(title,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontSize: 18)),
            ),
            if (core != null && core.required.isNotEmpty)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 12),
                child: Wrap(
                  spacing: 8,
                  children: [
                    for (final code in core.required)
                      Text(l.digits('$code ${core.placedOn(code)}/1'),
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: core.placedOn(code) == 0
                                      ? p.warning
                                      : p.text)),
                  ],
                ),
              ),
            IconButton(
                onPressed: onForward,
                icon: Icon(forwardChevron(context), size: 22)),
          ],
        ),
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              for (final code in codes) ...[
                _DayRow(
                  code: code,
                  config: config,
                  doctors: [
                    for (final s in slots)
                      if (s.code == code.code && s.doctorId != null)
                        displayName(
                            config?.doctorById(s.doctorId!)?.name ??
                                schedule.departedNames[s.doctorId!] ??
                                s.doctorId!)
                  ],
                ),
                Divider(height: 1, color: p.border),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _DayRow extends StatelessWidget {
  final ShiftCode code;
  final List<String> doctors;
  final DepartmentConfig? config;
  const _DayRow(
      {required this.code, required this.doctors, required this.config});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 96,
            color: p.surfaceAlt,
            padding: const EdgeInsets.fromLTRB(14, 14, 8, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(code.code,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: codeColour(context, code, config))),
                const SizedBox(height: 2),
                Text(code.noHours ? l.t('rotaNoHours') : code.timeRange,
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(fontSize: 11, color: p.muted)),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
              child: doctors.isEmpty
                  ? Text(l.t('rotaNobody'),
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(color: p.muted))
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final name in doctors)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: Text(name,
                                style:
                                    Theme.of(context).textTheme.bodyLarge?.copyWith(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w500)),
                          ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Doctor: one doctor's month as his own calendar, with his count against his
/// number, his nights and his days off under it.
class _DoctorView extends StatelessWidget {
  final MonthSchedule schedule;
  final DepartmentConfig? config;
  final Doctor doctor;
  const _DoctorView(
      {required this.schedule, required this.config, required this.doctor});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final last = DateTime(schedule.year, schedule.month + 1, 0).day;
    final firstWeekday = DateTime(schedule.year, schedule.month, 1).weekday;
    final worked = schedule.countByDoctor()[doctor.id] ?? 0;
    final number = schedule.terms.numberFor(doctor.id) ?? doctor.targetShifts;
    var nights = 0;
    var supervision = 0;
    var off = 0;
    for (var d = 1; d <= last; d++) {
      final key = dateKey(DateTime(schedule.year, schedule.month, d));
      final mine = [
        for (final s in (schedule.days[key] ?? const <Slot>[]))
          if (s.doctorId == doctor.id) s
      ];
      if (mine.isEmpty) {
        off++;
        continue;
      }
      for (final s in mine) {
        final code = config?.shiftByCode(s.code);
        if (code != null && (config?.isNightShift(code.code) ?? false)) {
          nights++;
        }
        if (code != null && !code.isClinical) supervision++;
      }
    }
    final today = DateTime.now();
    final offNumber = number > 0 && worked != number;
    final gap = (worked - number).abs();

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(displayName(doctor.name),
                  style: Theme.of(context)
                      .textTheme
                      .headlineSmall
                      ?.copyWith(fontSize: 21)),
            ),
            Text(
                l
                    .t('rotaOfShifts')
                    .replaceAll('{worked}', l.digits('$worked'))
                    .replaceAll('{number}', l.digits('$number')),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: offNumber ? p.warning : p.muted)),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          decoration: BoxDecoration(
              border: Border.all(color: p.border),
              borderRadius: BorderRadius.circular(12)),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              Row(
                children: [
                  for (var i = 0; i < 7; i++)
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                            color: p.surfaceAlt,
                            border: BorderDirectional(
                                start: i == 0
                                    ? BorderSide.none
                                    : BorderSide(color: p.border))),
                        child: Text(
                            l
                                .weekdayShort(((firstWeekday - 1 + i) % 7) + 1)
                                .toUpperCase(),
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(fontSize: 10, color: p.muted)),
                      ),
                    ),
                ],
              ),
              for (var row = 0; row * 7 < last; row++)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var col = 0; col < 7; col++)
                      Expanded(
                        child: _calendarCell(
                            context, row * 7 + col + 1, last, today, p),
                      ),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _stat(
                      context,
                      number > 0 ? '$worked/$number' : '$worked',
                      l.t('rotaShiftsWorked'),
                      number <= 0 || worked == number
                          ? l.t('rotaAtNumber')
                          : l
                              .t(worked < number
                                  ? 'rotaShortOfNumber'
                                  : 'rotaOverNumber')
                              .replaceAll('{n}', l.digits('$gap')),
                      worked == number ? p.text : p.warning,
                    ),
                  ),
                  Container(
                      width: 1,
                      color: p.border,
                      margin: const EdgeInsets.symmetric(horizontal: 12)),
                  Expanded(
                    child: _stat(
                        context,
                        '$nights',
                        l.t('rotaNights'),
                        [
                          for (final c in (config?.shiftCodes ?? const <ShiftCode>[]))
                            if (config?.isNightShift(c.code) ?? false)
                              '${c.code}, ${c.timeRange}'
                        ].join(' · '),
                        p.text),
                  ),
                  Container(
                      width: 1,
                      color: p.border,
                      margin: const EdgeInsets.symmetric(horizontal: 12)),
                  Expanded(
                    child: _stat(
                        context,
                        '$off',
                        l.t('rotaDaysOff'),
                        l
                            .t('rotaSupervision')
                            .replaceAll('{n}', l.digits('$supervision')),
                        p.text),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _calendarCell(
      BuildContext context, int day, int last, DateTime today, AppPalette p) {
    final l = L10n.of(context);
    if (day > last) {
      return Container(
        height: 68,
        decoration: BoxDecoration(
            border: BorderDirectional(
                top: BorderSide(color: p.border),
                start: BorderSide(color: p.border.withValues(alpha: 0.6)))),
      );
    }
    final date = DateTime(schedule.year, schedule.month, day);
    final key = dateKey(date);
    final mine = [
      for (final s in (schedule.days[key] ?? const <Slot>[]))
        if (s.doctorId == doctor.id) s.code
    ];
    final isToday =
        today.year == date.year && today.month == date.month && today.day == day;
    return Container(
      height: 68,
      padding: const EdgeInsets.fromLTRB(5, 4, 5, 6),
      decoration: BoxDecoration(
        border: BorderDirectional(
            top: BorderSide(color: p.border),
            start: BorderSide(color: p.border.withValues(alpha: 0.6))),
      ),
      child: Stack(
        children: [
          if (isToday)
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                    border: Border.all(color: p.accent, width: 1.5),
                    borderRadius: BorderRadius.circular(6)),
              ),
            ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.digits('$day'),
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(fontSize: 10, color: p.muted)),
              const Spacer(),
              Center(
                child: mine.isEmpty
                    ? Text(l.t('rotaOff'),
                        style: Theme.of(context)
                            .textTheme
                            .bodySmall
                            ?.copyWith(fontSize: 11, color: p.muted))
                    : Text(mine.join(' '),
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: codeColour(context,
                                    config?.shiftByCode(mine.first), config))),
              ),
              const Spacer(),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stat(BuildContext context, String value, String label, String hint,
      Color colour) {
    final p = paletteOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(value,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontSize: 22, fontWeight: FontWeight.w700, color: colour)),
        const SizedBox(height: 2),
        Text(label,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(fontWeight: FontWeight.w700)),
        Text(hint,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: p.muted)),
      ],
    );
  }
}

/// Code: the month by shift code, a row per day and a column per code, each
/// code carrying its own hours under its letter.
class _CodeView extends StatelessWidget {
  final MonthSchedule schedule;
  final DepartmentConfig? config;
  const _CodeView({required this.schedule, required this.config});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final last = DateTime(schedule.year, schedule.month + 1, 0).day;
    // The panel's own codes in its own order, then any code the month carries
    // that the panel no longer lists: a shift somebody worked is shown, not
    // hidden because its code was deleted afterwards.
    final known = <String>{
      for (final c in (config?.shiftCodes ?? const <ShiftCode>[])) c.code
    };
    final extras = <String>{};
    for (final slots in schedule.days.values) {
      for (final s in slots) {
        if (!known.contains(s.code)) extras.add(s.code);
      }
    }
    final codes = <ShiftCode>[
      ...?config?.shiftCodes,
      for (final c in extras) ShiftCode(code: c, startMin: 0, endMin: 0)
    ];
    final totals = <String, int>{};
    var monthTotal = 0;
    for (final slots in schedule.days.values) {
      for (final s in slots) {
        if (s.doctorId == null) continue;
        totals[s.code] = (totals[s.code] ?? 0) + 1;
        monthTotal++;
      }
    }

    // v1.12 (main, 22 Dec 22:16): THE CODE COLUMNS REFLOW, THEY DO NOT SHRINK TO A
    // SMALLER FIXED NUMBER. He reads this on a Z Fold, folded and unfolded, and a
    // fixed 108 dp per code put 324 dp of column inside a ~344 dp page before any
    // padding - so folded he saw the day column and had to scroll to find the third
    // code, and unfolding changed nothing because the number never moved. The width
    // is now the page's width divided by the codes it must hold, bounded at 108 so
    // an unfolded screen still gets the full column and at 72 so a folded one never
    // gives a cell too narrow to read a name in.
    final _vw = MediaQuery.sizeOf(context).width;
    final codeW = ((_vw - 78) / (codes.length == 0 ? 1 : codes.length))
        .clamp(72.0, 108.0);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SizedBox(
        width: 78 + codes.length * codeW,
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            Row(
              children: [
                _headCell(context, l.t('rotaDay').toUpperCase(), 78, p),
                for (final code in codes)
                  _codeHead(context, code, p, codeW),
              ],
            ),
            for (var d = 1; d <= last; d++) _dayRow(context, d, codes, p, codeW),
            Row(
              children: [
                Container(
                  width: 78,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      color: p.surfaceAlt,
                      border: Border(top: BorderSide(color: p.border))),
                  child: Text(l.digits('$monthTotal'),
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w700)),
                ),
                for (final code in codes)
                  Container(
                    width: codeW,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                        color: p.surfaceAlt,
                        border: BorderDirectional(
                            top: BorderSide(color: p.border),
                            start: BorderSide(color: p.border))),
                    child: Text(l.digits('${totals[code.code] ?? 0}'),
                        style: Theme.of(context)
                            .textTheme
                            .bodyMedium
                            ?.copyWith(fontWeight: FontWeight.w700)),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _headCell(BuildContext context, String text, double width, AppPalette p) {
    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(vertical: 8),
      alignment: AlignmentDirectional.centerStart,
      decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p.border))),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 6),
        child: Text(text,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                fontSize: 10,
                letterSpacing: 0.6,
                fontWeight: FontWeight.w700,
                color: p.muted)),
      ),
    );
  }

  Widget _codeHead(
      BuildContext context, ShiftCode code, AppPalette p, double codeW) {
    final l = L10n.of(context);
    return Container(
      width: codeW,
      padding: const EdgeInsets.symmetric(vertical: 5),
      decoration: BoxDecoration(
          border: BorderDirectional(
              bottom: BorderSide(color: p.border),
              start: BorderSide(color: p.border))),
      child: Column(
        children: [
          Text(code.code,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: codeColour(context, code, config))),
          Text(code.noHours ? l.t('rotaNoHours') : code.timeRange,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(fontSize: 9.5, color: p.muted)),
        ],
      ),
    );
  }

  /// A name short enough for a cell: the department's own shortening when the
  /// department is in hand, the plain name otherwise. A doctor the month still
  /// holds after he left is named from the month's record, not dropped.
  /// The doctor's name as the department spells it. The Code view is a record
  /// of who is on what, and a name cut to "Test O." is not that record - so
  /// this view prints the whole name and lets it take the two lines it needs,
  /// instead of shortening it to fit one (map row 79, measured at 390).
  String _fullName(String id) {
    final cfg = config;
    final doctor = cfg?.doctorById(id);
    if (doctor != null) return doctor.name;
    return schedule.departedNames[id] ?? displayName(id);
  }

  String _shortName(String id) {
    final cfg = config;
    if (cfg != null && cfg.doctorById(id) != null) return doctorShortName(cfg, id);
    final known = schedule.departedNames[id] ?? id;
    return displayName(known);
  }

  Widget _dayRow(BuildContext context, int day, List<ShiftCode> codes,
      AppPalette p, double codeW) {
    final l = L10n.of(context);
    final date = DateTime(schedule.year, schedule.month, day);
    final slots = schedule.days[dateKey(date)] ?? const <Slot>[];
    final weekend = config?.weekendDays.contains(date.weekday) ?? false;
    final worked = slots.where((s) => s.doctorId != null).length;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 78,
            padding: const EdgeInsets.fromLTRB(6, 8, 6, 8),
            color: weekend ? p.surfaceAlt : null,
            child: Row(
              children: [
                Text(l.digits('$day'),
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(fontSize: 13, fontWeight: FontWeight.w700)),
                const SizedBox(width: 4),
                // The column keeps its width and whatever does not fit is cut
                // with an ellipsis (map row 82, decided 27 December): the day
                // cell is 78 wide, and a font wider than the one it was drawn
                // with - Ahem in a test, or a device whose fallback font is
                // wider - used to overflow the row by 7px. Cutting is the fix
                // that holds for any font and leaves the sheet's shape alone.
                Flexible(
                  child: Text(l.weekdayShort(date.weekday),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(fontSize: 10, color: p.muted)),
                ),
                const Spacer(),
                Text(l.digits('$worked'),
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(fontSize: 11, color: p.muted)),
              ],
            ),
          ),
          for (final code in codes)
            Container(
              width: codeW,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              decoration: BoxDecoration(
                color: weekend ? p.surfaceAlt : null,
                border: BorderDirectional(
                    start: BorderSide(color: p.border)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final s in slots)
                    if (s.code == code.code && s.doctorId != null)
                      Text(_fullName(s.doctorId!),
                          maxLines: 2,
                          softWrap: true,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(
                                  fontSize: 11.5,
                                  height: 1.15,
                                  color: p.text)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

