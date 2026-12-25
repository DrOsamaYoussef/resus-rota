import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../model/model.dart';
import '../store/store.dart';
import '../theme/theme.dart';
import 'widgets.dart';

/// Rule 57 with rule 75's answer for an approved month.
///
/// On a draft the hand changes the cell and the check judges: the change is
/// applied, the hard rules re-run, and the result is shown either way. On an
/// approved month the department's primary account alone edits, and anyone
/// else's change is a request the head answers before anything moves - so this
/// refuses here and says which of the two it is, rather than leaving a button
/// that looks live and writes nothing.
Future<void> editSlotOn(
  BuildContext context, {
  required MonthSchedule schedule,
  required DepartmentConfig config,
  required DateTime date,
  required int index,
}) async {
  final store = AppScope.of(context);
  final l = L10n.of(context);
  if (schedule.isApproved) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l.t('lockedMonth'))));
    return;
  }
  final live = store.monthFor(schedule.year, schedule.month) ?? schedule;
  final slots = live.days[dateKey(date)] ?? const <Slot>[];
  if (index >= slots.length) return;

  final edit = await showModalBottomSheet<SlotEdit>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => SlotEditSheet(
      date: date,
      slot: slots[index],
      config: config,
    ),
  );
  if (edit == null) return;

  final breach = await store.editSlot(
    schedule: live,
    date: dateKey(date),
    slotIndex: index,
    newDoctorId: edit.doctorId.isEmpty ? null : edit.doctorId,
    newCode: edit.code,
    by: config.doctors.isNotEmpty ? config.doctors.first.name : 'Department head',
  );
  if (!context.mounted) return;
  Navigator.pop(context);
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(
        breach == null ? l.t('saved') : '${l.t('editSavedRecorded')}$breach'),
    backgroundColor: breach == null ? null : paletteOf(context).warning,
  ));
}

/// The month as the department reads it: days across, shift codes down the
/// side, one name per cell. A phone holds one week at a time, so the weeks page
/// horizontally and the day list is what a day opens into.
class WeekGrid extends StatefulWidget {
  final MonthSchedule schedule;
  final DepartmentConfig? config;

  /// A doctor whose row is brought into view when the grid opens, so a tap on
  /// a name on the Today card lands on that row.
  final String? focusDoctorId;
  const WeekGrid(
      {super.key, required this.schedule, this.config, this.focusDoctorId});

  @override
  State<WeekGrid> createState() => _WeekGridState();
}

class _WeekGridState extends State<WeekGrid> {
  int week = 0;

  /// The row to reveal, and the key that finds it once it is built.
  final GlobalKey _focusKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (widget.focusDoctorId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _focusKey.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(ctx,
              duration: const Duration(milliseconds: 300), alignment: 0.1);
        }
      });
    }
  }

  List<List<DateTime?>> _weeks() {
    final dates = widget.schedule.orderedDates.map(parseDateKey).toList();
    final weeks = <List<DateTime?>>[];
    var current = <DateTime?>[];
    // Seven days to a row from the first of the month, so the row is full and
    // every day of the month is on the grid.
    for (final date in dates) {
      current.add(date);
      if (current.length == 7) {
        weeks.add(current);
        current = <DateTime?>[];
      }
    }
    if (current.isNotEmpty) {
      while (current.length < 7) {
        current.add(null);
      }
      weeks.add(current);
    }
    return weeks;
  }

  /// The grid and the day list share one helper, so they cannot disagree.
  String _initials(DepartmentConfig? config, String id) =>
      doctorInitials(config, id);

  /// Rule 57: a cell is changed by hand and the check decides. The change is
  /// applied, the hard rules re-run, and the result shown either way.
  Future<void> _editSlot(DateTime date, int index) async {
    final config = widget.config;
    if (config == null) return;
    await editSlotOn(context,
        schedule: widget.schedule, config: config, date: date, index: index);
  }

  void _openDay(DateTime date) {
    final slots = widget.schedule.days[dateKey(date)] ?? const <Slot>[];
    final l = L10n.of(context);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                '${l.number(date.day)} ${l.month(date.month)} · ${l.weekday(date.weekday)}',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            for (var i = 0; i < slots.length; i++)
              InkWell(
                onTap: () => _editSlot(date, i),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 44,
                        child: Text(slots[i].code,
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(fontWeight: FontWeight.w700)),
                      ),
                      Expanded(
                        child: Text(
                          slots[i].doctorId == null
                              ? l.t('emptyCell')
                              : widget.config
                                      ?.doctorById(slots[i].doctorId!)
                                      ?.name ??
                                  slots[i].doctorId!,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                      Icon(
                          widget.schedule.isApproved
                              ? Icons.lock_outline
                              : Icons.edit_outlined,
                          size: 16,
                          color: paletteOf(context).muted),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final config = widget.config;
    final weeks = _weeks();
    if (week >= weeks.length) week = 0;
    final days = weeks[week];
    final codes = config?.shiftCodes ?? const <ShiftCode>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              onPressed: week == 0 ? null : () => setState(() => week--),
              icon: const Icon(Icons.chevron_left, size: 20),
            ),
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(l.t('week'),
                      style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(width: 6),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text('${week + 1}',
                        style: Theme.of(context).textTheme.bodySmall),
                  ),
                  Text(' ${l.t('of')} ',
                      style: Theme.of(context).textTheme.bodySmall),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text('${weeks.length}',
                        style: Theme.of(context).textTheme.bodySmall),
                  ),
                ],
              ),
            ),
            IconButton(
              onPressed: week >= weeks.length - 1
                  ? null
                  : () => setState(() => week++),
              icon: const Icon(Icons.chevron_right, size: 20),
            ),
          ],
        ),
        const SizedBox(height: 4),
        // Doctors down, days across, the shift code in the cell: the shape the
        // department reads a rota in. A weekend column carries its own face so
        // the weekend is the first thing the eye finds.
        Row(
          children: [
            const SizedBox(width: 92),
            for (final date in days)
              Expanded(
                  child:
                      _DayHeader(date: date, config: config, onTap: _openDay)),
            const SizedBox(width: _kTotalColumn),
          ],
        ),
        const SizedBox(height: 2),
        for (final doctor in config?.doctors ?? const <Doctor>[])
          KeyedSubtree(
            key: doctor.id == widget.focusDoctorId ? _focusKey : null,
            child: _DoctorRow(
              doctor: doctor,
              days: days,
              schedule: widget.schedule,
              config: config,
              onTap: _openDay,
              highlight: doctor.id == widget.focusDoctorId,
            ),
          ),
        // A signed month keeps the entries of a doctor the department has since
        // lost, and shows his row: counting him while hiding him is the one
        // thing a record may not do.
        for (final entry in widget.schedule.departedNames.entries)
          if (_holds(widget.schedule, entry.key))
            _DoctorRow(
              doctor: Doctor(
                id: entry.key,
                name: entry.value,
                role: '',
                targetShifts: 0,
              ),
              days: days,
              schedule: widget.schedule,
              config: config,
              onTap: _openDay,
              departed: true,
            ),
        const SizedBox(height: 4),
        _OnDutyRow(days: days, schedule: widget.schedule, config: config),
        const SizedBox(height: 6),
        Text(l.t('gridHint'), style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

/// The width of the column at the end of every doctor's row that carries his
/// month total: one number, nothing else. The header and the on-duty row keep
/// the same width so the columns stay lined up.
const double _kTotalColumn = 46;

class _DayHeader extends StatelessWidget {
  final DateTime? date;
  final DepartmentConfig? config;
  final ValueChanged<DateTime> onTap;
  const _DayHeader({required this.date, this.config, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final weekend =
        date != null && (config?.weekendDays.contains(date!.weekday) ?? false);
    return InkWell(
      onTap: date == null ? null : () => onTap(date!),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 6),
        color: weekend ? weekendFace(p) : null,
        child: Column(
          children: [
            Text(date == null ? '' : '${date!.day}',
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontSize: 13)),
            Text(date == null ? '' : l.weekdayShort(date!.weekday),
                maxLines: 1,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(fontSize: 9.5)),
          ],
        ),
      ),
    );
  }
}

/// The weekend's own face. On a light ground it is a warm grey a head reads as
/// "not a working day"; on a dark ground the same idea in the other direction.
/// Without it a weekend column looks like every other column.
Color weekendFace(AppPalette p) =>
    p.isDark ? const Color(0xFF232A32) : const Color(0xFFEAE8E1);

class _DoctorRow extends StatelessWidget {
  final Doctor doctor;
  final List<DateTime?> days;
  final MonthSchedule schedule;
  final DepartmentConfig? config;
  final ValueChanged<DateTime> onTap;

  /// True when this doctor is no longer in the department: his row is drawn,
  /// and marked, because the month is a record of what was signed.
  final bool departed;

  /// True for the row the month was opened for: the Today card taps a name and
  /// the reader has to see where he landed, not hunt for it.
  final bool highlight;

  const _DoctorRow({
    required this.doctor,
    required this.days,
    required this.schedule,
    this.config,
    required this.onTap,
    this.departed = false,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = paletteOf(context);
    final worked = schedule.countByDoctor()[doctor.id] ?? 0;
    // The doctor's month in one number, on the screen the head reads the month
    // on. One number only: whether it is over or under what he is owed is the
    // Month tab's business and the report's, not a figure to explain beside his
    // name in the grid.
    final totalText = '$worked';
    return Container(
      color: highlight ? p.accent.withValues(alpha: 0.10) : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 92,
            child: Padding(
              padding:
                  const EdgeInsetsDirectional.only(end: 6, top: 6, bottom: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    displayName(doctor.name),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(fontSize: 11),
                  ),
                  if (departed)
                    Text(
                      L10n.of(context).t('leftDepartment'),
                      maxLines: 2,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontSize: 9,
                            color: paletteOf(context).warning,
                          ),
                    ),
                ],
              ),
            ),
          ),
          for (final date in days)
            Expanded(
              child: InkWell(
                onTap: date == null ? null : () => onTap(date!),
                child: Container(
                  margin: const EdgeInsets.all(1),
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  decoration: BoxDecoration(
                    color: date != null &&
                            (config?.weekendDays.contains(date!.weekday) ??
                                false)
                        ? weekendFace(p)
                        : null,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Center(
                    child: Text(
                      date == null
                          ? ''
                          : (schedule.days[dateKey(date!)] ?? const <Slot>[])
                              .where((slot) => slot.doctorId == doctor.id)
                              .map((slot) => slot.code)
                              .join(' '),
                      maxLines: 1,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(fontWeight: FontWeight.w700, fontSize: 11),
                    ),
                  ),
                ),
              ),
            ),
          SizedBox(
            width: _kTotalColumn,
            child: Center(
              child: Text(
                totalText,
                maxLines: 1,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OnDutyRow extends StatelessWidget {
  final List<DateTime?> days;
  final MonthSchedule schedule;
  final DepartmentConfig? config;
  const _OnDutyRow({required this.days, required this.schedule, this.config});

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final base =
        Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 10.5);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: p.muted.withValues(alpha: 0.35))),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 92,
            child: Text(l.t('onDuty'), style: base),
          ),
          for (final date in days)
            Expanded(
              child: Container(
                color: date != null &&
                        (config?.weekendDays.contains(date!.weekday) ?? false)
                    ? weekendFace(p)
                    : null,
                child: Center(
                  child: Text(
                    date == null
                        ? ''
                        : '${(schedule.days[dateKey(date!)] ?? const <Slot>[]).where((s) => s.doctorId != null).length}',
                    style: base?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
          const SizedBox(width: _kTotalColumn),
        ],
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  final DateTime? date;
  final String code;
  final MonthSchedule schedule;
  final String Function(DepartmentConfig?, String) initials;
  final VoidCallback? onTap;

  const _Cell({
    required this.date,
    required this.code,
    required this.schedule,
    required this.initials,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    if (date == null) return const SizedBox(height: 30);
    final p = paletteOf(context);
    final config = _configOf(context);
    final slots = (schedule.days[dateKey(date!)] ?? const <Slot>[])
        .where((s) => s.code == code)
        .toList();
    if (slots.isEmpty) {
      return Container(
        height: 30,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: p.border.withValues(alpha: 0.5)),
        ),
      );
    }
    final open = slots.first.doctorId == null;
    final night = config?.isNightShift(code) ?? false;
    final base = open ? p.warning : (night ? p.primary : p.accent);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: base.withValues(alpha: open ? 0.05 : 0.12),
          borderRadius: BorderRadius.circular(7),
          border: open ? null : Border.all(color: base.withValues(alpha: 0.35)),
        ),
        child: open
            ? Icon(Icons.error_outline, size: 12, color: p.warning)
            : Text(
                slots.map((s) => initials(config, s.doctorId!)).join('/'),
                style: TextStyle(
                  fontFamily: 'Tajawal',
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: base,
                ),
              ),
      ),
    );
  }

  DepartmentConfig? _configOf(BuildContext context) {
    // The grid is always built with a config in practice; the cast keeps the
    // cell usable in tests that only pass a schedule.
    final scope = context.findAncestorWidgetOfExactType<WeekGrid>();
    return scope?.config;
  }
}

/// True when this month still holds a shift for that doctor.
bool _holds(MonthSchedule schedule, String doctorId) => schedule.days.values
    .any((slots) => slots.any((slot) => slot.doctorId == doctorId));

/// What the manager chose in the edit sheet: a shift type and the doctor on
/// it. The type is the department's, so the picker carries every code the
/// department has, not only the codes the day was built with.
class SlotEdit {
  final String code;
  final String doctorId;
  const SlotEdit(this.code, this.doctorId);
}

class SlotEditSheet extends StatefulWidget {
  final DateTime date;
  final Slot slot;
  final DepartmentConfig config;
  const SlotEditSheet({
    required this.date,
    required this.slot,
    required this.config,
  });

  @override
  State<SlotEditSheet> createState() => SlotEditSheetState();
}

class SlotEditSheetState extends State<SlotEditSheet> {
  late String code = widget.slot.code;
  late String doctorId = widget.slot.doctorId ?? '';

  Doctor? get _doctor =>
      doctorId.isEmpty ? null : widget.config.doctorById(doctorId);

  /// Why this choice will cost the manager on the check, in the app's own
  /// words. The edit is never refused for it: rule 57 lets the hand change the
  /// cell and the check says what it did, the same way a ceiling breach is
  /// named. What is refused here is only silence about it.
  String? _cost(L10n l, Doctor doctor, String code) {
    final key = dateKey(widget.date);
    if (!doctor.allows(code)) return l.t('editNotAllowed');
    if (doctor.unavailableDates.contains(key)) return l.t('editOnLeave');
    if (!doctor.worksWeekends &&
        widget.config.weekendDays.contains(widget.date.weekday)) {
      return l.t('editWeekend');
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final l = L10n.of(context);
    final p = paletteOf(context);
    final doctor = _doctor;
    final cost = doctor == null ? null : _cost(l, doctor, code);
    final codes = widget.config.shiftCodes;
    final maxHeight = MediaQuery.of(context).size.height * 0.86;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${l.number(widget.date.day)} ${l.month(widget.date.month)} · '
              '${l.weekday(widget.date.weekday)}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 16),
            Text(l.t('editShiftType'),
                style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 2),
            Text(l.t('editEveryCode'),
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: p.muted)),
            const SizedBox(height: 8),
            // Every code the department has. A code that costs him is marked,
            // so the whole list is open and the price of a choice is visible
            // before it is taken.
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final shift in codes)
                  ChoiceChip(
                    label: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(shift.code),
                        if (doctor != null &&
                            _cost(l, doctor, shift.code) != null) ...[
                          const SizedBox(width: 4),
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: p.warning,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
                      ],
                    ),
                    selected: code == shift.code,
                    onSelected: (_) => setState(() => code = shift.code),
                  ),
              ],
            ),
            if (cost != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline, size: 14, color: p.warning),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(cost,
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: p.warning)),
                    ),
                  ],
                ),
              )
            else if (doctor != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(l.t('editFits'),
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: p.muted)),
              ),
            const SizedBox(height: 18),
            Text(l.t('editDoctor'),
                style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            for (final d in widget.config.doctors)
              InkWell(
                onTap: () => setState(() => doctorId = d.id),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      Expanded(child: Text(displayName(d.name))),
                      if (d.id == doctorId)
                        Icon(Icons.check, size: 16, color: p.accent),
                    ],
                  ),
                ),
              ),
            InkWell(
              onTap: () => setState(() => doctorId = ''),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Expanded(child: Text(l.t('emptyCell'))),
                    if (doctorId.isEmpty)
                      Icon(Icons.check, size: 16, color: p.accent),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () =>
                    Navigator.pop(context, SlotEdit(code, doctorId)),
                child: Text(l.t('save')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
